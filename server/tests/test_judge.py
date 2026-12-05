import json

from app.catalog.questions import GradingSpec, RubricItem, spec_from
from app.feedback.judge import Judge, Output, combine, coverage_problems, rubric_lines
from tests.fakes import ScriptedModel

ANSWER = "Read committed sees only committed rows, and MVCC keeps readers from blocking writers in Postgres."

SPEC = GradingSpec(
    point_id="db-isolation",
    point_title="Isolation",
    question_id="q1",
    prompt="Explain isolation levels.",
    reference_answer="...",
    behavioral=False,
    rubric=(RubricItem("r1", "Names read committed", 3, True), RubricItem("r2", "Mentions MVCC", 1, False)),
)


def output(*grades: tuple[str, int, str | None]) -> str:
    return json.dumps({"items": [{"id": i, "reason": "ok", "evidence": e, "score": s} for i, s, e in grades]})


async def test_one_confident_sample_is_enough():
    model = ScriptedModel(output(("r1", 2, "Read committed sees only committed rows"), ("r2", 2, "MVCC keeps readers")))
    verdict = await Judge(model).grade(SPEC, ANSWER)
    assert [i.score for i in verdict.items] == [2, 2]
    assert verdict.overall == 5.0 and verdict.samples == 1
    assert model.requests[0].temperature == 0.0
    assert "- r1 (core, weight 3): Names read committed" in model.requests[0].messages[0].content


async def test_a_core_item_on_the_fence_is_sampled_again_and_takes_the_median():
    model = ScriptedModel(
        output(("r1", 1, "Read committed"), ("r2", 0, None)),
        output(("r1", 2, "Read committed sees only committed rows"), ("r2", 0, None)),
        output(("r1", 2, "committed rows"), ("r2", 0, None)),
    )
    verdict = await Judge(model).grade(SPEC, ANSWER)
    assert verdict.samples == 3
    assert [r.temperature for r in model.requests] == [0.0, 0.4, 0.4]
    assert verdict.items[0].score == 2
    assert verdict.overall == 3.8  # 3*2 / (3*2 + 1*2) * 5 = 3.75 -> rounds half up


async def test_a_score_without_a_real_quote_drops_to_zero():
    model = ScriptedModel(output(("r1", 2, "serializable snapshot"), ("r2", 2, "MVCC keeps readers")))
    verdict = await Judge(model).grade(SPEC, ANSWER)
    assert verdict.items[0].score == 0 and verdict.items[0].evidence_rejected
    assert verdict.items[0].evidence is None


async def test_too_short_answers_skip_the_model():
    model = ScriptedModel()
    verdict = await Judge(model).grade(SPEC, "MVCC, I think.")
    assert verdict.overall == 0 and not model.requests
    assert verdict.items[0].reason == "The answer is too short to cover this."


def test_coverage_needs_every_item_exactly_once():
    out = Output.model_validate_json(output(("r1", 1, "x"), ("r1", 1, "x"), ("r9", 0, None)))
    assert coverage_problems(out, ["r1", "r2"]) == [
        '"r1" is graded more than once',
        "\"r9\" is not one of the rubric ids ['r1', 'r2']",
        'rubric item "r2" is missing',
    ]


def test_combine_with_an_empty_rubric_scores_zero():
    empty = GradingSpec("p", "P", "q", "?", "", False, ())
    assert combine(empty, ANSWER, [Output(items=[])]).overall == 0.0
    assert rubric_lines(SPEC).splitlines()[1] == "- r2 (weight 1): Mentions MVCC"


def test_spec_takes_the_rubric_in_the_question_order():
    rubric = [{"id": "r1", "text": "a", "weight": 2, "core": True}, {"id": "r2", "text": "b"}]
    questions = [{"id": "q1", "prompt": "P", "referenceAnswer": "R", "rubric": ["r2", "r1", "rX"]}]
    spec = spec_from("p", "T", "behavioral", rubric, questions, "q1")
    assert spec is not None and spec.behavioral
    assert [r.id for r in spec.rubric] == ["r2", "r1"]
    assert spec.rubric[1].weight == 2 and spec.rubric[0].weight == 1
    assert spec_from("p", "T", "technical", rubric, questions, "q9") is None
