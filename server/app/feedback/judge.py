"""Grades one answer against its rubric (docs/12-ai-integration.md §4.2).

Fairness comes from what code enforces, not the prompt alone: every rubric item of the question is graded exactly
once; a score above 0 must quote the answer, or it's set to 0; and a grade that hinges on a judgment call (a core item
scored 1, or samples that disagree) is sampled again, taking each item's median, so one unlucky sample doesn't decide
it. The overall score is computed here from item scores and weights, never by the model.
"""

import math
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Any, Literal

from pydantic import BaseModel

from app.ai import ChatModel, ChatRequest, Message, PromptRegistry, Tier, structured_call
from app.catalog.questions import GradingSpec
from app.feedback.evidence import is_quote_of, normalize

PROMPT = "feedback/judge"
MAX_SAMPLES = 3
TOO_SHORT = "The answer is too short to cover this."


class Grade(BaseModel):
    id: str
    reason: str = ""
    evidence: str | None = None
    score: Literal[0, 1, 2]


class Output(BaseModel):
    items: list[Grade]


@dataclass(frozen=True, slots=True)
class GradedItem:
    id: str
    text: str
    weight: int
    core: bool
    score: int
    evidence: str | None
    reason: str
    evidence_rejected: bool

    def to_json(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "text": self.text,
            "weight": self.weight,
            "core": self.core,
            "score": self.score,
            "evidence": self.evidence,
            "reason": self.reason,
            "evidenceRejected": self.evidence_rejected,
        }


@dataclass(frozen=True, slots=True)
class Verdict:
    items: tuple[GradedItem, ...]
    overall: float  # 0–5, weighted by the rubric
    samples: int


class Judge:
    def __init__(self, chat: ChatModel, prompts: PromptRegistry | None = None) -> None:
        self._chat = chat
        self._prompts = prompts or PromptRegistry()

    async def grade(self, spec: GradingSpec, answer: str) -> Verdict:
        # A few words can't earn anything; no reason to pay a model to say so.
        if len(normalize(answer).split()) < 5:
            return combine(spec, answer, [_nothing(spec)])
        prompt = self._prompts.get(PROMPT)
        text = prompt.render(
            question=spec.prompt, reference=spec.reference_answer, rubric=rubric_lines(spec), answer=answer
        )
        ids = [r.id for r in spec.rubric]

        async def sample(temperature: float) -> Output:
            request = ChatRequest(
                Tier.STRONG, PROMPT, prompt.version, (Message.user(text),), temperature, 1200, schema(spec)
            )
            return await structured_call(self._chat, request, Output, lambda out: coverage_problems(out, ids))

        samples = [await sample(0.0)]
        while len(samples) < MAX_SAMPLES and needs_another_sample(spec, samples):
            samples.append(await sample(0.4))
        return combine(spec, answer, samples)


def coverage_problems(output: Output, ids: Sequence[str]) -> list[str]:
    """Every rubric item exactly once, nothing else."""
    problems: list[str] = []
    known = set(ids)
    seen: set[str] = set()
    for grade in output.items:
        if grade.id not in known:
            problems.append(f'"{grade.id}" is not one of the rubric ids {list(ids)}')
        elif grade.id in seen:
            problems.append(f'"{grade.id}" is graded more than once')
        else:
            seen.add(grade.id)
    problems += [f'rubric item "{i}" is missing' for i in ids if i not in seen]
    return problems


def needs_another_sample(spec: GradingSpec, samples: Sequence[Output]) -> bool:
    """Another sample when the samples disagree, or when a core item sits on the fence."""
    if len(samples) == 1:
        core = {r.id for r in spec.rubric if r.core}
        return any(g.id in core and g.score == 1 for g in samples[0].items)
    scores: dict[str, set[int]] = {}
    for s in samples:
        for g in s.items:
            scores.setdefault(g.id, set()).add(g.score)
    return any(len(v) > 1 for v in scores.values())


def combine(spec: GradingSpec, answer: str, samples: Sequence[Output]) -> Verdict:
    items: list[GradedItem] = []
    earned = possible = 0
    for rubric in spec.rubric:
        grades = sorted((next(g for g in s.items if g.id == rubric.id) for s in samples), key=lambda g: g.score)
        median = grades[(len(grades) - 1) // 2].score
        # Of the samples that agree with the median, prefer one whose quote checks out.
        chosen = min(
            (g for g in grades if g.score == median), key=lambda g: 0 if is_quote_of(g.evidence, answer) else 1
        )
        rejected = chosen.score > 0 and not is_quote_of(chosen.evidence, answer)
        score = 0 if rejected else chosen.score
        items.append(
            GradedItem(
                rubric.id,
                rubric.text,
                rubric.weight,
                rubric.core,
                score,
                chosen.evidence if score > 0 else None,
                chosen.reason,
                rejected,
            )
        )
        earned += rubric.weight * score
        possible += rubric.weight * 2
    overall = 0.0 if possible == 0 else math.floor(earned / possible * 50 + 0.5) / 10
    return Verdict(tuple(items), overall, len(samples))


def _nothing(spec: GradingSpec) -> Output:
    return Output(items=[Grade(id=r.id, reason=TOO_SHORT, evidence=None, score=0) for r in spec.rubric])


def rubric_lines(spec: GradingSpec) -> str:
    return "\n".join(f"- {r.id} ({'core, ' if r.core else ''}weight {r.weight}): {r.text}" for r in spec.rubric)


def schema(spec: GradingSpec) -> dict[str, Any]:
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["items"],
        "properties": {
            "items": {
                "type": "array",
                "items": {
                    "type": "object",
                    "additionalProperties": False,
                    "required": ["id", "reason", "evidence", "score"],
                    "properties": {
                        "id": {"type": "string", "enum": [r.id for r in spec.rubric]},
                        "reason": {"type": "string"},
                        "evidence": {"type": ["string", "null"]},
                        "score": {"type": "integer", "enum": [0, 1, 2]},
                    },
                },
            },
        },
    }
