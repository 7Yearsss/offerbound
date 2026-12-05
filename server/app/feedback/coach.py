"""Coach (docs/12-ai-integration.md §4.3): after the Judge, a rewrite of the answer that keeps the candidate's own
material and fixes what was missing, streamed as it's written, and three specific tips."""

from collections.abc import AsyncIterator, Sequence
from typing import Any

from pydantic import BaseModel, Field

from app.ai import ChatModel, ChatRequest, Message, PromptRegistry, Tier, structured_call
from app.catalog.questions import GradingSpec
from app.feedback.judge import GradedItem

REWRITE = "feedback/coach-rewrite"
TIPS = "feedback/coach-tips"


class Tip(BaseModel):
    rubric_id: str | None = Field(alias="rubricId")
    title: str = Field(min_length=1, max_length=80)
    detail: str = Field(min_length=1, max_length=400)

    def to_json(self) -> dict[str, Any]:
        return {"rubricId": self.rubric_id, "title": self.title, "detail": self.detail}


class Tips(BaseModel):
    tips: list[Tip]


def grade_lines(items: Sequence[GradedItem]) -> str:
    return "\n".join(f"- {i.id} ({i.score}/2): {i.text}" + (f" — {i.reason}" if i.reason else "") for i in items)


def tips_problems(tips: Tips, ids: Sequence[str]) -> list[str]:
    problems = [] if len(tips.tips) == 3 else [f"give exactly 3 tips, not {len(tips.tips)}"]
    known = set(ids)
    problems += [
        f'"{t.rubric_id}" is not one of the rubric ids {list(ids)}'
        for t in tips.tips
        if t.rubric_id is not None and t.rubric_id not in known
    ]
    return problems


def tips_schema(spec: GradingSpec) -> dict[str, Any]:
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["tips"],
        "properties": {
            "tips": {
                "type": "array",
                "items": {
                    "type": "object",
                    "additionalProperties": False,
                    "required": ["rubricId", "title", "detail"],
                    "properties": {
                        "rubricId": {"type": ["string", "null"], "enum": [*(r.id for r in spec.rubric), None]},
                        "title": {"type": "string"},
                        "detail": {"type": "string"},
                    },
                },
            },
        },
    }


class Coach:
    def __init__(self, chat: ChatModel, prompts: PromptRegistry | None = None) -> None:
        self._chat = chat
        self._prompts = prompts or PromptRegistry()

    def rewrite(self, spec: GradingSpec, answer: str, items: Sequence[GradedItem]) -> AsyncIterator[str]:
        prompt = self._prompts.get(REWRITE)
        text = prompt.render(
            question=spec.prompt, reference=spec.reference_answer, grades=grade_lines(items), answer=answer
        )
        return self._chat.stream(ChatRequest(Tier.STRONG, REWRITE, prompt.version, (Message.user(text),), 0.4, 500))

    async def tips(self, spec: GradingSpec, answer: str, items: Sequence[GradedItem]) -> list[Tip]:
        prompt = self._prompts.get(TIPS)
        text = prompt.render(question=spec.prompt, grades=grade_lines(items), answer=answer)
        request = ChatRequest(Tier.FAST, TIPS, prompt.version, (Message.user(text),), 0.3, 500, tips_schema(spec))
        ids = [r.id for r in spec.rubric]
        result = await structured_call(self._chat, request, Tips, lambda t: tips_problems(t, ids))
        return result.tips
