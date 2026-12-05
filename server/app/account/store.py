"""Devices, challenges and daily usage in Postgres."""

import secrets
import uuid
from dataclasses import dataclass
from datetime import UTC, date, datetime, time, timedelta

from sqlalchemy import text

from app import db

CHALLENGE_TTL = timedelta(minutes=5)


@dataclass(frozen=True, slots=True)
class Device:
    id: uuid.UUID
    key_id: bytes | None
    public_key: bytes | None
    sign_count: int
    environment: str
    revoked: bool


@dataclass(frozen=True, slots=True)
class Quota:
    used: int
    limit: int
    resets_at: datetime

    @property
    def remaining(self) -> int:
        return max(0, self.limit - self.used)

    def to_json(self) -> dict[str, object]:
        return {
            "used": self.used,
            "limit": self.limit,
            "remaining": self.remaining,
            "resetsAt": self.resets_at.isoformat().replace("+00:00", "Z"),
        }


def today() -> date:
    return datetime.now(UTC).date()


def resets_at(day: date) -> datetime:
    return datetime.combine(day + timedelta(days=1), time(), tzinfo=UTC)


async def new_challenge() -> bytes:
    value = secrets.token_bytes(32)
    async with db.transaction() as conn:
        await conn.execute(text("delete from attest_challenge where expires_at < now()"))
        await conn.execute(
            text("insert into attest_challenge (value, expires_at) values (:v, :e)"),
            {"v": value, "e": datetime.now(UTC) + CHALLENGE_TTL},
        )
    return value


async def take_challenge(value: bytes) -> bool:
    """A challenge works once, within its lifetime."""
    async with db.transaction() as conn:
        row = await conn.scalar(
            text("delete from attest_challenge where value = :v and expires_at >= now() returning 1"), {"v": value}
        )
    return row is not None


async def create_device(
    environment: str, key_id: bytes | None = None, public_key: bytes | None = None, receipt: bytes | None = None
) -> uuid.UUID:
    device_id = uuid.uuid4()
    async with db.transaction() as conn:
        await conn.execute(
            text("""
            insert into device (id, key_id, public_key, environment, receipt)
            values (:id, :key_id, :public_key, :environment, :receipt)"""),
            {
                "id": device_id,
                "key_id": key_id,
                "public_key": public_key,
                "environment": environment,
                "receipt": receipt,
            },
        )
    return device_id


def _device(row) -> Device:
    return Device(row.id, row.key_id, row.public_key, row.sign_count, row.environment, row.revoked)


async def device(device_id: uuid.UUID) -> Device | None:
    async with db.connect() as conn:
        row = (
            await conn.execute(
                text("select id, key_id, public_key, sign_count, environment, revoked from device where id = :id"),
                {"id": device_id},
            )
        ).first()
    return _device(row) if row else None


async def device_by_key(key_id: bytes) -> Device | None:
    async with db.connect() as conn:
        row = (
            await conn.execute(
                text("select id, key_id, public_key, sign_count, environment, revoked from device where key_id = :k"),
                {"k": key_id},
            )
        ).first()
    return _device(row) if row else None


async def advance_counter(device_id: uuid.UUID, count: int) -> bool:
    """Stores a newer assertion counter; False if another request already used this one (a replay)."""
    async with db.transaction() as conn:
        row = await conn.scalar(
            text("""
            update device set sign_count = :c, last_seen_at = now()
            where id = :id and sign_count < :c returning 1"""),
            {"id": device_id, "c": count},
        )
    return row is not None


async def quota(device_id: uuid.UUID, limit: int) -> Quota:
    day = today()
    async with db.connect() as conn:
        used = await conn.scalar(
            text("select feedbacks from ai_usage where device_id = :d and day = :day"), {"d": device_id, "day": day}
        )
    return Quota(used or 0, limit, resets_at(day))


async def consume(device_id: uuid.UUID, limit: int) -> Quota | None:
    """Takes one feedback from today's quota; None when it's used up."""
    day = today()
    async with db.transaction() as conn:
        used = await conn.scalar(
            text("""
            insert into ai_usage (device_id, day, feedbacks) values (:d, :day, 1)
            on conflict (device_id, day) do update set feedbacks = ai_usage.feedbacks + 1
              where ai_usage.feedbacks < :limit
            returning feedbacks"""),
            {"d": device_id, "day": day, "limit": limit},
        )
    return Quota(used, limit, resets_at(day)) if used is not None and used <= limit else None


async def consume_turn(device_id: uuid.UUID, limit: int) -> bool:
    """Counts one AI interview turn; False past today's cap."""
    async with db.transaction() as conn:
        turns = await conn.scalar(
            text("""
            insert into ai_usage (device_id, day, mock_turns) values (:d, :day, 1)
            on conflict (device_id, day) do update set mock_turns = ai_usage.mock_turns + 1
              where ai_usage.mock_turns < :limit
            returning mock_turns"""),
            {"d": device_id, "day": today(), "limit": limit},
        )
    return turns is not None and turns <= limit


async def consume_voice(device_id: uuid.UUID, limit: int) -> bool:
    """Counts one real-time voice interview; False past today's cap."""
    async with db.transaction() as conn:
        sessions = await conn.scalar(
            text("""
            insert into ai_usage (device_id, day, voice_sessions) values (:d, :day, 1)
            on conflict (device_id, day) do update set voice_sessions = ai_usage.voice_sessions + 1
              where ai_usage.voice_sessions < :limit
            returning voice_sessions"""),
            {"d": device_id, "day": today(), "limit": limit},
        )
    return sessions is not None and sessions <= limit


async def refund(device_id: uuid.UUID) -> None:
    async with db.transaction() as conn:
        await conn.execute(
            text("""
            update ai_usage set feedbacks = feedbacks - 1
            where device_id = :d and day = :day and feedbacks > 0"""),
            {"d": device_id, "day": today()},
        )
