import json

import pytest

from app.main import create_app
from app.profile.extract import Profile, document_block, extract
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
        assert (await client.get("/api/v1/profile")).json() == {"documents": [], "profile": None}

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
        assert emptied.json() == {"documents": [], "profile": None}
        assert (await client.delete(f"/api/v1/profile/documents/{document_id}")).status_code == 404

        model.by_prompt["profile/extract"] = [json.dumps(PROFILE)]
        await client.post("/api/v1/profile/documents", json={"kind": "notes", "title": "Notes", "text": RESUME})
        assert (await client.delete("/api/v1/profile")).status_code == 204
        assert (await client.get("/api/v1/profile")).json() == {"documents": [], "profile": None}
