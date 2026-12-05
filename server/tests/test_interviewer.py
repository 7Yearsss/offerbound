import json

import pytest

from app.ai import AiError
from app.catalog.questions import GradingSpec, RubricItem
from app.mock.interviewer import FollowUp, Interviewer, problems
from app.mock.lines import FALLBACK, interview_lines
from tests.fakes import ScriptedModel

SPEC = GradingSpec(
    "p",
    "P",
    "q1",
    "How would you cache this?",
    "Ref.",
    False,
    (RubricItem("r1", "Invalidation", 3, True), RubricItem("r2", "Stampede", 1, False)),
    follow_ups=("What if the cache goes down?",),
)


def reply(
    reaction: str = "Redis in front, okay.",
    follow_up: str | None = None,
    targets: str | None = None,
    intent: str = "answer",
):
    return json.dumps({"intent": intent, "reaction": reaction, "followUp": follow_up, "targets": targets})


async def test_asks_with_the_rubric_and_suggestions_in_the_prompt():
    model = ScriptedModel(
        by_prompt={"mock/follow-up": [reply(follow_up="  How do you invalidate on write?  ", targets="r1")]}
    )
    result = await Interviewer(model).follow_up(SPEC, "I'd put Redis in front.")
    assert result.reaction == "Redis in front, okay."
    assert result.follow_up == "How do you invalidate on write?" and result.targets == "r1"
    prompt = model.requests[0].messages[0].content
    assert "- r1 (core): Invalidation" in prompt and "- What if the cache goes down?" in prompt
    assert model.requests[0].temperature == 0.3


async def test_moving_on_is_null():
    model = ScriptedModel(by_prompt={"mock/follow-up": [reply()]})
    assert (await Interviewer(model).follow_up(SPEC, "A full answer.")).follow_up is None


async def test_the_streamed_reaction_arrives_before_the_follow_up_is_written():
    model = ScriptedModel(by_prompt={"mock/follow-up": [reply('Redis in front, "okay".', "Why Redis?", "r1")]})
    heard: list[str] = []
    result = await Interviewer(model).follow_up_streaming(SPEC, "Redis.", heard.append)
    assert heard == ['Redis in front, "okay".'] and result.follow_up == "Why Redis?"


async def test_an_unusable_stream_is_an_error():
    model = ScriptedModel(by_prompt={"mock/follow-up": [reply("", "Why?", "r7")]})
    with pytest.raises(AiError):
        await Interviewer(model).follow_up_streaming(SPEC, "Redis.", lambda _: None)


def test_long_or_empty_lines_and_unknown_targets_are_problems():
    long = FollowUp.model_validate({"reaction": "so " * 21, "followUp": "why " * 41, "targets": "r9"})
    assert problems(long, ["r1", "r2"]) == [
        "reaction has more than 20 words",
        "followUp has more than 40 words",
        "\"r9\" is not one of the rubric ids ['r1', 'r2']",
    ]
    assert problems(FollowUp.model_validate({"reaction": " ", "followUp": " ", "targets": None}), ["r1"]) == [
        "reaction is empty",
        "followUp is empty; use null to move on",
    ]


async def test_interview_lines_are_written_for_the_questions():
    specs = [SPEC, SPEC, SPEC]
    lines = {
        "opening": "Hi, today is caching.",
        "transitions": ["Next, more caching.", "Last one."],
        "closing": "Done.",
    }
    model = ScriptedModel(by_prompt={"mock/lines": [json.dumps(lines)]})
    result = await interview_lines(model, specs)
    assert result.opening == "Hi, today is caching." and result.transition(2) == "Last one." and result.generated
    request = model.requests[0]
    assert "exactly 2 lines" in request.messages[0].content
    assert request.json_schema and request.json_schema["properties"]["transitions"]["minItems"] == 2
    assert not FALLBACK.generated and FALLBACK.transition(1)


async def test_a_reaction_that_praises_is_not_said_but_the_follow_up_stands():
    model = ScriptedModel(by_prompt={"mock/follow-up": [reply("Redis, impressive work.", "Why Redis?", "r1")]})
    heard: list[str] = []
    result = await Interviewer(model).follow_up_streaming(SPEC, "Redis.", heard.append)
    assert heard == [] and result.reaction == "" and result.follow_up == "Why Redis?"
    assert model.requests[0].tier == "realtime"


async def test_a_question_back_gets_a_longer_reply_and_no_follow_up():
    answer = "Sure. Assume one region and about ten thousand reads a second; the rest is your call. Go ahead."
    model = ScriptedModel(by_prompt={"mock/follow-up": [reply(answer, intent="clarify")]})
    heard: list[str] = []
    result = await Interviewer(model).follow_up_streaming(SPEC, "How many reads should I plan for?", heard.append)
    assert heard == [answer] and result.intent == "clarify" and result.follow_up is None


async def test_after_the_follow_up_the_prompt_says_so_and_no_second_one_is_asked():
    model = ScriptedModel(by_prompt={"mock/follow-up": [reply("Write-through, okay.", "And then?", "r1")]})
    result = await Interviewer(model).follow_up(SPEC, "Write-through.", asked="How do you invalidate?")
    assert result.follow_up is None
    assert "already asked your one follow-up" in model.requests[0].messages[0].content


def test_a_follow_up_on_a_non_answer_is_a_problem():
    turn = FollowUp.model_validate({"intent": "pass", "reaction": "Okay.", "followUp": "Why?", "targets": None})
    assert problems(turn, ["r1"]) == ['followUp must be null when intent is "pass"']
