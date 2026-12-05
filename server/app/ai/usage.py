"""Every gateway attempt is written to ai_call (who called, which model, tokens, latency, outcome)."""

import logging
from dataclasses import asdict, dataclass
from typing import Protocol

from sqlalchemy import text

from app import db

log = logging.getLogger(__name__)


@dataclass(frozen=True, slots=True)
class Call:
    prompt_id: str
    prompt_version: str | None
    tier: str
    model: str | None
    input_tokens: int
    output_tokens: int
    latency_ms: int
    ok: bool
    error: str | None = None


class UsageRecorder(Protocol):
    async def record(self, call: Call) -> None: ...


class DbUsageRecorder:
    async def record(self, call: Call) -> None:
        try:
            async with db.transaction() as conn:
                await conn.execute(
                    text("""
                    insert into ai_call (prompt_id, prompt_version, tier, model, input_tokens, output_tokens,
                      latency_ms, ok, error)
                    values (:prompt_id, :prompt_version, :tier, :model, :input_tokens, :output_tokens,
                      :latency_ms, :ok, :error)"""),
                    asdict(call),
                )
        except Exception:  # the log must never break a feature
            log.warning("Could not record AI call for %s", call.prompt_id, exc_info=True)


class NoUsageRecorder:
    async def record(self, call: Call) -> None:
        return None
