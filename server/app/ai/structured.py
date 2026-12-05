"""Structured output: ask for JSON matching a schema, validate it, and give the model one chance to fix it.

Problems are reported back to the model in English, whatever the server's locale."""

import json
import re
from collections.abc import Callable, Sequence

from pydantic import BaseModel, ValidationError

from app.ai.errors import AiError, AiErrorKind
from app.ai.gateway import ChatModel, ChatRequest, Message

_FENCE = re.compile(r"^\s*```(?:json)?\s*\n?(.*?)\n?\s*```\s*$", re.DOTALL)
_ATTEMPTS = 2


def strip_fences(text: str) -> str:
    match = _FENCE.match(text)
    return match.group(1) if match else text.strip()


def _problems[T: BaseModel](
    text: str, model: type[T], check: Callable[[T], Sequence[str]] | None
) -> tuple[T | None, list[str]]:
    try:
        value = model.model_validate_json(strip_fences(text))
    except ValidationError as error:
        problems = []
        for e in error.errors(include_url=False):
            where = ".".join(str(p) for p in e["loc"]) or "response"
            problems.append(
                f"{where}: {e['msg']}" if e["type"] != "json_invalid" else "The response is not valid JSON."
            )
        return None, problems
    extra = list(check(value)) if check else []
    return (value, []) if not extra else (None, extra)


async def structured_call[T: BaseModel](
    chat: ChatModel, request: ChatRequest, model: type[T], check: Callable[[T], Sequence[str]] | None = None
) -> T:
    """Returns the parsed result. Raises AiError(INVALID_OUTPUT) after two unusable answers."""
    if request.json_schema is None:
        request = ChatRequest(
            request.tier,
            request.prompt_id,
            request.prompt_version,
            request.messages,
            request.temperature,
            request.max_tokens,
            model.model_json_schema(),
        )
    problems: list[str] = []
    for _ in range(_ATTEMPTS):
        completion = await chat.complete(request)
        value, problems = _problems(completion.text, model, check)
        if value is not None:
            return value
        fix = (
            "That response can't be used. Fix these problems and answer again with only the JSON object:\n"
            + "\n".join(f"- {p}" for p in problems)
        )
        request = request.with_messages([*request.messages, Message.assistant(completion.text), Message.user(fix)])
    raise AiError(AiErrorKind.INVALID_OUTPUT, "; ".join(problems) or json.dumps("no usable output"))
