"""POST /api/v1/feedback: grades one answer and streams the result as server-sent events, so the app can turn its
offline checklist into AI grades item by item (docs/12-ai-integration.md §2.1).

Events, in order: one `item` per rubric item, then `overall`, then `done`. If grading fails, an `error` event with a
`code` ends the stream and the app keeps its offline result. Before streaming: 404 `unknown_question`, 503
`ai_disabled` when no model is configured.
"""

import json
import logging
from collections.abc import AsyncIterator
from typing import Annotated

from fastapi import APIRouter, Depends, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from sse_starlette import EventSourceResponse, ServerSentEvent

from app.ai import AiError, ChatModel
from app.catalog import questions
from app.feedback.judge import Judge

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
async def feedback(body: FeedbackRequest, chat: Annotated[ChatModel, Depends(chat_model)]):
    spec = await questions.grading_spec(body.point_id, body.question_id)
    if spec is None:
        return JSONResponse({"code": "unknown_question"}, status_code=404)
    if not chat.available():
        return JSONResponse({"code": "ai_disabled"}, status_code=503)

    async def events() -> AsyncIterator[ServerSentEvent]:
        try:
            verdict = await Judge(chat).grade(spec, body.answer)
        except AiError as error:
            log.warning("Feedback for %s/%s failed: %s", body.point_id, body.question_id, error)
            yield _event("error", {"code": error.kind.value})
            return
        except Exception:
            log.exception("Feedback for %s/%s crashed", body.point_id, body.question_id)
            yield _event("error", {"code": "internal"})
            return
        for item in verdict.items:
            yield _event("item", item.to_json())
        yield _event("overall", {"overall": verdict.overall, "samples": verdict.samples})
        yield _event("done", {})

    return EventSourceResponse(events(), ping=15)
