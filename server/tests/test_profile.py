import json

import pytest

from app.main import create_app
from app.profile.extract import Profile, document_block, extract
from app.profile.questions import write_questions
from app.settings import Settings
from tests.conftest import client_for
from tests.fakes import ScriptedModel

PROFILE = {
    "headline": "Backend engineer, 4 years, payments",
    "targetRole": "Senior backend engineer",
    "seniority": "mid",
    "skills": ["Go", "Postgres", "Kafka"],
    "projects": [
        {
            "name": "Ledger rewrite",
            "summary": "Moved the ledger to event sourcing.",
            "role": "Lead",
            "tech": ["Go", "Kafka"],
            "outcomes": ["cut reconciliation time 80%"],
        }
    ],
    "experiences": [{"company": "PayCo", "title": "Engineer", "period": "2021-now", "highlights": ["Ledger"]}],
    "requirements": [],
}
RESUME = "Engineer at PayCo since 2021. Led the ledger rewrite to event sourcing with Go and Kafka."


async def test_extract_sends_tagged_documents_on_the_strong_tier():
    model = ScriptedModel(by_prompt={"profile/extract": [json.dumps(PROFILE)]})
    profile = await extract(model, [("resume", 'My "CV"', RESUME)])
    assert profile.projects[0].outcomes == ["cut reconciliation time 80%"]
    request = model.requests[0]
    assert request.tier == "strong" and request.temperature == 0.0
    assert '<document kind="resume" title="My \'CV\'">' in request.messages[0].content


def test_profile_round_trips_with_camel_case():
    assert Profile.model_validate(PROFILE).to_json()["targetRole"] == "Senior backend engineer"
    assert document_block([]) == ""


@pytest.mark.integration
async def test_documents_build_and_forget_the_profile(config: Settings):
    model = ScriptedModel()
    async for client in client_for(create_app(config, model)):
        assert (await client.get("/api/v1/profile")).json() == {"documents": [], "profile": None, "questions": []}

        model.by_prompt["profile/extract"] = [json.dumps(PROFILE)]
        added = await client.post(
            "/api/v1/profile/documents", json={"kind": "resume", "title": "Resume", "text": RESUME}
        )
        assert added.status_code == 201, added.text
        state = added.json()
        assert state["profile"]["headline"] == PROFILE["headline"]
        assert state["documents"][0]["kind"] == "resume" and state["documents"][0]["characters"] == len(RESUME)

        too_short = await client.post("/api/v1/profile/documents", json={"kind": "job", "title": "JD", "text": "x"})
        assert too_short.status_code == 422

        document_id = state["documents"][0]["id"]
        emptied = await client.delete(f"/api/v1/profile/documents/{document_id}")
        assert emptied.json() == {"documents": [], "profile": None, "questions": []}
        assert (await client.delete(f"/api/v1/profile/documents/{document_id}")).status_code == 404

        model.by_prompt["profile/extract"] = [json.dumps(PROFILE)]
        await client.post("/api/v1/profile/documents", json={"kind": "notes", "title": "Notes", "text": RESUME})
        assert (await client.delete("/api/v1/profile")).status_code == 204
        assert (await client.get("/api/v1/profile")).json() == {"documents": [], "profile": None, "questions": []}


QUESTIONS = {
    "questions": [
        {
            "kind": "deep_dive",
            "project": "Ledger rewrite",
            "prompt": "Why event sourcing for the ledger rather than a classic double-entry table?",
            "referenceAnswer": "A strong answer names the audit and replay needs, and the cost it accepted.",
            "rubric": [
                {
                    "text": "Names the problem the old design had",
                    "weight": 2,
                    "core": False,
                    "keywords": ["audit", " "],
                },
                {"text": "Weighs an alternative", "weight": 1, "core": False},
            ],
        },
        {
            "kind": "behavioral",
            "project": "  ",
            "prompt": "Tell me about a call you got wrong.",
            "referenceAnswer": "A strong answer owns the mistake and says what changed after.",
            "rubric": [
                {"text": "Owns the mistake", "weight": 3, "core": True},
                {"text": "Says what changed", "weight": 2, "core": False},
            ],
        },
        {
            "kind": "deep_dive",
            "project": "Ledger rewrite",
            "prompt": "How did you measure the 80% cut in reconciliation time?",
            "referenceAnswer": "A strong answer gives the baseline, the method and the caveats.",
            "rubric": [
                {"text": "Gives a baseline", "weight": 2, "core": True},
                {"text": "Explains the method", "weight": 2, "core": False},
            ],
        },
    ]
}


