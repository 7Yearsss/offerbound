"""Prompts live as Markdown under app/prompts/<id>.md. Each has a version (a short hash of its text) that is
recorded with every call, so quality and cost can be compared per prompt version."""

import hashlib
import re
from dataclasses import dataclass
from functools import cache
from pathlib import Path

_ID = re.compile(r"[a-z0-9-]+(/[a-z0-9-]+)*")
_PLACEHOLDER = re.compile(r"\{\{\s*([a-zA-Z0-9_]+)\s*\}\}")
_ROOT = Path(__file__).resolve().parent.parent / "prompts"


@dataclass(frozen=True, slots=True)
class Prompt:
    id: str
    version: str
    template: str

    def render(self, **values: str) -> str:
        def fill(match: re.Match[str]) -> str:
            name = match.group(1)
            if name not in values:
                raise ValueError(f"Prompt {self.id} needs a value for {name}")
            return values[name]

        return _PLACEHOLDER.sub(fill, self.template)


class PromptRegistry:
    def __init__(self, root: Path = _ROOT) -> None:
        self._root = root

    @cache  # noqa: B019 - one registry per process; prompts never change while it runs
    def get(self, prompt_id: str) -> Prompt:
        if not _ID.fullmatch(prompt_id):
            raise ValueError(f"Bad prompt id: {prompt_id}")
        raw = (self._root / f"{prompt_id}.md").read_bytes()
        return Prompt(prompt_id, hashlib.sha256(raw).hexdigest()[:8], raw.decode("utf-8"))
