"""POST /api/v1/feedback: grades one answer and streams the result as server-sent events, so the app can turn its
offline checklist into AI grades item by item (docs/12-ai-integration.md §2.1).

Events, in order: one `item` per rubric item, then `overall`; then the Coach: `rewrite` text deltas, `tips`; then
`done`. If grading fails, an `error` event with a `code` ends the stream and the app keeps its offline result. If only
the Coach fails, `coach_error` with a `code` replaces its events and the grades stand. Before streaming: 404
`unknown_question`, 503 `ai_disabled` when no model is configured, 429 `quota_exhausted` when today's free
feedback is used up (a failed grading gives it back).
"""

import asyncio
import json
import logging
from collections.abc import AsyncIterator
from typing import Annotated

from fastapi import APIRouter, Depends, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from sse_starlette import EventSourceResponse, ServerSentEvent

from app.account import store
from app.account.auth import Caller, attested_device, config_of
from app.ai import AiError, ChatModel
from app.catalog import questions
from app.feedback.coach import Coach, Tip
from app.feedback.judge import TOO_SHORT, Judge

log = logging.getLogger(__name__)
router = APIRouter(prefix="/api/v1/feedback", tags=["feedback"])


class FeedbackRequest(BaseModel):
    point_id: str = Field(alias="pointId", min_length=1)
    question_id: str = Field(alias="questionId", min_length=1)
    answer: str = Field(min_length=1, max_length=8000)


def chat_model(request: Request) -> ChatModel:
    return request.app.state.chat_model


def _event(name: str, data: object) -> ServerSentEvent:
    return ServerSentEvent(event=name, data=json.dumps(data, ensure_ascii=False))


@router.post("")
async def feedback(
    body: FeedbackRequest,
    request: Request,
    chat: Annotated[ChatModel, Depends(chat_model)],
    caller: Annotated[Caller, Depends(attested_device)],
):
    spec = await questions.grading_spec(body.point_id, body.question_id, caller.device.id)
    if spec is None:
        return JSONResponse({"code": "unknown_question"}, status_code=404)
    if not chat.available():
        return JSONResponse({"code": "ai_disabled"}, status_code=503)
    limit = config_of(request).free_feedbacks_per_day
    if await store.consume(caller.device.id, limit) is None:
        usage = await store.quota(caller.device.id, limit)
        return JSONResponse({"code": "quota_exhausted", "quota": usage.to_json()}, status_code=429)

    async def events() -> AsyncIterator[ServerSentEvent]:
        try:
            verdict = await Judge(chat).grade(spec, body.answer)
        except AiError as error:
            log.warning("Feedback for %s/%s failed: %s", body.point_id, body.question_id, error)
            await store.refund(caller.device.id)
            yield _event("error", {"code": error.kind.value})
            return
        except Exception:
            log.exception("Feedback for %s/%s crashed", body.point_id, body.question_id)
            await store.refund(caller.device.id)
            yield _event("error", {"code": "internal"})
            return
        for item in verdict.items:
            yield _event("item", item.to_json())
        yield _event("overall", {"overall": verdict.overall, "samples": verdict.samples})

        if not all(i.reason == TOO_SHORT for i in verdict.items):
            coach = Coach(chat)
            tips: asyncio.Task[list[Tip]] = asyncio.create_task(coach.tips(spec, body.answer, verdict.items))
            try:
                async for delta in coach.rewrite(spec, body.answer, verdict.items):
                    yield _event("rewrite", {"delta": delta})
                yield _event("tips", {"tips": [t.to_json() for t in await tips]})
            except AiError as error:
                tips.cancel()
                log.warning("Coach for %s/%s failed: %s", body.point_id, body.question_id, error)
                yield _event("coach_error", {"code": error.kind.value})
            except Exception:
                tips.cancel()
                log.exception("Coach for %s/%s crashed", body.point_id, body.question_id)
                yield _event("coach_error", {"code": "internal"})
        yield _event("done", {})

    return EventSourceResponse(events(), ping=15)
