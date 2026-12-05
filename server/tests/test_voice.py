import json
import uuid

import jwt
import pytest

from app.catalog.questions import GradingSpec, RubricItem
from app.main import create_app
from app.mock.lines import FALLBACK, Lines
from app.settings import Settings
from app.voice.routes import room_token
from app.voice.script import Decision, InterviewScript, Say, Tell
from tests.conftest import client_for
from tests.fakes import ScriptedModel


def spec(n: int) -> GradingSpec:
    return GradingSpec("p", "P", f"q{n}", f"Question {n}?", "", False, (RubricItem("r1", "x", core=True),))


def test_the_script_follows_the_decision_then_moves_on():
    lines = Lines("Hello.", ("On to question two.",), "Bye.")
    script = InterviewScript([spec(1), spec(2)], lines)
    opening = script.opening()
    assert opening[0] == Say("Hello.") and opening[-1] == Say("Question 1?")
    assert Tell({"type": "question", "index": 0, "pointId": "p", "questionId": "q1"}) in opening

    assert script.needs_decision(" Because. ")
    first = script.answered(" Because. ", Decision("Because, okay.", "Why that?"))
    assert first == [
        Tell({"type": "answer", "index": 0, "text": "Because.", "followUp": False}),
        Tell({"type": "followUp", "index": 0, "text": "Why that?"}),
        Say("Why that?"),
    ]
    assert script.needs_decision("Speed.")
    second = script.answered("Speed.", None)
    assert second[0] == Tell({"type": "answer", "index": 0, "text": "Speed.", "followUp": True})
    assert [s for s in second if isinstance(s, Say)] == [Say("On to question two."), Say("Question 2?")]

    last = script.answered("Done.", Decision("Done, okay.", None))
    assert last[-2:] == [Say("Bye."), Tell({"type": "done", "text": "Bye."})] and script.finished
    assert script.answered("more", None) == []


def test_a_question_back_or_a_repeat_keeps_the_question_and_a_pass_moves_on():
    script = InterviewScript([spec(1), spec(2)], Lines("Hello.", ("Next.",), "Bye."))
    script.opening()
    assert script.answered("Can I assume one region?", Decision("Yes, one region.", None, "clarify")) == []
    assert script.answered("Sorry, again?", Decision("Sure.", None, "repeat")) == [Say("Question 1?")]
    assert script.index == 0
    script.answered("Like this.", Decision("Okay.", "Why?"))
    assert script.answered("Pardon?", Decision("Sure.", None, "repeat")) == [Say("Why?")]
    passed = script.answered("No idea.", Decision("That's okay.", None, "pass"))
    assert passed[0] == Tell({"type": "answer", "index": 0, "text": "No idea.", "followUp": True})
    assert passed[-1] == Say("Question 2?") and script.index == 1


def test_without_generated_lines_the_fallbacks_are_said():
    script = InterviewScript([spec(1), spec(2)])
    assert script.opening()[0] == Say(FALLBACK.opening)
    assert script.answered("x", None)[1] == Say(FALLBACK.transition(1))


def test_an_empty_answer_goes_without_the_model():
    script = InterviewScript([spec(1)])
    script.opening()
    assert not script.needs_decision("  ")
    assert script.answered("  ", None)[-1] == Tell({"type": "done", "text": FALLBACK.closing})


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
        report = {"room": "mock-1", "stage": "microphone", "error": "AudioSession error"}
        assert (await client.post("/api/v1/voice/failed", json=report)).status_code == 204
