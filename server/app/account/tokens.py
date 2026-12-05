"""Bearer tokens: `<device id>.<expiry>.<signature>`, HMAC-SHA256 over the first two parts. Stateless, so any
instance can check them; revoking a device is a flag on its row."""

import base64
import hashlib
import hmac
import time
import uuid


def _sign(secret: str, payload: str) -> str:
    digest = hmac.new(secret.encode(), payload.encode(), hashlib.sha256).digest()
    return base64.urlsafe_b64encode(digest).rstrip(b"=").decode()


def issue(secret: str, device_id: uuid.UUID, ttl_seconds: int, now: float | None = None) -> str:
    payload = f"{device_id}.{int((now or time.time()) + ttl_seconds)}"
    return f"{payload}.{_sign(secret, payload)}"


def read(secret: str, token: str, now: float | None = None) -> uuid.UUID | None:
    try:
        device, expiry, signature = token.split(".")
        payload = f"{device}.{expiry}"
        if not hmac.compare_digest(signature, _sign(secret, payload)):
            return None
        if int(expiry) < (now or time.time()):
            return None
        return uuid.UUID(device)
    except ValueError:
        return None
