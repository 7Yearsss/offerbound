"""POST /api/v1/mock/follow-up: the interviewer's next line after an answer, or null to move on.

200 {"reaction": str, "followUp": str | null, "targets": rubric id | null}: the interviewer reacts to the answer,
then asks the follow-up or moves on. 404 `unknown_question`; 503 `ai_disabled` or
`ai_unavailable` (the app then uses its offline rule); 429 `turns_exhausted` past the daily cap of interview turns.

POST /api/v1/mock/lines {"slots": [{"pointId", "questionId"}, ...]}: the interviewer's own lines for an interview
on the phone, written for its questions. 200 {"opening", "transitions": [one per later question], "closing"}; the
same errors, and it counts as one turn.
"""

import logging
from typing import Annotated

from fastapi import APIRouter, Depends, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

from app.account import store
from app.account.auth import Caller, attested_device, config_of
from app.ai import AiError, ChatModel
from app.catalog import questions
from app.mock.interviewer import Interviewer
from app.mock.lines import interview_lines

log = logging.getLogger(__name__)
router = APIRouter(prefix="/api/v1/mock", tags=["mock"])


class TurnRequest(BaseModel):
    point_id: str = Field(alias="pointId", min_length=1)
    question_id: str = Field(alias="questionId", min_length=1)
    answer: str = Field(max_length=8000)


class Slot(BaseModel):
    point_id: str = Field(alias="pointId", min_length=1)
    question_id: str = Field(alias="questionId", min_length=1)


class LinesRequest(BaseModel):
    slots: list[Slot] = Field(min_length=1, max_length=10)


def chat_model(request: Request) -> ChatModel:
    return request.app.state.chat_model


@router.post("/follow-up")
async def follow_up(
    body: TurnRequest,
    request: Request,
    chat: Annotated[ChatModel, Depends(chat_model)],
    caller: Annotated[Caller, Depends(attested_device)],
):
    spec = await questions.grading_spec(body.point_id, body.question_id, caller.device.id)
    if spec is None:
        return JSONResponse({"code": "unknown_question"}, status_code=404)
    if not chat.available():
        return JSONResponse({"code": "ai_disabled"}, status_code=503)
    if not await store.consume_turn(caller.device.id, config_of(request).mock_turns_per_day):
        return JSONResponse({"code": "turns_exhausted"}, status_code=429)
    try:
        result = await Interviewer(chat).follow_up(spec, body.answer)
    except AiError as error:
        log.warning("Follow-up for %s/%s failed: %s", body.point_id, body.question_id, error)
        return JSONResponse({"code": "ai_unavailable"}, status_code=503)
    return {"reaction": result.reaction, "followUp": result.follow_up, "targets": result.targets}


@router.post("/lines")
async def lines(
    body: LinesRequest,
    request: Request,
    chat: Annotated[ChatModel, Depends(chat_model)],
    caller: Annotated[Caller, Depends(attested_device)],
):
    specs = []
    for slot in body.slots:
        spec = await questions.grading_spec(slot.point_id, slot.question_id, caller.device.id)
        if spec is None:
            return JSONResponse({"code": "unknown_question"}, status_code=404)
        specs.append(spec)
    if not chat.available():
        return JSONResponse({"code": "ai_disabled"}, status_code=503)
    if not await store.consume_turn(caller.device.id, config_of(request).mock_turns_per_day):
        return JSONResponse({"code": "turns_exhausted"}, status_code=429)
    try:
        result = await interview_lines(chat, specs)
    except AiError as error:
        log.warning("Interview lines failed: %s", error)
        return JSONResponse({"code": "ai_unavailable"}, status_code=503)
    return {"opening": result.opening, "transitions": list(result.transitions), "closing": result.closing}
