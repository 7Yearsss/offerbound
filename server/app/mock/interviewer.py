"""The interviewer's turn after the candidate speaks in a mock interview. First what they were doing: answering,
asking about the question, asking to hear it again, or passing. Then what to say back (a short reaction to an
answer, a reply to a question) and, for an answer, a follow-up that probes a missing or vague core point or a claim
worth a "why", or none to move on. Fast tier: the candidate is waiting in a live call. In voice the reaction is
spoken as soon as the model has written it."""

import json
import re
from collections.abc import Callable, Sequence
from typing import Literal

from pydantic import BaseModel, Field, ValidationError

from app.ai import AiError, AiErrorKind, ChatModel, ChatRequest, Message, PromptRegistry, Tier, structured_call
from app.ai.structured import strip_fences
from app.catalog.questions import GradingSpec

PROMPT = "mock/follow-up"
MAX_WORDS = 40
MAX_REACTION_WORDS = 20
MAX_REPLY_WORDS = 50
Intent = Literal["answer", "clarify", "repeat", "pass"]
# The reaction shows it heard the answer; it never judges it. Checked in code because models slip.
_PRAISE = re.compile(
    r"\b(great|good|nice|impressive|excellent|solid|awesome|perfect|well done|love|smart|clever|strong)\b", re.I
)
# Intent and reaction come first in the schema, so a stream can hand the reaction over before the rest is written.
_REACTION = re.compile(r'"reaction"\s*:\s*"((?:[^"\\]|\\.)*)"')
_INTENT = re.compile(r'"intent"\s*:\s*"(\w+)"')


class FollowUp(BaseModel):
    intent: Intent = "answer"
    reaction: str = ""
    follow_up: str | None = Field(alias="followUp")
    targets: str | None = None


def schema(spec: GradingSpec) -> dict:
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["intent", "reaction", "followUp", "targets"],
        "properties": {
            "intent": {"type": "string", "enum": ["answer", "clarify", "repeat", "pass"]},
            "reaction": {"type": "string"},
            "followUp": {"type": ["string", "null"]},
            "targets": {"type": ["string", "null"], "enum": [*(r.id for r in spec.rubric), None]},
        },
    }


def reaction_problem(intent: str, reaction: str) -> str | None:
    if not reaction.strip():
        return "reaction is empty"
    if intent == "clarify":
        return f"reaction has more than {MAX_REPLY_WORDS} words" if len(reaction.split()) > MAX_REPLY_WORDS else None
    if _PRAISE.search(reaction):
        return "reaction judges the answer; only show you heard it, without praise"
    if len(reaction.split()) > MAX_REACTION_WORDS:
        return f"reaction has more than {MAX_REACTION_WORDS} words"
    return None


def problems(result: FollowUp, ids: Sequence[str]) -> list[str]:
    found = []
    if problem := reaction_problem(result.intent, result.reaction):
        found.append(problem)
    if result.follow_up is not None and result.intent != "answer":
        found.append(f'followUp must be null when intent is "{result.intent}"')
    elif result.follow_up is not None:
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

    def _request(self, spec: GradingSpec, answer: str, asked: str | None, tier: Tier = Tier.FAST) -> ChatRequest:
        prompt = self._prompts.get(PROMPT)
        text = prompt.render(
            question=spec.prompt,
            asked=(
                f"You already asked your one follow-up, and they're answering it:\n{asked}\nfollowUp must be null."
                if asked
                else "You haven't asked a follow-up on this question yet."
            ),
            rubric=rubric_lines(spec),
            suggestions="\n".join(f"- {f}" for f in spec.follow_ups) or "(none)",
            answer=answer.strip() or "(silence)",
        )
        # Reasoning models spend tokens thinking before the JSON: leave room for both.
        return ChatRequest(tier, PROMPT, prompt.version, (Message.user(text),), 0.3, 800, schema(spec))

    async def follow_up(self, spec: GradingSpec, answer: str, asked: str | None = None) -> FollowUp:
        ids = [r.id for r in spec.rubric]
        request = self._request(spec, answer, asked)
        result = await structured_call(self._chat, request, FollowUp, lambda r: problems(r, ids))
        return _tidy(result, asked)

    async def follow_up_streaming(
        self, spec: GradingSpec, answer: str, on_reaction: Callable[[str], None], asked: str | None = None
    ) -> FollowUp:
        """Like `follow_up`, but calls `on_reaction` the moment the reaction is written, and gets no second try:
        the reaction may already be on its way to the candidate."""
        text, sent = "", False
        async for chunk in self._chat.stream(self._request(spec, answer, asked, Tier.REALTIME)):
            text += chunk
            if not sent and (match := _REACTION.search(text)):
                sent = True
                intent = said.group(1) if (said := _INTENT.search(text)) else "answer"
                reaction = json.loads(f'"{match.group(1)}"').strip()
                if reaction_problem(intent, reaction) is None:
                    on_reaction(reaction)
        try:
            result = FollowUp.model_validate_json(strip_fences(text))
        except ValidationError as error:
            raise AiError(AiErrorKind.INVALID_OUTPUT, f"follow-up stream: {error.error_count()} problems") from error
        if result.intent == "answer" and _PRAISE.search(result.reaction):
            result.reaction = ""  # Not said; the follow-up still stands.
        elif found := problems(result, [r.id for r in spec.rubric]):
            raise AiError(AiErrorKind.INVALID_OUTPUT, "; ".join(found))
        return _tidy(result, asked)


def _tidy(result: FollowUp, asked: str | None) -> FollowUp:
    if asked or result.intent != "answer":
        result.follow_up = None  # One follow-up per question; a reply to a question is not one.
    result.reaction = result.reaction.strip()
    if result.follow_up is not None:
        result.follow_up = result.follow_up.strip()
    return result
