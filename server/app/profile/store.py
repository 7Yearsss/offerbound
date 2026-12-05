"""Documents and the derived profile, per device."""

import json
import uuid
from dataclasses import dataclass
from datetime import datetime
from typing import Any

from sqlalchemy import text

from app import db


@dataclass(frozen=True, slots=True)
class Document:
    id: uuid.UUID
    kind: str
    title: str
    text: str
    created_at: datetime

    def summary(self) -> dict[str, Any]:
        return {
            "id": str(self.id),
            "kind": self.kind,
            "title": self.title,
            "characters": len(self.text),
            "createdAt": self.created_at.isoformat().replace("+00:00", "Z"),
        }


async def documents(device_id: uuid.UUID) -> list[Document]:
    async with db.connect() as conn:
        rows = (
            await conn.execute(
                text("""
            select id, kind, title, body, created_at from profile_document
            where device_id = :d order by created_at"""),
                {"d": device_id},
            )
        ).all()
    return [Document(r.id, r.kind, r.title, r.body, r.created_at) for r in rows]


async def add_document(device_id: uuid.UUID, kind: str, title: str, body: str) -> uuid.UUID:
    document_id = uuid.uuid4()
    async with db.transaction() as conn:
        await conn.execute(
            text("""
            insert into profile_document (id, device_id, kind, title, body)
            values (:id, :d, :kind, :title, :body)"""),
            {"id": document_id, "d": device_id, "kind": kind, "title": title, "body": body},
        )
    return document_id


async def delete_document(device_id: uuid.UUID, document_id: uuid.UUID) -> bool:
    async with db.transaction() as conn:
        gone = await conn.scalar(
            text("delete from profile_document where id = :id and device_id = :d returning 1"),
            {"id": document_id, "d": device_id},
        )
    return gone is not None


async def profile(device_id: uuid.UUID) -> dict[str, Any] | None:
    async with db.connect() as conn:
        value = await conn.scalar(text("select data from profile where device_id = :d"), {"d": device_id})
    if value is None:
        return None
    return json.loads(value) if isinstance(value, str) else value


async def save_profile(device_id: uuid.UUID, data: dict[str, Any] | None) -> None:
    async with db.transaction() as conn:
        if data is None:
            await conn.execute(text("delete from profile where device_id = :d"), {"d": device_id})
            return
        await conn.execute(
            text("""
            insert into profile (device_id, data, updated_at) values (:d, cast(:data as jsonb), now())
            on conflict (device_id) do update set data = excluded.data, updated_at = now()"""),
            {"d": device_id, "data": json.dumps(data, ensure_ascii=False)},
        )


async def forget(device_id: uuid.UUID) -> None:
    """Everything the candidate added and everything derived from it."""
    async with db.transaction() as conn:
        await conn.execute(text("delete from profile_document where device_id = :d"), {"d": device_id})
        await conn.execute(text("delete from profile where device_id = :d"), {"d": device_id})
