"""The catalog's published API for other packages: what a question is graded on.
Features take the rubric from here, never from the client."""

import json
from dataclasses import dataclass, field

from sqlalchemy import text

from app import db


@dataclass(frozen=True, slots=True)
class RubricItem:
    id: str
    text: str
    weight: int = 1
    core: bool = False
    keywords: tuple[str, ...] = field(default_factory=tuple)


@dataclass(frozen=True, slots=True)
class GradingSpec:
    point_id: str
    point_title: str
    question_id: str
    prompt: str
    reference_answer: str
    behavioral: bool
    rubric: tuple[RubricItem, ...]
    # Follow-ups the author wrote for the point, for the interviewer to draw on.
    follow_ups: tuple[str, ...] = ()


async def grading_spec(point_id: str, question_id: str) -> GradingSpec | None:
    async with db.connect() as conn:
        row = (
            (
                await conn.execute(
                    text("""
            select p.id, p.title, p.rubric, p.questions, p.follow_ups, t.kind
            from knowledge_point p join track t on t.id = p.track_id
            where p.id = :id and p.available"""),
                    {"id": point_id},
                )
            )
            .mappings()
            .first()
        )
    if row is None:
        return None
    follow_ups = [str(f) for f in _json(row["follow_ups"])]
    return spec_from(
        row["id"], row["title"], row["kind"], _json(row["rubric"]), _json(row["questions"]), question_id, follow_ups
    )


def _json(value: object) -> list:
    if value is None:
        return []
    return json.loads(value) if isinstance(value, str) else list(value)  # type: ignore[arg-type]


def spec_from(
    point_id: str,
    title: str,
    kind: str,
    rubric: list,
    questions: list,
    question_id: str,
    follow_ups: list[str] | None = None,
) -> GradingSpec | None:
    question = next((q for q in questions if q.get("id") == question_id), None)
    if question is None:
        return None
    items = {
        str(i.get("id")): RubricItem(
            id=str(i.get("id")),
            text=str(i.get("text", "")),
            weight=int(i.get("weight", 1)),
            core=bool(i.get("core", False)),
            keywords=tuple(str(k) for k in i.get("keywords", [])),
        )
        for i in rubric
    }
    # The question names the rubric items it's graded on, in the order the author meant them.
    used = tuple(items[r] for r in question.get("rubric", []) if r in items)
    return GradingSpec(
        point_id=point_id,
        point_title=title,
        question_id=question_id,
        prompt=str(question.get("prompt", "")),
        reference_answer=str(question.get("referenceAnswer", "")),
        behavioral=kind == "behavioral",
        rubric=used,
        follow_ups=tuple(follow_ups or ()),
    )