async def test_written_questions_get_ids_and_a_core_item():
    model = ScriptedModel(by_prompt={"profile/questions": [json.dumps(QUESTIONS)]})
    written = await write_questions(model, PROFILE)
    assert len(written) == 3 and all(q.id.startswith("pq-") for q in written)
    first = written[0]
    assert [r.id for r in first.rubric] == [f"{first.id}.r1", f"{first.id}.r2"] and first.rubric[0].core
    assert written[1].project is None and written[1].spec().behavioral
    assert first.spec().point_id == "personal"
    request = model.requests[0]
    assert request.tier == "strong" and "Senior backend engineer" in request.messages[0].content


@pytest.mark.integration
async def test_personal_questions_are_graded_for_their_device_only(config: Settings):
    model = ScriptedModel()
    app = create_app(config, model)
    async for client in client_for(app):
        assert (await client.post("/api/v1/profile/questions")).json() == {"code": "no_profile"}
        model.by_prompt["profile/extract"] = [json.dumps(PROFILE)]
        await client.post("/api/v1/profile/documents", json={"kind": "resume", "title": "Resume", "text": RESUME})

        model.by_prompt["profile/questions"] = [json.dumps(QUESTIONS)]
        state = (await client.post("/api/v1/profile/questions")).json()
        assert [q["kind"] for q in state["questions"]] == ["deep_dive", "behavioral", "deep_dive"]
        question = state["questions"][0]
        assert question["rubric"][0] == {
            "id": f"{question['id']}.r1",
            "text": "Names the problem the old design had",
            "weight": 2,
            "core": True,
            "keywords": ["audit"],
        }
        assert (await client.get("/api/v1/profile")).json()["questions"] == state["questions"]

        model.by_prompt["mock/follow-up"] = [
            json.dumps(
                {"reaction": "Dual writes, okay.", "followUp": "Why not CDC?", "targets": f"{question['id']}.r2"}
            )
        ]
        turn = await client.post(
            "/api/v1/mock/follow-up", json={"pointId": "personal", "questionId": question["id"], "answer": "Audit."}
        )
        assert turn.json() == {
            "reaction": "Dual writes, okay.",
            "followUp": "Why not CDC?",
            "targets": f"{question['id']}.r2",
        }

    async for other in client_for(app):
        missing = await other.post(
            "/api/v1/mock/follow-up", json={"pointId": "personal", "questionId": question["id"], "answer": "Audit."}
        )
        assert missing.status_code == 404


async def test_focus_matches_the_job_against_the_bank():
    from app.catalog.questions import PointTitle
    from app.profile.focus import focus_points

    points = [PointTitle("db-mvcc", "Backend", "MVCC"), PointTitle("kafka-order", "Backend", "Kafka ordering")]
    job = {**PROFILE, "requirements": ["Kafka at scale", "Postgres internals"]}
    model = ScriptedModel(
        by_prompt={
            "profile/focus": [
                json.dumps({"points": ["nope"]}),
                json.dumps({"points": ["kafka-order", "kafka-order", "db-mvcc"]}),
            ]
        }
    )
    assert await focus_points(model, job, points) == ["kafka-order", "db-mvcc"]
    assert len(model.requests) == 2 and model.requests[0].tier == "fast"
    assert "kafka-order | Backend | Kafka ordering" in model.requests[0].messages[0].content
    assert await focus_points(model, PROFILE, points) == []
