"""Who is calling: the bearer token names the device; on AI endpoints an App Attest assertion over the request body
proves the request comes from the app on that device (and can't be replayed)."""

import base64
import binascii
import secrets
from dataclasses import dataclass
from functools import lru_cache

from fastapi import HTTPException, Request

from app.account import store, tokens
from app.account.attest import AttestError, ReplayError, verify_assertion
from app.settings import Settings, settings


@lru_cache
def _random_secret() -> str:
    return secrets.token_urlsafe(32)


def token_secret(config: Settings) -> str:
    return config.token_secret or _random_secret()


def config_of(request: Request) -> Settings:
    return getattr(request.app.state, "settings", None) or settings()


def _unauthorized(code: str) -> HTTPException:
    return HTTPException(status_code=401, detail={"code": code})


@dataclass(frozen=True, slots=True)
class Caller:
    device: store.Device


async def current_device(request: Request) -> Caller:
    config = config_of(request)
    header = request.headers.get("authorization", "")
    if not header.lower().startswith("bearer "):
        raise _unauthorized("no_token")
    device_id = tokens.read(token_secret(config), header[7:].strip())
    if device_id is None:
        raise _unauthorized("bad_token")
    device = await store.device(device_id)
    if device is None or device.revoked:
        raise _unauthorized("unknown_device")
    return Caller(device)


async def attested_device(request: Request) -> Caller:
    """current_device, plus an assertion in X-App-Assertion signing the exact request body."""
    caller = await current_device(request)
    config = config_of(request)
    device = caller.device
    if device.environment == "unattested":
        if config.app_attest_required:
            raise _unauthorized("attestation_required")
        return caller
    raw = request.headers.get("x-app-assertion")
    if not raw or device.public_key is None:
        raise _unauthorized("no_assertion")
    try:
        assertion = base64.b64decode(raw, validate=True)
    except (binascii.Error, ValueError) as error:
        raise _unauthorized("bad_assertion") from error
    body = await request.body()
    try:
        count = verify_assertion(assertion, body, device.public_key, device.sign_count, config.app_id)
    except ReplayError as error:
        raise _unauthorized("replayed_assertion") from error
    except AttestError as error:
        raise _unauthorized("bad_assertion") from error
    if not await store.advance_counter(device.id, count):
        raise _unauthorized("replayed_assertion")
    return caller
