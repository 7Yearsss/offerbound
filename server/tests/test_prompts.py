import pytest

from app.ai import PromptRegistry


def test_judge_prompt_renders_and_has_a_stable_version():
    prompt = PromptRegistry().get("feedback/judge")
    assert len(prompt.version) == 8
    assert PromptRegistry().get("feedback/judge").version == prompt.version
    text = prompt.render(question="Q?", reference="R.", rubric="- r1 (weight 1): x", answer="A")
    assert "{{" not in text and "<answer>\nA\n</answer>" in text


def test_missing_values_and_bad_ids_are_refused():
    prompt = PromptRegistry().get("feedback/judge")
    with pytest.raises(ValueError, match="needs a value for answer"):
        prompt.render(question="Q", reference="R", rubric="x")
    with pytest.raises(ValueError, match="Bad prompt id"):
        PromptRegistry().get("../secrets")
