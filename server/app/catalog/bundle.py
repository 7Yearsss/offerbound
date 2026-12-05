"""The content bundle the app ships (tools/content/build.mjs writes it). Only the fields the server needs are typed;
nested parts it stores whole (card, rubric, questions...) stay plain JSON."""

from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field


class _Model(BaseModel):
    model_config = ConfigDict(extra="ignore", populate_by_name=True)


class Entry(_Model):
    id: str
    priority: str | None = None
    available: bool = False


class Domain(_Model):
    id: str
    title: str
    points: list[Entry] = Field(default_factory=list)


class Track(_Model):
    id: str
    title: str
    kind: Literal["technical", "behavioral"]
    levels: list[str] = Field(default_factory=list)
    domains: list[Domain] = Field(default_factory=list)


class Point(_Model):
    id: str
    track: str
    title: str
    domain: str
    levels: list[str] = Field(default_factory=list)
    importance: int = 2
    prerequisites: list[str] = Field(default_factory=list)
    card: Any = None
    rubric: list[dict[str, Any]] = Field(default_factory=list)
    common_mistakes: Any = Field(default=None, alias="commonMistakes")
    follow_ups: Any = Field(default=None, alias="followUps")
    questions: list[dict[str, Any]] = Field(default_factory=list)


class Bundle(_Model):
    version: int
    tracks: list[Track]
    points: list[Point]


def title_from_id(point_id: str) -> str:
    """A placeholder title for a planned point, without the domain prefix:
    "db-sharding-partitioning" -> "Sharding partitioning"."""
    parts = point_id.split("-")
    words = " ".join(parts[1:] if len(parts) > 1 else parts)
    return words[:1].upper() + words[1:]
