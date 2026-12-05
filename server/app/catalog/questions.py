"""The catalog's published API for other packages: what a question is graded on.
Features take the rubric from here, never from the client."""

import json
import uuid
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


async def grading_spec(point_id: str, question_id: str, device_id: uuid.UUID | None = None) -> GradingSpec | None:
    """A catalog question, or one written for `device_id` when `point_id` is `PERSONAL_POINT`."""
    if point_id == PERSONAL_POINT:
        return await _personal_spec(device_id, question_id) if device_id else None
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


# Questions written for one candidate (docs/13-personalization.md, P2). They're graded like catalog questions, under
# this point id, and only for the device they were written for.
PERSONAL_POINT = "personal"


@dataclass(frozen=True, slots=True)
class PersonalQuestion:
    id: str
    kind: str
    project: str | None
    prompt: str
    reference_answer: str
    rubric: tuple[RubricItem, ...]

    def to_json(self) -> dict[str, object]:
        return {
            "id": self.id,
            "kind": self.kind,
            "project": self.project,
            "prompt": self.prompt,
            "referenceAnswer": self.reference_answer,
            "rubric": [
                {"id": r.id, "text": r.text, "weight": r.weight, "core": r.core, "keywords": list(r.keywords)}
                for r in self.rubric
            ],
        }

    def spec(self) -> GradingSpec:
        return GradingSpec(
            point_id=PERSONAL_POINT,
            point_title=self.project or "Your experience",
            question_id=self.id,
            prompt=self.prompt,
            reference_answer=self.reference_answer,
            behavioral=self.kind == "behavioral",
            rubric=self.rubric,
        )


def _personal(row) -> PersonalQuestion:
    rubric = tuple(
        RubricItem(
            id=str(i["id"]),
            text=str(i["text"]),
            weight=int(i.get("weight", 1)),
            core=bool(i.get("core")),
            keywords=tuple(str(k) for k in i.get("keywords", [])),
        )
        for i in _json(row.rubric)
    )
    return PersonalQuestion(row.id, row.kind, row.project, row.prompt, row.reference_answer, rubric)


async def personal_questions(device_id: uuid.UUID) -> list[PersonalQuestion]:
    async with db.connect() as conn:
        rows = (
            await conn.execute(
                text("""
            select id, kind, project, prompt, reference_answer, rubric from personal_question
            where device_id = :d order by position"""),
                {"d": device_id},
            )
        ).all()
    return [_personal(r) for r in rows]


async def replace_personal_questions(device_id: uuid.UUID, items: list[PersonalQuestion]) -> None:
    async with db.transaction() as conn:
        await conn.execute(text("delete from personal_question where device_id = :d"), {"d": device_id})
        if items:
            await conn.execute(
                text("""
                insert into personal_question (device_id, id, position, kind, project, prompt, reference_answer, rubric)
                values (:d, :id, :position, :kind, :project, :prompt, :reference, cast(:rubric as jsonb))"""),
                [
                    {
                        "d": device_id,
                        "id": q.id,
                        "position": n,
                        "kind": q.kind,
                        "project": q.project,
                        "prompt": q.prompt,
                        "reference": q.reference_answer,
                        "rubric": json.dumps(q.to_json()["rubric"], ensure_ascii=False),
                    }
                    for n, q in enumerate(items)
                ],
            )


async def _personal_spec(device_id: uuid.UUID, question_id: str) -> GradingSpec | None:
    async with db.connect() as conn:
        row = (
            await conn.execute(
                text("""
            select id, kind, project, prompt, reference_answer, rubric from personal_question
            where device_id = :d and id = :id"""),
                {"d": device_id, "id": question_id},
            )
        ).first()
    return _personal(row).spec() if row else None


@dataclass(frozen=True, slots=True)
class PointTitle:
    id: str
    track: str
    title: str


async def available_points() -> list[PointTitle]:
    """Every point a candidate can practise, for matching a job description against the bank."""
    async with db.connect() as conn:
        rows = (
            await conn.execute(
                text("""
            select p.id, t.title as track, p.title from knowledge_point p join track t on t.id = p.track_id
            where p.available order by t.position, p.position""")
            )
        ).all()
    return [PointTitle(r.id, r.track, r.title) for r in rows]
