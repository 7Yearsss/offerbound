"""Writes deep-dive and behavioral questions about the candidate's own work, each with its rubric (P2)."""

import json
import secrets
from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field

from app.ai import ChatModel, ChatRequest, Message, PromptRegistry, Tier, structured_call
from app.catalog.questions import PersonalQuestion, RubricItem

PROMPT = "profile/questions"


class _Model(BaseModel):
    model_config = ConfigDict(populate_by_name=True)


class _Item(_Model):
    text: str = Field(min_length=1)
    weight: int = Field(ge=1, le=3)
    core: bool
    keywords: list[str] = Field(default_factory=list, max_length=6)


class _Question(_Model):
    kind: Literal["deep_dive", "behavioral"]
    project: str | None = None
    prompt: str = Field(min_length=1)
    reference_answer: str = Field(alias="referenceAnswer", min_length=1)
    rubric: list[_Item] = Field(min_length=2, max_length=6)


class _Questions(_Model):
    questions: list[_Question] = Field(min_length=3, max_length=10)


def _item() -> dict[str, Any]:
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["text", "weight", "core", "keywords"],
        "properties": {
            "text": {"type": "string"},
            "weight": {"type": "integer"},
            "core": {"type": "boolean"},
            "keywords": {"type": "array", "items": {"type": "string"}},
        },
    }


SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["questions"],
    "properties": {
        "questions": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["kind", "project", "prompt", "referenceAnswer", "rubric"],
                "properties": {
                    "kind": {"type": "string", "enum": ["deep_dive", "behavioral"]},
                    "project": {"type": ["string", "null"]},
                    "prompt": {"type": "string"},
                    "referenceAnswer": {"type": "string"},
                    "rubric": {"type": "array", "items": _item()},
                },
            },
        }
    },
}


def _question(q: _Question) -> PersonalQuestion:
    items = list(q.rubric)
    if not any(i.core for i in items):
        items[0] = items[0].model_copy(update={"core": True})
    # Rubric ids are unique across the set, so the app can keep every question's items in one list.
    question_id = f"pq-{secrets.token_hex(4)}"
    rubric = tuple(
        RubricItem(
            id=f"{question_id}.r{n + 1}",
            text=i.text,
            weight=i.weight,
            core=i.core,
            keywords=tuple(k.strip() for k in i.keywords if k.strip()),
        )
        for n, i in enumerate(items)
    )
    project = (q.project or "").strip() or None
    return PersonalQuestion(question_id, q.kind, project, q.prompt.strip(), q.reference_answer.strip(), rubric)


async def write_questions(
    chat: ChatModel, profile: dict[str, Any], prompts: PromptRegistry | None = None
) -> list[PersonalQuestion]:
    prompt = (prompts or PromptRegistry()).get(PROMPT)
    target = str(profile.get("targetRole") or "") or "not stated"
    text = prompt.render(profile=json.dumps(profile, ensure_ascii=False, indent=1), target=target)
    request = ChatRequest(Tier.STRONG, PROMPT, prompt.version, (Message.user(text),), 0.5, 4000, SCHEMA)
    result = await structured_call(chat, request, _Questions)
    return [_question(q) for q in result.questions]
