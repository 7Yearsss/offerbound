import json
import uuid

import jwt
import pytest

from app.catalog.questions import GradingSpec, RubricItem
from app.main import create_app
from app.settings import Settings
from app.voice.routes import room_token
from app.voice.script import CLOSING, OPENING, InterviewScript, Say, Tell
from tests.conftest import client_for
from tests.fakes import ScriptedModel


def spec(n: int) -> GradingSpec:
    return GradingSpec("p", "P", f"q{n}", f"Question {n}?", "", False, (RubricItem("r1", "x", core=True),))


async def test_the_script_asks_one_follow_up_then_moves_on():
    asked: list[str] = []

    async def follow_up(s: GradingSpec, answer: str) -> str | None:
        asked.append(answer)
        return "Why that?" if s.question_id == "q1" else None

    script = InterviewScript([spec(1), spec(2)], follow_up)
    opening = script.opening()
    assert opening[0] == Say(OPENING) and opening[-1] == Say("Question 1?")
    assert Tell({"type": "question", "index": 0, "pointId": "p", "questionId": "q1"}) in opening

    first = await script.answered(" Because. ")
    assert first == [
        Tell({"type": "answer", "index": 0, "text": "Because.", "followUp": False}),
        Tell({"type": "followUp", "index": 0, "text": "Why that?"}),
        Say("Why that?"),
    ]
    second = await script.answered("Speed.")
    assert second[0] == Tell({"type": "answer", "index": 0, "text": "Speed.", "followUp": True})
    assert second[-1] == Say("Question 2?") and asked == ["Because."]

    last = await script.answered("Done.")
    assert last[-2:] == [Say(CLOSING), Tell({"type": "done"})] and script.finished
    assert await script.answered("more") == []


async def test_an_acknowledged_turn_skips_the_bridge():
    async def never_follow_up(s: GradingSpec, answer: str) -> str | None:
        return None

    script = InterviewScript([spec(1), spec(2)], never_follow_up)
    script.opening()
    ack = script.acknowledgement("Because.")
    assert ack is not None
    steps = await script.answered("Because.", acknowledged=True)
    assert [s for s in steps if isinstance(s, Say)] == [Say("Question 2?")]
    assert script.acknowledgement("  ") is None


async def test_an_empty_answer_skips_the_follow_up():
    async def never(s: GradingSpec, answer: str) -> str | None:
        raise AssertionError("not asked")

    script = InterviewScript([spec(1)], never)
    script.opening()
    assert (await script.answered("  "))[-1] == Tell({"type": "done"})


def test_the_token_grants_one_room_and_dispatches_the_interviewer():
    config = Settings(livekit_url="wss://lk", livekit_api_key="key", livekit_api_secret="s" * 32)
    device = uuid.uuid4()
    token = room_token(config, device, "mock-1", {"deviceId": str(device), "slots": []})
    claims = jwt.decode(token, "s" * 32, algorithms=["HS256"])
    assert claims["sub"] == f"device-{device}" and claims["video"]["room"] == "mock-1"
    dispatch = claims["roomConfig"]["agents"][0]
    assert dispatch["agentName"] == "interviewer" and json.loads(dispatch["metadata"])["deviceId"] == str(device)


@pytest.mark.integration
async def test_voice_sessions_need_livekit_and_count_against_the_cap(config: Settings):
    async for client in client_for(create_app(config, ScriptedModel())):
        body = {"slots": [{"pointId": "personal", "questionId": "pq-x"}]}
        assert (await client.post("/api/v1/voice/session", json=body)).json() == {"code": "voice_disabled"}

    voiced = config.model_copy(
        update={
            "livekit_url": "wss://lk",
            "livekit_api_key": "k",
            "livekit_api_secret": "s" * 32,
            "voice_sessions_per_day": 1,
        }
    )
    async for client in client_for(create_app(voiced, ScriptedModel())):
        missing = await client.post(
            "/api/v1/voice/session", json={"slots": [{"pointId": "personal", "questionId": "pq-x"}]}
        )
        assert missing.status_code == 404
        body = {"slots": [{"pointId": "beh-tell-me-about-yourself", "questionId": "q1"}]}
        first = await client.post("/api/v1/voice/session", json=body)
        assert first.status_code == 200, first.text
        assert first.json()["url"] == "wss://lk" and first.json()["room"].startswith("mock-")
        assert (await client.post("/api/v1/voice/session", json=body)).json() == {"code": "voice_exhausted"}
