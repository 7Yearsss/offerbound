"""The bounds on one question when the model runs it (the "task" interview mode). The model decides when a question
is done; these make sure it is, whatever the model or the candidate does. No LiveKit here."""

import re
from dataclasses import dataclass, field
from enum import StrEnum

from app.ai import PromptRegistry
from app.catalog.questions import GradingSpec
from app.mock.interviewer import PRAISE, rubric_lines

PROMPT = "mock/question-task"
MAX_FOLLOW_UPS = 2
# Candidate turns on one question: the answer, the follow-ups, and room for a question back or a repeat.
WRAP_AFTER_TURNS = 4
STOP_AFTER_TURNS = 6
WRAP_AFTER_SECONDS = 240.0
STOP_AFTER_SECONDS = 360.0
WRAP_UP = (
    "Time is up for this question. Don't ask anything more: say one short neutral sentence about their last answer "
    'and call finish_question with "answered".'
)


class Pace(StrEnum):
    GO = "go"
    # Tell the model to finish the question this turn.
    WRAP = "wrap"
    # The model had its chance: the question ends without it.
    STOP = "stop"


@dataclass
class Budget:
    started: float
    turns: list[str] = field(default_factory=list)

    def heard(self, text: str, now: float) -> Pace:
        """The candidate finished a turn; what the question should do."""
        if text.strip():
            self.turns.append(text.strip())
        elapsed = now - self.started
        if len(self.turns) >= STOP_AFTER_TURNS or elapsed >= STOP_AFTER_SECONDS:
            return Pace.STOP
        if len(self.turns) >= WRAP_AFTER_TURNS or elapsed >= WRAP_AFTER_SECONDS:
            return Pace.WRAP
        return Pace.GO

    @property
    def answer(self) -> str:
        return " ".join(self.turns)


def instructions(spec: GradingSpec, prompts: PromptRegistry | None = None) -> str:
    return (
        (prompts or PromptRegistry())
        .get(PROMPT)
        .render(
            question=spec.prompt,
            rubric=rubric_lines(spec),
            suggestions="\n".join(f"- {f}" for f in spec.follow_ups) or "(none)",
            max_follow_ups=str(MAX_FOLLOW_UPS),
        )
    )


# A stage direction the model writes for itself ("(waits for the candidate)"), not words to say.
_ASIDE = re.compile(r"\s*[(\[][^)\]]*[)\]]")
_SENTENCE = re.compile(r"(.+?[.!?])(\s+|$)", re.S)


@dataclass
class SpeechGuard:
    """Checks what the model says on a question before it is spoken, a sentence at a time. A sentence that praises
    or grades is dropped. A question at the end of a turn is held until the turn is over: if the model also ended
    the question in that turn, the candidate would be left with a question nobody waits for, so it is dropped."""

    buffer: str = ""
    held: list[str] = field(default_factory=list)

    def feed(self, text: str) -> list[str]:
        self.buffer += text
        ready: list[str] = []
        while (match := _SENTENCE.match(self.buffer)) and match.group(2):
            self.buffer = self.buffer[match.end() :]
            ready += self._sentence(match.group(1).strip())
        return ready

    def end(self, finishing: bool) -> list[str]:
        ready = self._sentence(self.buffer.strip()) if self.buffer.strip() else []
        ready += [] if finishing else self.held
        self.buffer, self.held = "", []
        return ready

    def _sentence(self, sentence: str) -> list[str]:
        sentence = _ASIDE.sub("", sentence).strip()
        if not sentence or PRAISE.search(sentence):
            return []
        if sentence.endswith("?"):
            self.held.append(sentence)
            return []
        ready, self.held = [*self.held, sentence], []
        return ready
