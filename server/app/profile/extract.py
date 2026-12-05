"""Builds the structured profile from the candidate's documents (strong tier: it's rare and has to be faithful)."""

from collections.abc import Sequence
from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field

from app.ai import ChatModel, ChatRequest, Message, PromptRegistry, Tier, structured_call

PROMPT = "profile/extract"


class _Model(BaseModel):
    model_config = ConfigDict(populate_by_name=True)


class Project(_Model):
    name: str
    summary: str = ""
    role: str = ""
    tech: list[str] = Field(default_factory=list)
    outcomes: list[str] = Field(default_factory=list)


class Experience(_Model):
    company: str
    title: str = ""
    period: str = ""
    highlights: list[str] = Field(default_factory=list)


class Profile(_Model):
    headline: str = ""
    target_role: str = Field(default="", alias="targetRole")
    seniority: Literal["junior", "mid", "senior"] | None = None
    skills: list[str] = Field(default_factory=list, max_length=20)
    projects: list[Project] = Field(default_factory=list, max_length=8)
    experiences: list[Experience] = Field(default_factory=list)
    requirements: list[str] = Field(default_factory=list, max_length=15)

    def to_json(self) -> dict[str, Any]:
        return self.model_dump(by_alias=True)


def _strings() -> dict[str, Any]:
    return {"type": "array", "items": {"type": "string"}}


def _object(properties: dict[str, Any]) -> dict[str, Any]:
    return {"type": "object", "additionalProperties": False, "required": list(properties), "properties": properties}


SCHEMA = _object(
    {
        "headline": {"type": "string"},
        "targetRole": {"type": "string"},
        "seniority": {"type": ["string", "null"], "enum": ["junior", "mid", "senior", None]},
        "skills": _strings(),
        "projects": {
            "type": "array",
            "items": _object(
                {
                    "name": {"type": "string"},
                    "summary": {"type": "string"},
                    "role": {"type": "string"},
                    "tech": _strings(),
                    "outcomes": _strings(),
                }
            ),
        },
        "experiences": {
            "type": "array",
            "items": _object(
                {
                    "company": {"type": "string"},
                    "title": {"type": "string"},
                    "period": {"type": "string"},
                    "highlights": _strings(),
                }
            ),
        },
        "requirements": _strings(),
    }
)


def document_block(documents: Sequence[tuple[str, str, str]]) -> str:
    """(kind, title, text) triples as tagged blocks."""
    return "\n\n".join(
        f'<document kind="{kind}" title="{title.replace(chr(34), chr(39))}">\n{text}\n</document>'
        for kind, title, text in documents
    )


async def extract(
    chat: ChatModel, documents: Sequence[tuple[str, str, str]], prompts: PromptRegistry | None = None
) -> Profile:
    prompt = (prompts or PromptRegistry()).get(PROMPT)
    text = prompt.render(documents=document_block(documents))
    request = ChatRequest(Tier.STRONG, PROMPT, prompt.version, (Message.user(text),), 0.0, 2500, SCHEMA)
    return await structured_call(chat, request, Profile)
