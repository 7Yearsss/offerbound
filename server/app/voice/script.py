"""The interview, turn by turn: what the interviewer says and what the app is told. No LiveKit here."""

from collections.abc import Awaitable, Callable
from dataclasses import dataclass, field
from typing import Any

from app.catalog.questions import GradingSpec

# Asks the AI interviewer for a follow-up; None to move on (also on any failure).
FollowUp = Callable[[GradingSpec, str], Awaitable[str | None]]

OPENING = "Hi, thanks for making the time. Let's get started."
BRIDGES = ("Okay. Next one.", "Got it. Moving on.", "Thanks. Here's the next question.", "Alright.")
# Said the moment a turn ends while the model decides on a follow-up, so the candidate isn't left in silence.
ACKNOWLEDGEMENTS = ("Mm-hm, got it.", "Okay, thanks.", "Right, I see.", "Okay.")
CLOSING = "That's everything I wanted to ask. Thanks — your report is ready."


@dataclass(frozen=True, slots=True)
class Say:
    text: str


@dataclass(frozen=True, slots=True)
class Tell:
    """An event for the app, sent on the `offerbound.mock` text topic."""

    data: dict[str, Any]


Step = Say | Tell


@dataclass
class InterviewScript:
    specs: list[GradingSpec]
    follow_up: FollowUp
    index: int = 0
    asked_follow_up: bool = False
    finished: bool = False
    _answers: list[str] = field(default_factory=list)

    def opening(self) -> list[Step]:
        if not self.specs:
            self.finished = True
            return [Say(CLOSING), Tell({"type": "done"})]
        return [Say(OPENING), *self._ask(0)]

    def acknowledgement(self, text: str) -> str | None:
        """A short line to say at once when `answered` will wait on the model; None when it won't."""
        if self.finished or self.asked_follow_up or not text.strip():
            return None
        return ACKNOWLEDGEMENTS[self.index % len(ACKNOWLEDGEMENTS)]

    async def answered(self, text: str, acknowledged: bool = False) -> list[Step]:
        """The candidate finished a turn. Returns what happens next; after an acknowledgement, without a bridge."""
        if self.finished:
            return []
        text = text.strip()
        spec = self.specs[self.index]
        steps: list[Step] = [
            Tell({"type": "answer", "index": self.index, "text": text, "followUp": self.asked_follow_up})
        ]
        if not self.asked_follow_up and text:
            line = await self.follow_up(spec, text)
            if line:
                self.asked_follow_up = True
                return [*steps, Tell({"type": "followUp", "index": self.index, "text": line}), Say(line)]
        if self.index + 1 >= len(self.specs):
            self.finished = True
            return [*steps, Say(CLOSING), Tell({"type": "done"})]
        bridge = [] if acknowledged else [Say(BRIDGES[self.index % len(BRIDGES)])]
        return [*steps, *bridge, *self._ask(self.index + 1)]

    def _ask(self, index: int) -> list[Step]:
        self.index = index
        self.asked_follow_up = False
        spec = self.specs[index]
        event = {"type": "question", "index": index, "pointId": spec.point_id, "questionId": spec.question_id}
        return [Tell(event), Say(spec.prompt)]
