"""The whole server against a real Postgres: migrations, catalog import, the catalog API and feedback over SSE."""

import json

import httpx
import httpx2
import pytest
from sqlalchemy import text

from app import db
from app.ai import AiError, AiErrorKind, Gateway
from app.catalog import importer
from app.main import create_app
from app.settings import Settings
from tests.conftest import client_for
from tests.fakes import ScriptedModel

pytestmark = pytest.mark.integration


def sse(body: str) -> list[tuple[str, dict]]:
    events, name = [], None
    for line in body.splitlines():
        if line.startswith("event:"):
            name = line.split(":", 1)[1].strip()
        elif line.startswith("data:") and name:
            events.append((name, json.loads(line.split(":", 1)[1].strip())))
    return events


async def first_question(client: httpx.AsyncClient) -> tuple[str, dict, dict]:
    tracks = (await client.get("/api/v1/catalog/tracks")).json()
    track = (await client.get(f"/api/v1/catalog/tracks/{tracks[0]['id']}")).json()
    point_id = next(p["id"] for d in track["domains"] for p in d["points"] if p["available"])
    point = (await client.get(f"/api/v1/catalog/points/{point_id}")).json()
    return point_id, point, point["questions"][0]


async def test_catalog_api(config: Settings):
    async for client in client_for(create_app(config, ScriptedModel(available=False))):
        assert (await client.get("/health")).json() == {"status": "ok"}

        tracks = await client.get("/api/v1/catalog/tracks")
        assert tracks.status_code == 200
        body = tracks.json()
        assert body and {"id", "title", "kind", "written", "planned"} <= body[0].keys()
        assert all(t["planned"] >= t["written"] > 0 for t in body)

        again = await client.get("/api/v1/catalog/tracks", headers={"If-None-Match": tracks.headers["etag"]})
        assert again.status_code == 304

        point_id, point, question = await first_question(client)
        assert point["id"] == point_id and point["rubric"] and question["rubric"]
        assert {"commonMistakes", "followUps", "prerequisites"} <= point.keys()

        assert (await client.get("/api/v1/catalog/tracks/nope")).status_code == 404
        assert (await client.get("/api/v1/catalog/points/nope")).status_code == 404

        # The same bundle twice is a no-op.
        assert await importer.import_file(config.catalog_source) is False


async def test_feedback_streams_graded_items(config: Settings):
    holder: dict = {}
    model = ScriptedModel()
    async for client in client_for(create_app(config, model)):
        point_id, point, question = await first_question(client)
        ids = question["rubric"]
        answer = question["referenceAnswer"]
        quote = " ".join(answer.split()[:6])
        judged = json.dumps({"items": [{"id": i, "reason": "covered", "evidence": quote, "score": 2} for i in ids]})
        model.by_prompt["feedback/judge"] = [judged]
        model.by_prompt["feedback/coach-rewrite"] = ["A sharper answer"]
        tips = [{"rubricId": None, "title": f"Tip {n}", "detail": "Do it."} for n in range(3)]
        model.by_prompt["feedback/coach-tips"] = [json.dumps({"tips": tips})]

        response = await client.post(
            "/api/v1/feedback", json={"pointId": point_id, "questionId": question["id"], "answer": answer}
        )
        assert response.status_code == 200
        events = sse(response.text)
        names = [e[0] for e in events]
        assert names == ["item"] * len(ids) + ["overall"] + ["rewrite"] * 3 + ["tips", "done"]
        assert "".join(e[1]["delta"] for e in events if e[0] == "rewrite").strip() == "A sharper answer"
        assert [t["title"] for t in events[-2][1]["tips"]] == ["Tip 0", "Tip 1", "Tip 2"]
        assert all(e[1]["score"] == 2 and not e[1]["evidenceRejected"] for e in events if e[0] == "item")
        assert events[len(ids)][1] == {"overall": 5.0, "samples": 1}

        missing = await client.post(
            "/api/v1/feedback", json={"pointId": point_id, "questionId": "q99", "answer": answer}
        )
        assert missing.status_code == 404 and missing.json() == {"code": "unknown_question"}
        # A Coach failure keeps the grades.
        model.by_prompt["feedback/judge"] = [judged]
        model.by_prompt["feedback/coach-rewrite"] = [AiError(AiErrorKind.UNAVAILABLE, "down")]
        model.by_prompt["feedback/coach-tips"] = [json.dumps({"tips": tips})]
        body = {"pointId": point_id, "questionId": question["id"], "answer": answer}
        degraded = sse((await client.post("/api/v1/feedback", json=body)).text)
        assert [e[0] for e in degraded][-2:] == ["coach_error", "done"]
        assert degraded[-2][1] == {"code": "unavailable"}
        holder["ok"] = True
    assert holder


async def test_feedback_without_ai_is_503(config: Settings):
    async for client in client_for(create_app(config, ScriptedModel(available=False))):
        point_id, _, question = await first_question(client)
        response = await client.post(
            "/api/v1/feedback",
            json={"pointId": point_id, "questionId": question["id"], "answer": "anything at all here"},
        )
        assert response.status_code == 503 and response.json() == {"code": "ai_disabled"}


async def test_gateway_fails_over_and_logs_every_attempt(config: Settings):
    gateway_config = config.model_copy(
        update={"ai_gateway_url": "https://gw.test", "ai_gateway_key": "k", "ai_models_strong": ["primary", "backup"]}
    )
    responses = [
        httpx2.Response(503, json={"error": {"message": "busy"}}),
        httpx2.Response(
            200,
            json={
                "id": "1",
                "object": "chat.completion",
                "created": 0,
                "model": "backup",
                "choices": [{"index": 0, "finish_reason": "stop", "message": {"role": "assistant", "content": "hi"}}],
                "usage": {"prompt_tokens": 11, "completion_tokens": 2, "total_tokens": 13},
            },
        ),
    ]
    models: list[str] = []

    def handle(request: httpx2.Request) -> httpx2.Response:
        models.append(json.loads(request.content)["model"])
        return responses.pop(0)

    from app.ai import ChatRequest, Message, Tier

    async for _ in client_for(create_app(config, ScriptedModel(available=False))):
        completion = await Gateway(gateway_config, transport=httpx2.MockTransport(handle)).complete(
            ChatRequest(Tier.STRONG, "test/failover", "v1", (Message.user("hello"),))
        )
        assert completion.text == "hi" and completion.model == "backup"
        assert models == ["primary", "backup"]
        async with db.connect() as conn:
            rows = (
                await conn.execute(
                    text(
                        "select model, ok, error, input_tokens from ai_call"
                        " where prompt_id = 'test/failover' order by id"
                    )
                )
            ).all()
        assert [tuple(r) for r in rows] == [("primary", False, "HTTP 503", 0), ("backup", True, None, 11)]
