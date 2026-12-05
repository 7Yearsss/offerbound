import pytest
from pydantic import BaseModel, Field

from app.ai import AiError, AiErrorKind, ChatRequest, Message, Tier, structured_call
from tests.fakes import ScriptedModel


class Grade(BaseModel):
    id: str = Field(min_length=1)
    score: int = Field(ge=0, le=2)


def request() -> ChatRequest:
    return ChatRequest(Tier.FAST, "test/grade", "v1", (Message.user("grade it"),))


async def test_parses_json_inside_code_fences():
    model = ScriptedModel('```json\n{"id": "r1", "score": 2}\n```')
    assert await structured_call(model, request(), Grade) == Grade(id="r1", score=2)
    assert model.requests[0].json_schema is not None


async def test_retries_once_with_the_problems_in_english():
    model = ScriptedModel('{"id": "r1", "score": 7}', '{"id": "r1", "score": 1}')
    assert (await structured_call(model, request(), Grade)).score == 1
    retry = model.requests[1].messages
    assert [m.role for m in retry] == ["user", "assistant", "user"]
    assert retry[2].content.startswith("That response can't be used.")
    assert "score: Input should be less than or equal to 2" in retry[2].content


async def test_extra_checks_count_as_problems():
    model = ScriptedModel('{"id": "r9", "score": 1}', '{"id": "r1", "score": 1}')
    result = await structured_call(model, request(), Grade, lambda g: [] if g.id == "r1" else ["unknown id"])
    assert result.id == "r1"
    assert "- unknown id" in model.requests[1].messages[-1].content


async def test_gives_up_after_two_bad_answers():
    model = ScriptedModel("not json", "still not json")
    with pytest.raises(AiError) as caught:
        await structured_call(model, request(), Grade)
    assert caught.value.kind is AiErrorKind.INVALID_OUTPUT
