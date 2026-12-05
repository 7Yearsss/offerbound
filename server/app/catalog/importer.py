"""Loads the content bundle into Postgres. Idempotent: a bundle whose checksum was already imported is skipped."""

import asyncio
import hashlib
import json
import logging
from pathlib import Path

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncConnection

from app import db
from app.catalog.bundle import Bundle, Point, title_from_id

log = logging.getLogger(__name__)

_UPSERT_TRACK = text("""
    insert into track (id, title, kind, levels, position) values (:id, :title, :kind, :levels, :position)
    on conflict (id) do update set title = excluded.title, kind = excluded.kind,
      levels = excluded.levels, position = excluded.position""")

_UPSERT_DOMAIN = text("""
    insert into domain (id, track_id, title, position) values (:id, :track, :title, :position)
    on conflict (id) do update set track_id = excluded.track_id, title = excluded.title,
      position = excluded.position""")

_UPSERT_POINT = text("""
    insert into knowledge_point (id, track_id, domain_id, title, levels, importance, priority, available, position,
      prerequisites, card, rubric, common_mistakes, follow_ups, questions, updated_at)
    values (:id, :track, :domain, :title, :levels, :importance, :priority, :available, :position,
      :prerequisites, cast(:card as jsonb), cast(:rubric as jsonb), cast(:mistakes as jsonb),
      cast(:follow_ups as jsonb), cast(:questions as jsonb), now())
    on conflict (id) do update set track_id = excluded.track_id, domain_id = excluded.domain_id,
      title = excluded.title, levels = excluded.levels, importance = excluded.importance,
      priority = excluded.priority, available = excluded.available, position = excluded.position,
      prerequisites = excluded.prerequisites, card = excluded.card, rubric = excluded.rubric,
      common_mistakes = excluded.common_mistakes, follow_ups = excluded.follow_ups,
      questions = excluded.questions, updated_at = now()""")


async def import_file(path: Path) -> bool:
    """Imports the bundle at `path`; returns False when this exact bundle is already in the database."""
    raw = await asyncio.to_thread(path.read_bytes)
    return await import_bytes(raw)


async def import_bytes(raw: bytes) -> bool:
    checksum = hashlib.sha256(raw).hexdigest()
    async with db.transaction() as conn:
        # One import at a time, even with several server instances starting together.
        await conn.execute(text("select pg_advisory_xact_lock(hashtext('catalog_import'))"))
        seen = await conn.scalar(text("select 1 from catalog_import where checksum = :c"), {"c": checksum})
        if seen:
            return False
        bundle = Bundle.model_validate_json(raw)
        await _write(conn, bundle)
        await conn.execute(
            text("insert into catalog_import (checksum, bundle_version, point_count) values (:c, :v, :n)"),
            {"c": checksum, "v": bundle.version, "n": len(bundle.points)},
        )
    log.info("Imported catalog %s: %d tracks, %d written points", checksum[:12], len(bundle.tracks), len(bundle.points))
    return True


def _dump(value: object) -> str:
    return json.dumps(value, ensure_ascii=False)


async def _write(conn: AsyncConnection, bundle: Bundle) -> None:
    written: dict[str, Point] = {p.id: p for p in bundle.points}
    tracks, domains, points = [], [], []
    for t, track in enumerate(bundle.tracks):
        tracks.append({"id": track.id, "title": track.title, "kind": track.kind, "levels": track.levels, "position": t})
        for d, domain in enumerate(track.domains):
            domains.append({"id": domain.id, "track": track.id, "title": domain.title, "position": d})
            for e, entry in enumerate(domain.points):
                p = written.get(entry.id)
                points.append(
                    {
                        "id": entry.id,
                        "track": track.id,
                        "domain": domain.id,
                        "title": p.title if p else title_from_id(entry.id),
                        "levels": p.levels if p else [],
                        "importance": p.importance if p else 2,
                        "priority": entry.priority,
                        "available": entry.available and p is not None,
                        "position": e,
                        "prerequisites": p.prerequisites if p else [],
                        "card": _dump(p.card) if p else None,
                        "rubric": _dump(p.rubric) if p else None,
                        "mistakes": _dump(p.common_mistakes) if p else None,
                        "follow_ups": _dump(p.follow_ups) if p else None,
                        "questions": _dump(p.questions) if p else None,
                    }
                )
    if tracks:
        await conn.execute(_UPSERT_TRACK, tracks)
    if domains:
        await conn.execute(_UPSERT_DOMAIN, domains)
    if points:
        await conn.execute(_UPSERT_POINT, points)
    # Anything the bundle no longer has goes (points first: they reference domains and tracks).
    await conn.execute(
        text("delete from knowledge_point where not (id = any(:ids))"), {"ids": [p["id"] for p in points]}
    )
    await conn.execute(text("delete from domain where not (id = any(:ids))"), {"ids": [d["id"] for d in domains]})
    await conn.execute(text("delete from track where not (id = any(:ids))"), {"ids": [t["id"] for t in tracks]})
