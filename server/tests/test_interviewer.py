import json

from app.catalog.questions import GradingSpec, RubricItem
from app.mock.interviewer import FollowUp, Interviewer, problems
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


async def test_asks_with_the_rubric_and_suggestions_in_the_prompt():
    reply = json.dumps({"followUp": "  Okay. How do you invalidate on write?  ", "targets": "r1"})
    model = ScriptedModel(by_prompt={"mock/follow-up": [reply]})
    result = await Interviewer(model).follow_up(SPEC, "I'd put Redis in front.")
    assert result.follow_up == "Okay. How do you invalidate on write?" and result.targets == "r1"
    prompt = model.requests[0].messages[0].content
    assert "- r1 (core): Invalidation" in prompt and "- What if the cache goes down?" in prompt
    assert model.requests[0].temperature == 0.3


async def test_moving_on_is_null():
    model = ScriptedModel(by_prompt={"mock/follow-up": [json.dumps({"followUp": None, "targets": None})]})
    assert (await Interviewer(model).follow_up(SPEC, "A full answer.")).follow_up is None


def test_long_or_empty_follow_ups_and_unknown_targets_are_problems():
    long = FollowUp.model_validate({"followUp": "why " * 41, "targets": "r9"})
    assert problems(long, ["r1", "r2"]) == [
        "followUp has more than 40 words",
        "\"r9\" is not one of the rubric ids ['r1', 'r2']",
    ]
    assert problems(FollowUp.model_validate({"followUp": " ", "targets": None}), ["r1"]) == [
        "followUp is empty; use null to move on"
    ]
