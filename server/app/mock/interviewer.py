"""The interviewer's turn after an answer in a mock interview: a short reaction to what the candidate said, then a
follow-up that probes a missing or vague core point or a claim worth a "why", or none to move on. Fast tier: the
candidate is waiting in a live call. In voice the reaction is spoken as soon as the model has written it."""

import json
import re
from collections.abc import Callable, Sequence

from pydantic import BaseModel, Field, ValidationError

from app.ai import AiError, AiErrorKind, ChatModel, ChatRequest, Message, PromptRegistry, Tier, structured_call
from app.ai.structured import strip_fences
from app.catalog.questions import GradingSpec

PROMPT = "mock/follow-up"
MAX_WORDS = 40
MAX_REACTION_WORDS = 20
# The reaction shows it heard the answer; it never judges it. Checked in code because models slip.
_PRAISE = re.compile(
    r"\b(great|good|nice|impressive|excellent|solid|awesome|perfect|well done|love|smart|clever|strong)\b", re.I
)
# The reaction comes first in the schema, so a stream can hand it over before the rest is written.
_REACTION = re.compile(r'"reaction"\s*:\s*"((?:[^"\\]|\\.)*)"')


class FollowUp(BaseModel):
    reaction: str = ""
    follow_up: str | None = Field(alias="followUp")
    targets: str | None = None


def schema(spec: GradingSpec) -> dict:
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["reaction", "followUp", "targets"],
        "properties": {
            "reaction": {"type": "string"},
            "followUp": {"type": ["string", "null"]},
            "targets": {"type": ["string", "null"], "enum": [*(r.id for r in spec.rubric), None]},
        },
    }


def problems(result: FollowUp, ids: Sequence[str]) -> list[str]:
    found = []
    if not result.reaction.strip():
        found.append("reaction is empty")
    elif _PRAISE.search(result.reaction):
        found.append("reaction judges the answer; only show you heard it, without praise")
    elif len(result.reaction.split()) > MAX_REACTION_WORDS:
        found.append(f"reaction has more than {MAX_REACTION_WORDS} words")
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

    def _request(self, spec: GradingSpec, answer: str, tier: Tier = Tier.FAST) -> ChatRequest:
        prompt = self._prompts.get(PROMPT)
        text = prompt.render(
            question=spec.prompt,
            rubric=rubric_lines(spec),
            suggestions="\n".join(f"- {f}" for f in spec.follow_ups) or "(none)",
            answer=answer.strip() or "(silence)",
        )
        # Reasoning models spend tokens thinking before the JSON: leave room for both.
        return ChatRequest(tier, PROMPT, prompt.version, (Message.user(text),), 0.3, 800, schema(spec))

    async def follow_up(self, spec: GradingSpec, answer: str) -> FollowUp:
        ids = [r.id for r in spec.rubric]
        result = await structured_call(self._chat, self._request(spec, answer), FollowUp, lambda r: problems(r, ids))
        return _tidy(result)

    async def follow_up_streaming(self, spec: GradingSpec, answer: str, on_reaction: Callable[[str], None]) -> FollowUp:
        """Like `follow_up`, but calls `on_reaction` the moment the reaction is written, and gets no second try:
        the reaction may already be on its way to the candidate."""
        text, sent = "", False
        async for chunk in self._chat.stream(self._request(spec, answer, Tier.REALTIME)):
            text += chunk
            if not sent and (match := _REACTION.search(text)):
                sent = True
                reaction = json.loads(f'"{match.group(1)}"').strip()
                if reaction and len(reaction.split()) <= MAX_REACTION_WORDS and not _PRAISE.search(reaction):
                    on_reaction(reaction)
        try:
            result = FollowUp.model_validate_json(strip_fences(text))
        except ValidationError as error:
            raise AiError(AiErrorKind.INVALID_OUTPUT, f"follow-up stream: {error.error_count()} problems") from error
        if _PRAISE.search(result.reaction):
            result.reaction = ""  # Not said; the follow-up still stands.
        elif found := problems(result, [r.id for r in spec.rubric]):
            raise AiError(AiErrorKind.INVALID_OUTPUT, "; ".join(found))
        return _tidy(result)


def _tidy(result: FollowUp) -> FollowUp:
    result.reaction = result.reaction.strip()
    if result.follow_up is not None:
        result.follow_up = result.follow_up.strip()
    return result
