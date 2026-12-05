"""Device registration and the caller's account.

1. POST /api/v1/devices/challenge -> {challenge}
2. The app calls DCAppAttestService.attestKey with SHA256(challenge) and posts the result:
   POST /api/v1/devices {keyId, attestation, challenge} -> {deviceId, token, quota}
   Where App Attest isn't available (simulator) and the server allows it: POST /api/v1/devices {} -> same.
3. Later, a fresh token for the same key: POST /api/v1/devices/session {keyId, challenge, assertion}.
GET /api/v1/me -> {deviceId, environment, quota}.
"""

import base64
import binascii
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field

from app.account import store, tokens
from app.account.attest import AttestError, ReplayError, verify_assertion, verify_attestation
from app.account.auth import Caller, config_of, current_device, token_secret

router = APIRouter(prefix="/api/v1", tags=["account"])


def _b64(value: str, field: str) -> bytes:
    try:
        return base64.b64decode(value, validate=True)
    except (binascii.Error, ValueError) as error:
        raise HTTPException(status_code=400, detail={"code": f"bad_{field}"}) from error


class Register(BaseModel):
    key_id: str | None = Field(default=None, alias="keyId")
    attestation: str | None = None
    challenge: str | None = None


class Session(BaseModel):
    key_id: str = Field(alias="keyId")
    challenge: str
    assertion: str


async def _session(request: Request, device_id) -> dict[str, object]:
    config = config_of(request)
    token = tokens.issue(token_secret(config), device_id, config.token_ttl_days * 86400)
    usage = await store.quota(device_id, config.free_feedbacks_per_day)
    return {"deviceId": str(device_id), "token": token, "quota": usage.to_json()}


@router.post("/devices/challenge")
async def challenge() -> dict[str, str]:
    return {"challenge": base64.b64encode(await store.new_challenge()).decode()}


@router.post("/devices", status_code=201)
async def register(body: Register, request: Request) -> dict[str, object]:
    config = config_of(request)
    if body.attestation is None:
        if config.app_attest_required:
            raise HTTPException(status_code=401, detail={"code": "attestation_required"})
        return await _session(request, await store.create_device("unattested"))
    if body.key_id is None or body.challenge is None:
        raise HTTPException(status_code=400, detail={"code": "incomplete_attestation"})
    challenge = _b64(body.challenge, "challenge")
    if not await store.take_challenge(challenge):
        raise HTTPException(status_code=401, detail={"code": "stale_challenge"})
    key_id = _b64(body.key_id, "key_id")
    try:
        roots = getattr(request.app.state, "attest_roots", None)  # tests trust their own CA
        key = verify_attestation(_b64(body.attestation, "attestation"), key_id, challenge, config.app_id, roots)
    except AttestError as error:
        raise HTTPException(status_code=401, detail={"code": "bad_attestation"}) from error
    if await store.device_by_key(key_id) is not None:
        raise HTTPException(status_code=409, detail={"code": "key_already_registered"})
    device_id = await store.create_device(key.environment, key_id, key.public_key, key.receipt)
    return await _session(request, device_id)


@router.post("/devices/session")
async def session(body: Session, request: Request) -> dict[str, object]:
    config = config_of(request)
    challenge = _b64(body.challenge, "challenge")
    if not await store.take_challenge(challenge):
        raise HTTPException(status_code=401, detail={"code": "stale_challenge"})
    device = await store.device_by_key(_b64(body.key_id, "key_id"))
    if device is None or device.revoked or device.public_key is None:
        raise HTTPException(status_code=401, detail={"code": "unknown_device"})
    try:
        count = verify_assertion(
            _b64(body.assertion, "assertion"), challenge, device.public_key, device.sign_count, config.app_id
        )
    except ReplayError as error:
        raise HTTPException(status_code=401, detail={"code": "replayed_assertion"}) from error
    except AttestError as error:
        raise HTTPException(status_code=401, detail={"code": "bad_assertion"}) from error
    if not await store.advance_counter(device.id, count):
        raise HTTPException(status_code=401, detail={"code": "replayed_assertion"})
    return await _session(request, device.id)


@router.get("/me")
async def me(caller: Annotated[Caller, Depends(current_device)], request: Request) -> dict[str, object]:
    usage = await store.quota(caller.device.id, config_of(request).free_feedbacks_per_day)
    return {"deviceId": str(caller.device.id), "environment": caller.device.environment, "quota": usage.to_json()}
