"""Accounts against Postgres: App Attest registration, assertions on feedback, tokens, and the daily quota."""

import base64
import json

import pytest

from app.main import create_app
from app.settings import Settings
from tests.appattest import FakeCA, FakeDevice
from tests.conftest import client_for
from tests.fakes import ScriptedModel
from tests.test_integration import first_question

pytestmark = pytest.mark.integration


def judged(question: dict) -> str:
    quote = " ".join(question["referenceAnswer"].split()[:6])
    return json.dumps({"items": [{"id": i, "reason": "ok", "evidence": quote, "score": 2} for i in question["rubric"]]})


def coached(model: ScriptedModel, question: dict) -> None:
    model.by_prompt.setdefault("feedback/judge", []).append(judged(question))
    model.by_prompt.setdefault("feedback/coach-rewrite", []).append("Better")
    tips = [{"rubricId": None, "title": "T", "detail": "D"}] * 3
    model.by_prompt.setdefault("feedback/coach-tips", []).append(json.dumps({"tips": tips}))


async def test_attested_device_flow(config: Settings):
    strict = config.model_copy(update={"app_attest_required": True})
    app = create_app(strict, model := ScriptedModel())
    ca = FakeCA()
    app.state.attest_roots = [ca.root]
    device = FakeDevice(ca)
    async for client in client_for(app, register=False):
        assert (await client.post("/api/v1/devices", json={})).json() == {"code": "attestation_required"}

        challenge = base64.b64decode((await client.post("/api/v1/devices/challenge")).json()["challenge"])
        registration = {
            "keyId": device.b64(device.key_id),
            "attestation": device.b64(device.attest(challenge)),
            "challenge": device.b64(challenge),
        }
        created = await client.post("/api/v1/devices", json=registration)
        assert created.status_code == 201, created.text
        token = created.json()["token"]
        assert created.json()["quota"]["remaining"] == strict.free_feedbacks_per_day
        # A challenge works once.
        again = await client.post("/api/v1/devices", json=registration)
        assert again.status_code == 401 and again.json() == {"code": "stale_challenge"}

        auth = {"Authorization": f"Bearer {token}"}
        me = (await client.get("/api/v1/me", headers=auth)).json()
        assert me["environment"] == "development" and me["quota"]["used"] == 0

        point_id, _, question = await first_question(client)
        body = json.dumps({"pointId": point_id, "questionId": question["id"], "answer": question["referenceAnswer"]})
        coached(model, question)
        headers = {
            **auth,
            "Content-Type": "application/json",
            "X-App-Assertion": device.b64(device.assert_(body.encode())),
        }
        ok = await client.post("/api/v1/feedback", content=body, headers=headers)
        assert ok.status_code == 200 and "event: done" in ok.text
        # The same assertion again is a replay; none at all, or a token alone, isn't enough.
        replay = await client.post("/api/v1/feedback", content=body, headers=headers)
        assert replay.json() == {"code": "replayed_assertion"}
        bare = await client.post("/api/v1/feedback", content=body, headers={**auth, "Content-Type": "application/json"})
        assert bare.json() == {"code": "no_assertion"}
        tampered = {**headers, "X-App-Assertion": device.b64(device.assert_(b"another body"))}
        assert (await client.post("/api/v1/feedback", content=body, headers=tampered)).json() == {
            "code": "bad_assertion"
        }

        # A new session for the same key, by assertion over a fresh challenge.
        challenge = base64.b64decode((await client.post("/api/v1/devices/challenge")).json()["challenge"])
        session = await client.post(
            "/api/v1/devices/session",
            json={
                "keyId": device.b64(device.key_id),
                "challenge": device.b64(challenge),
                "assertion": device.b64(device.assert_(challenge)),
            },
        )
        assert session.status_code == 200 and session.json()["deviceId"] == me["deviceId"]


async def test_tokens_are_required(config: Settings):
    async for client in client_for(create_app(config, ScriptedModel()), register=False):
        response = await client.post("/api/v1/feedback", json={"pointId": "x", "questionId": "q1", "answer": "a"})
        assert response.status_code == 401 and response.json() == {"code": "no_token"}
        bad = await client.get("/api/v1/me", headers={"Authorization": "Bearer nope"})
        assert bad.json() == {"code": "bad_token"}


async def test_daily_quota_and_refunds(config: Settings):
    from app.ai import AiError, AiErrorKind

    limited = config.model_copy(update={"free_feedbacks_per_day": 2})
    model = ScriptedModel()
    async for client in client_for(create_app(limited, model)):
        point_id, _, question = await first_question(client)
        body = {"pointId": point_id, "questionId": question["id"], "answer": question["referenceAnswer"]}

        # A failed grading doesn't count.
        model.by_prompt["feedback/judge"] = [AiError(AiErrorKind.UNAVAILABLE, "down")]
        failed = await client.post("/api/v1/feedback", json=body)
        assert "event: error" in failed.text
        assert (await client.get("/api/v1/me")).json()["quota"]["used"] == 0

        for _ in range(2):
            coached(model, question)
            assert (await client.post("/api/v1/feedback", json=body)).status_code == 200
        over = await client.post("/api/v1/feedback", json=body)
        assert over.status_code == 429
        assert over.json()["code"] == "quota_exhausted" and over.json()["quota"]["remaining"] == 0


async def test_mock_follow_up(config: Settings):
    from app.ai import AiError, AiErrorKind

    capped = config.model_copy(update={"mock_turns_per_day": 2})
    model = ScriptedModel()
    async for client in client_for(create_app(capped, model)):
        point_id, _, question = await first_question(client)
        body = {"pointId": point_id, "questionId": question["id"], "answer": "I'd add a cache."}
        model.by_prompt["mock/follow-up"] = [
            json.dumps({"reaction": "A queue, okay.", "followUp": "Why there?", "targets": None})
        ]
        ok = await client.post("/api/v1/mock/follow-up", json=body)
        assert ok.json() == {"reaction": "A queue, okay.", "followUp": "Why there?", "targets": None}

        model.by_prompt["mock/follow-up"] = [AiError(AiErrorKind.UNAVAILABLE, "down")]
        down = await client.post("/api/v1/mock/follow-up", json=body)
        assert down.status_code == 503 and down.json() == {"code": "ai_unavailable"}

        capped_out = await client.post("/api/v1/mock/follow-up", json=body)
        assert capped_out.status_code == 429 and capped_out.json() == {"code": "turns_exhausted"}
        assert (await client.post("/api/v1/mock/follow-up", json={**body, "questionId": "q99"})).status_code == 404


async def test_mock_lines(config: Settings):
    model = ScriptedModel()
    async for client in client_for(create_app(config, model)):
        point_id, _, question = await first_question(client)
        slot = {"pointId": point_id, "questionId": question["id"]}
        lines = {"opening": "Hi, today is caching.", "transitions": ["Same topic, next one."], "closing": "Done."}
        model.by_prompt["mock/lines"] = [json.dumps(lines)]
        ok = await client.post("/api/v1/mock/lines", json={"slots": [slot, slot]})
        assert ok.status_code == 200 and ok.json() == lines
        missing = await client.post("/api/v1/mock/lines", json={"slots": [{**slot, "questionId": "q99"}]})
        assert missing.status_code == 404
