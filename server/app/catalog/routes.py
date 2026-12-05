"""Read-only catalog API. Responses carry ETags so the app can poll cheaply (If-None-Match -> 304)."""

import hashlib
import json
from typing import Any

from fastapi import APIRouter, HTTPException, Request, Response
from sqlalchemy import text

from app import db

router = APIRouter(prefix="/api/v1/catalog", tags=["catalog"])


def _respond(request: Request, body: Any) -> Response:
    payload = json.dumps(body, ensure_ascii=False, separators=(",", ":")).encode()
    etag = '"' + hashlib.sha256(payload).hexdigest()[:32] + '"'
    headers = {"ETag": etag, "Cache-Control": "no-cache"}
    match = request.headers.get("if-none-match")
    if match and etag in [m.strip() for m in match.split(",")]:
        return Response(status_code=304, headers=headers)
    return Response(content=payload, media_type="application/json", headers=headers)


@router.get("/tracks")
async def tracks(request: Request) -> Response:
    async with db.connect() as conn:
        rows = (
            (
                await conn.execute(
                    text("""
            select t.id, t.title, t.kind,
              count(p.id) filter (where p.available) as written, count(p.id) as planned
            from track t left join knowledge_point p on p.track_id = t.id
            group by t.id order by t.position""")
                )
            )
            .mappings()
            .all()
        )
    return _respond(request, [dict(r) for r in rows])


@router.get("/tracks/{track_id}")
async def track(track_id: str, request: Request) -> Response:
    async with db.connect() as conn:
        head = (
            (await conn.execute(text("select id, title, kind, levels from track where id = :id"), {"id": track_id}))
            .mappings()
            .first()
        )
        if head is None:
            raise HTTPException(status_code=404)
        domains = (
            (
                await conn.execute(
                    text("select id, title from domain where track_id = :id order by position"), {"id": track_id}
                )
            )
            .mappings()
            .all()
        )
        points = (
            (
                await conn.execute(
                    text("""
            select id, title, priority, available, domain_id from knowledge_point
            where track_id = :id order by position"""),
                    {"id": track_id},
                )
            )
            .mappings()
            .all()
        )
    by_domain: dict[str, list[dict[str, Any]]] = {d["id"]: [] for d in domains}
    for p in points:
        by_domain.setdefault(p["domain_id"], []).append(
            {"id": p["id"], "title": p["title"], "priority": p["priority"], "available": p["available"]}
        )
    body = {
        "id": head["id"],
        "title": head["title"],
        "kind": head["kind"],
        "levels": list(head["levels"]),
        "domains": [{"id": d["id"], "title": d["title"], "points": by_domain[d["id"]]} for d in domains],
    }
    return _respond(request, body)


@router.get("/points/{point_id}")
async def point(point_id: str, request: Request) -> Response:
    async with db.connect() as conn:
        row = (
            (
                await conn.execute(
                    text("""
            select id, track_id, domain_id, title, levels, importance, prerequisites,
              card, rubric, common_mistakes, follow_ups, questions
            from knowledge_point where id = :id and available"""),
                    {"id": point_id},
                )
            )
            .mappings()
            .first()
        )
    if row is None:
        raise HTTPException(status_code=404)
    body = {
        "id": row["id"],
        "track": row["track_id"],
        "domain": row["domain_id"],
        "title": row["title"],
        "levels": list(row["levels"]),
        "importance": row["importance"],
        "prerequisites": list(row["prerequisites"]),
        "card": row["card"],
        "rubric": row["rubric"],
        "commonMistakes": row["common_mistakes"],
        "followUps": row["follow_ups"],
        "questions": row["questions"],
    }
    return _respond(request, body)
