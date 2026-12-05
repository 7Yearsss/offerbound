"""The candidate's documents and profile.

GET    /api/v1/profile                      {documents: [...], profile: {...} | null}
POST   /api/v1/profile/documents            {kind, title, text} -> 201, same shape, profile rebuilt
DELETE /api/v1/profile/documents/{id}       same shape, profile rebuilt from what's left
POST   /api/v1/profile/questions            same shape, with questions written for this profile (P2); counts as one
                                            AI feedback against the daily quota (429 `quota_exhausted`), 409
                                            `no_profile` before there is one
DELETE /api/v1/profile                      204, everything gone
The profile carries `focus`: catalog point ids the target job is likely to be interviewed on, most important first.
Text is extracted on the phone; the server never sees the files. 503 `ai_unavailable` leaves the document saved
and the previous profile in place.
"""

import logging
import uuid
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, Request, Response
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

from app.account import store as accounts
from app.account.auth import Caller, attested_device, config_of, current_device
from app.ai import AiError, ChatModel
from app.catalog import questions
from app.profile import store
from app.profile.extract import extract
from app.profile.focus import focus_points
from app.profile.questions import write_questions

log = logging.getLogger(__name__)
router = APIRouter(prefix="/api/v1/profile", tags=["profile"])

MAX_DOCUMENTS = 10


class NewDocument(BaseModel):
    kind: Literal["resume", "job", "notes"]
    title: str = Field(min_length=1, max_length=120)
    text: str = Field(min_length=20, max_length=30_000)


def chat_model(request: Request) -> ChatModel:
    return request.app.state.chat_model


async def _state(device_id: uuid.UUID) -> dict[str, object]:
    return {
        "documents": [d.summary() for d in await store.documents(device_id)],
        "profile": await store.profile(device_id),
        "questions": [q.to_json() for q in await questions.personal_questions(device_id)],
    }


async def _rebuild(chat: ChatModel, device_id: uuid.UUID) -> JSONResponse | None:
    documents = await store.documents(device_id)
    if not documents:
        await store.save_profile(device_id, None)
        await questions.replace_personal_questions(device_id, [])
        return None
    if not chat.available():
        return JSONResponse({"code": "ai_disabled", **await _state(device_id)}, status_code=503)
    try:
        profile = await extract(chat, [(d.kind, d.title, d.text) for d in documents])
    except AiError as error:
        log.warning("Profile extraction failed: %s", error)
        return JSONResponse({"code": "ai_unavailable", **await _state(device_id)}, status_code=503)
    data = profile.to_json()
    try:
        # The points the target job is likely to be interviewed on (P4). Best effort: the profile stands without it.
        data["focus"] = await focus_points(chat, data, await questions.available_points())
    except AiError as error:
        log.warning("Matching the job against the bank failed: %s", error)
        data["focus"] = []
    await store.save_profile(device_id, data)
    return None


@router.get("")
async def get_profile(caller: Annotated[Caller, Depends(current_device)]) -> dict[str, object]:
    return await _state(caller.device.id)


@router.post("/documents", status_code=201)
async def add_document(
    body: NewDocument,
    chat: Annotated[ChatModel, Depends(chat_model)],
    caller: Annotated[Caller, Depends(attested_device)],
):
    device_id = caller.device.id
    if len(await store.documents(device_id)) >= MAX_DOCUMENTS:
        return JSONResponse({"code": "too_many_documents"}, status_code=409)
    await store.add_document(device_id, body.kind, body.title.strip(), body.text.strip())
    return await _rebuild(chat, device_id) or JSONResponse(await _state(device_id), status_code=201)


@router.delete("/documents/{document_id}")
async def delete_document(
    document_id: uuid.UUID,
    chat: Annotated[ChatModel, Depends(chat_model)],
    caller: Annotated[Caller, Depends(attested_device)],
):
    if not await store.delete_document(caller.device.id, document_id):
        return JSONResponse({"code": "unknown_document"}, status_code=404)
    return await _rebuild(chat, caller.device.id) or await _state(caller.device.id)


@router.post("/questions")
async def generate_questions(
    request: Request,
    chat: Annotated[ChatModel, Depends(chat_model)],
    caller: Annotated[Caller, Depends(attested_device)],
):
    device_id = caller.device.id
    profile = await store.profile(device_id)
    if profile is None:
        return JSONResponse({"code": "no_profile"}, status_code=409)
    if not chat.available():
        return JSONResponse({"code": "ai_disabled"}, status_code=503)
    limit = config_of(request).free_feedbacks_per_day
    if await accounts.consume(device_id, limit) is None:
        usage = await accounts.quota(device_id, limit)
        return JSONResponse({"code": "quota_exhausted", "quota": usage.to_json()}, status_code=429)
    try:
        written = await write_questions(chat, profile)
    except AiError as error:
        log.warning("Writing personal questions failed: %s", error)
        await accounts.refund(device_id)
        return JSONResponse({"code": "ai_unavailable", **await _state(device_id)}, status_code=503)
    await questions.replace_personal_questions(device_id, written)
    return await _state(device_id)


@router.delete("", status_code=204)
async def forget(caller: Annotated[Caller, Depends(current_device)]) -> Response:
    await store.forget(caller.device.id)
    await questions.replace_personal_questions(caller.device.id, [])
    return Response(status_code=204)
