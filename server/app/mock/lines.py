"""The interviewer's own lines for one interview, written for its questions before the call starts: the opening, a
transition before each later question, and the closing. Fixed lines are only the fallback when the model fails."""

from collections.abc import Sequence
from dataclasses import dataclass

from pydantic import BaseModel

from app.ai import ChatModel, ChatRequest, Message, PromptRegistry, Tier, structured_call
from app.catalog.questions import GradingSpec

PROMPT = "mock/lines"

FALLBACK_OPENING = "Hi, thanks for making the time. Let's get started."
FALLBACK_TRANSITIONS = ("Okay. Next one.", "Let's move on.", "Here's the next question.", "Alright.")
FALLBACK_CLOSING = "That's everything I wanted to ask. Thanks, your report is ready."


@dataclass(frozen=True, slots=True)
class Lines:
    opening: str
    transitions: tuple[str, ...]
    closing: str
    generated: bool = True

    def transition(self, index: int) -> str:
        """The line before question `index` (1-based among the later questions: index 1 is the second question)."""
        if 0 < index <= len(self.transitions):
            return self.transitions[index - 1]
        return FALLBACK_TRANSITIONS[index % len(FALLBACK_TRANSITIONS)]


FALLBACK = Lines(FALLBACK_OPENING, (), FALLBACK_CLOSING, generated=False)


class _Lines(BaseModel):
    opening: str
    transitions: list[str]
    closing: str


def schema(count: int) -> dict:
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["opening", "transitions", "closing"],
        "properties": {
            "opening": {"type": "string"},
            "transitions": {"type": "array", "items": {"type": "string"}, "minItems": count, "maxItems": count},
            "closing": {"type": "string"},
        },
    }


def problems(lines: _Lines, count: int) -> list[str]:
    found = []
    if len(lines.transitions) != count:
        found.append(f"transitions must have exactly {count} lines")
    for name, text, limit in [("opening", lines.opening, 35), ("closing", lines.closing, 30)]:
        if not text.strip():
            found.append(f"{name} is empty")
        elif len(text.split()) > limit:
            found.append(f"{name} has more than {limit} words")
    for n, text in enumerate(lines.transitions, 1):
        if not text.strip() or len(text.split()) > 20:
            found.append(f"transition {n} must be one short sentence")
    return found


async def interview_lines(
    chat: ChatModel, specs: Sequence[GradingSpec], prompts: PromptRegistry | None = None
) -> Lines:
    count = max(len(specs) - 1, 0)
    prompt = (prompts or PromptRegistry()).get(PROMPT)
    questions = "\n".join(f"{n}. <question>{spec.prompt}</question>" for n, spec in enumerate(specs, 1))
    text = prompt.render(questions=questions, transitions=str(count))
    request = ChatRequest(Tier.FAST, PROMPT, prompt.version, (Message.user(text),), 0.7, 500, schema(count))
    result = await structured_call(chat, request, _Lines, lambda r: problems(r, count))
    return Lines(result.opening.strip(), tuple(t.strip() for t in result.transitions), result.closing.strip())
