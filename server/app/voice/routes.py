"""POST /api/v1/voice/session: a room for one real-time interview, with the interviewer dispatched into it.

Body {"slots": [{"pointId", "questionId"}, ...]} (1–10, in order). 200 {"url", "token", "room"}: the app joins with
the token, which expires in 15 minutes and grants this room only. The interviewer posts JSON events on the text topic
`offerbound.mock`: question {index, pointId, questionId}, answer {index, text, followUp}, followUp {index, text},
done. 404 `unknown_question`; 503 `voice_disabled` (no LiveKit or no AI configured); 429 `voice_exhausted`.

POST /api/v1/voice/failed: the app couldn't join or open its microphone and runs the interview on the phone instead.
Body {"room", "stage", "error"}; 204. Logged only, so a device-side failure shows up on the server.
"""

import json
import logging
import uuid
from datetime import timedelta
from typing import Annotated

from fastapi import APIRouter, Depends, Request
from fastapi.responses import JSONResponse, Response
from livekit import api
from pydantic import BaseModel, Field

from app.account import store
from app.account.auth import Caller, attested_device, config_of
from app.ai import ChatModel
from app.catalog import questions
from app.settings import Settings

router = APIRouter(prefix="/api/v1/voice", tags=["voice"])

log = logging.getLogger(__name__)

AGENT_NAME = "interviewer"
TOPIC = "offerbound.mock"


class Slot(BaseModel):
    point_id: str = Field(alias="pointId", min_length=1)
    question_id: str = Field(alias="questionId", min_length=1)


class SessionRequest(BaseModel):
    slots: list[Slot] = Field(min_length=1, max_length=10)


def chat_model(request: Request) -> ChatModel:
    return request.app.state.chat_model


def voice_configured(config: Settings) -> bool:
    return bool(config.livekit_url and config.livekit_api_key and config.livekit_api_secret)


def room_token(config: Settings, device_id: uuid.UUID, room: str, metadata: dict[str, object]) -> str:
    dispatch = api.RoomAgentDispatch(agent_name=AGENT_NAME, metadata=json.dumps(metadata))
    return (
        api.AccessToken(config.livekit_api_key, config.livekit_api_secret)
        .with_identity(f"device-{device_id}")
        .with_ttl(timedelta(minutes=15))
        .with_grants(api.VideoGrants(room_join=True, room=room, can_publish=True, can_subscribe=True))
        .with_room_config(api.RoomConfiguration(agents=[dispatch]))
        .to_jwt()
    )


@router.post("/session")
async def session(
    body: SessionRequest,
    request: Request,
    chat: Annotated[ChatModel, Depends(chat_model)],
    caller: Annotated[Caller, Depends(attested_device)],
):
    config = config_of(request)
    if not voice_configured(config) or not chat.available():
        return JSONResponse({"code": "voice_disabled"}, status_code=503)
    device_id = caller.device.id
    for slot in body.slots:
        if await questions.grading_spec(slot.point_id, slot.question_id, device_id) is None:
            return JSONResponse({"code": "unknown_question"}, status_code=404)
    if not await store.consume_voice(device_id, config.voice_sessions_per_day):
        return JSONResponse({"code": "voice_exhausted"}, status_code=429)
    room = f"mock-{uuid.uuid4().hex[:12]}"
    metadata = {"deviceId": str(device_id), "slots": [s.model_dump(by_alias=True) for s in body.slots]}
    return {"url": config.livekit_url, "token": room_token(config, device_id, room, metadata), "room": room}


class FailureReport(BaseModel):
    room: str = Field(max_length=64)
    stage: str = Field(max_length=32)
    error: str = Field(max_length=1000)


@router.post("/failed", status_code=204)
async def failed(body: FailureReport, caller: Annotated[Caller, Depends(attested_device)]) -> Response:
    log.warning("Voice fell back on device %s in %s at %s: %s", caller.device.id, body.room, body.stage, body.error)
    return Response(status_code=204)
