"""The interview, turn by turn: what the interviewer says and what the app is told. No LiveKit and no model calls
here: the worker gets the follow-up decision (and speaks its reaction) before handing the turn to `answered`."""

from dataclasses import dataclass
from typing import Any

from app.catalog.questions import GradingSpec
from app.mock.lines import FALLBACK, Lines


@dataclass(frozen=True, slots=True)
class Say:
    text: str


@dataclass(frozen=True, slots=True)
class Tell:
    """An event for the app, sent on the `offerbound.mock` text topic."""

    data: dict[str, Any]


Step = Say | Tell


@dataclass(frozen=True, slots=True)
class Decision:
    """The model's call on the last answer. The reaction has already been spoken by the time the script sees it."""

    reaction: str | None
    follow_up: str | None


@dataclass
class InterviewScript:
    specs: list[GradingSpec]
    lines: Lines = FALLBACK
    index: int = 0
    asked_follow_up: bool = False
    finished: bool = False

    @property
    def spec(self) -> GradingSpec:
        return self.specs[self.index]

    def opening(self) -> list[Step]:
        if not self.specs:
            self.finished = True
            return [Say(self.lines.closing), Tell({"type": "done", "text": self.lines.closing})]
        return [Say(self.lines.opening), *self._ask(0)]

    def needs_decision(self, text: str) -> bool:
        """Whether this answer goes to the model: the first answer to each question, when there is one."""
        return not self.finished and not self.asked_follow_up and bool(text.strip())

    def answered(self, text: str, decision: Decision | None) -> list[Step]:
        """The candidate finished a turn. Returns what happens next."""
        if self.finished:
            return []
        text = text.strip()
        steps: list[Step] = [
            Tell({"type": "answer", "index": self.index, "text": text, "followUp": self.asked_follow_up})
        ]
        if decision is not None and decision.follow_up and not self.asked_follow_up:
            self.asked_follow_up = True
            follow_up = decision.follow_up
            return [*steps, Tell({"type": "followUp", "index": self.index, "text": follow_up}), Say(follow_up)]
        if self.index + 1 >= len(self.specs):
            self.finished = True
            return [*steps, Say(self.lines.closing), Tell({"type": "done", "text": self.lines.closing})]
        return [*steps, Say(self.lines.transition(self.index + 1)), *self._ask(self.index + 1)]

    def _ask(self, index: int) -> list[Step]:
        self.index = index
        self.asked_follow_up = False
        spec = self.specs[index]
        event = {"type": "question", "index": index, "pointId": spec.point_id, "questionId": spec.question_id}
        return [Tell(event), Say(spec.prompt)]
