"""Matches the target job against the bank (P4): the points the app moves to the front of the candidate's path."""

from collections.abc import Sequence
from typing import Any

from pydantic import BaseModel, Field

from app.ai import ChatModel, ChatRequest, Message, PromptRegistry, Tier, structured_call
from app.catalog.questions import PointTitle

PROMPT = "profile/focus"
MAX_FOCUS = 12


class _Focus(BaseModel):
    points: list[str] = Field(max_length=20)


async def focus_points(
    chat: ChatModel, profile: dict[str, Any], points: Sequence[PointTitle], prompts: PromptRegistry | None = None
) -> list[str]:
    """Point ids, most important first. Empty when there's no job description to match."""
    requirements = [str(r) for r in profile.get("requirements") or []]
    if not requirements or not points:
        return []
    ids = {p.id for p in points}
    prompt = (prompts or PromptRegistry()).get(PROMPT)
    text = prompt.render(
        requirements="\n".join(f"- {r}" for r in requirements),
        target=str(profile.get("targetRole") or "not stated"),
        skills=", ".join(str(s) for s in profile.get("skills") or []) or "not stated",
        points="\n".join(f"{p.id} | {p.track} | {p.title}" for p in points),
    )
    schema = {
        "type": "object",
        "additionalProperties": False,
        "required": ["points"],
        "properties": {"points": {"type": "array", "items": {"type": "string", "enum": sorted(ids)}}},
    }
    request = ChatRequest(Tier.FAST, PROMPT, prompt.version, (Message.user(text),), 0.0, 600, schema)

    def check(result: _Focus) -> list[str]:
        unknown = [p for p in result.points if p not in ids]
        return [f"{unknown} are not ids from the list"] if unknown else []

    result = await structured_call(chat, request, _Focus, check)
    return list(dict.fromkeys(result.points))[:MAX_FOCUS]
