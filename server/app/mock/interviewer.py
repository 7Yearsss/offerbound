"""Decides the follow-up after an answer in a mock interview: probe a missing or vague core point, or a claim worth a
"why", or move on. Fast tier: the candidate is waiting in a live call."""

from collections.abc import Sequence

from pydantic import BaseModel, Field

from app.ai import ChatModel, ChatRequest, Message, PromptRegistry, Tier, structured_call
from app.catalog.questions import GradingSpec

PROMPT = "mock/follow-up"
MAX_WORDS = 40


class FollowUp(BaseModel):
    follow_up: str | None = Field(alias="followUp")
    targets: str | None = None


def schema(spec: GradingSpec) -> dict:
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["followUp", "targets"],
        "properties": {
            "followUp": {"type": ["string", "null"]},
            "targets": {"type": ["string", "null"], "enum": [*(r.id for r in spec.rubric), None]},
        },
    }


def problems(result: FollowUp, ids: Sequence[str]) -> list[str]:
    found = []
    if result.follow_up is not None:
        if not result.follow_up.strip():
            found.append("followUp is empty; use null to move on")
        elif len(result.follow_up.split()) > MAX_WORDS:
            found.append(f"followUp has more than {MAX_WORDS} words")
    if result.targets is not None and result.targets not in ids:
        found.append(f'"{result.targets}" is not one of the rubric ids {list(ids)}')
    return found


def rubric_lines(spec: GradingSpec) -> str:
    return "\n".join(f"- {r.id}{' (core)' if r.core else ''}: {r.text}" for r in spec.rubric)


class Interviewer:
    def __init__(self, chat: ChatModel, prompts: PromptRegistry | None = None) -> None:
        self._chat = chat
        self._prompts = prompts or PromptRegistry()

    async def follow_up(self, spec: GradingSpec, answer: str) -> FollowUp:
        prompt = self._prompts.get(PROMPT)
        text = prompt.render(
            question=spec.prompt,
            rubric=rubric_lines(spec),
            suggestions="\n".join(f"- {f}" for f in spec.follow_ups) or "(none)",
            answer=answer.strip() or "(silence)",
        )
        request = ChatRequest(Tier.FAST, PROMPT, prompt.version, (Message.user(text),), 0.3, 200, schema(spec))
        ids = [r.id for r in spec.rubric]
        result = await structured_call(self._chat, request, FollowUp, lambda r: problems(r, ids))
        if result.follow_up is not None:
            result.follow_up = result.follow_up.strip()
        return result
