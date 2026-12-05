import json

import pytest

from app.ai import AiError
from app.catalog.questions import GradingSpec, RubricItem
from app.feedback.coach import Coach, Tips, grade_lines, tips_problems
from app.feedback.judge import GradedItem
from tests.fakes import ScriptedModel

SPEC = GradingSpec(
    "p",
    "P",
    "q1",
    "Explain isolation levels.",
    "Reference.",
    False,
    (RubricItem("r1", "Names read committed", 3, True), RubricItem("r2", "Mentions MVCC", 1, False)),
)
ITEMS = (
    GradedItem("r1", "Names read committed", 3, True, 2, "read committed", "Clear.", False),
    GradedItem("r2", "Mentions MVCC", 1, False, 0, None, "Not mentioned.", False),
)
TIPS = json.dumps(
    {
        "tips": [
            {"rubricId": "r2", "title": "Name MVCC", "detail": "Say how readers avoid blocking."},
            {"rubricId": "r1", "title": "Lead with the level", "detail": "Open with read committed."},
            {"rubricId": None, "title": "Slow down", "detail": "Pause between points."},
        ]
    }
)


def test_grade_lines_show_score_and_reason():
    assert grade_lines(ITEMS) == "- r1 (2/2): Names read committed — Clear.\n- r2 (0/2): Mentions MVCC — Not mentioned."


async def test_rewrite_streams_with_the_grades_in_the_prompt():
    model = ScriptedModel(by_prompt={"feedback/coach-rewrite": ["I would use read committed"]})
    parts = [p async for p in Coach(model).rewrite(SPEC, "my answer", ITEMS)]
    assert "".join(parts).strip() == "I would use read committed"
    prompt = model.requests[0].messages[0].content
    assert "- r2 (0/2): Mentions MVCC" in prompt and "<answer>\nmy answer\n</answer>" in prompt


async def test_tips_need_three_known_items():
    bad = json.dumps({"tips": [{"rubricId": "r9", "title": "x", "detail": "y"}]})
    model = ScriptedModel(by_prompt={"feedback/coach-tips": [bad, TIPS]})
    tips = await Coach(model).tips(SPEC, "my answer", ITEMS)
    assert [t.title for t in tips] == ["Name MVCC", "Lead with the level", "Slow down"]
    fix = model.requests[1].messages[-1].content
    assert "give exactly 3 tips, not 1" in fix and '"r9" is not one of the rubric ids' in fix


def test_tips_problems_accept_null_for_delivery():
    assert tips_problems(Tips.model_validate_json(TIPS), ["r1", "r2"]) == []


async def test_errors_surface():
    from app.ai import AiErrorKind

    model = ScriptedModel(by_prompt={"feedback/coach-tips": [AiError(AiErrorKind.UNAVAILABLE, "down")]})
    with pytest.raises(AiError):
        await Coach(model).tips(SPEC, "a", ITEMS)
