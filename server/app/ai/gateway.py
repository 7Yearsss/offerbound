"""Our own thin client over an OpenAI-compatible gateway such as new-api (docs/12 §4.6: no SDK wrapper).

The openai package is only the HTTP client: its own retries are off and failover is ours. Each tier lists models in
order; a call moves to the next model on timeouts, connection errors, 408/409/429 and 5xx, and stops on other 4xx
(the request itself is wrong). A stream never fails over once text has reached the caller.
"""

import re
import time
from collections.abc import AsyncIterator, Sequence
from dataclasses import dataclass, field, replace
from enum import StrEnum
from typing import Any, Literal, Protocol

import openai
from openai import AsyncOpenAI

from app.ai.errors import AiError, AiErrorKind
from app.ai.usage import Call, DbUsageRecorder, UsageRecorder
from app.settings import Settings


class Tier(StrEnum):
    FAST = "fast"
    STRONG = "strong"
    # A live voice turn: first-token latency is what counts. Served by its own provider when one is configured,
    # falling back to the FAST models.
    REALTIME = "realtime"


@dataclass(frozen=True, slots=True)
class Message:
    role: Literal["system", "user", "assistant"]
    content: str

    @staticmethod
    def system(content: str) -> "Message":
        return Message("system", content)

    @staticmethod
    def user(content: str) -> "Message":
        return Message("user", content)

    @staticmethod
    def assistant(content: str) -> "Message":
        return Message("assistant", content)


@dataclass(frozen=True, slots=True)
class ChatRequest:
    tier: Tier
    prompt_id: str
    prompt_version: str | None
    messages: tuple[Message, ...]
    temperature: float = 0.0
    max_tokens: int = 800
    json_schema: dict[str, Any] | None = field(default=None, hash=False, compare=False)

    def __post_init__(self) -> None:
        if not self.messages:
            raise ValueError("a request needs at least one message")
        if self.max_tokens <= 0:
            raise ValueError("max_tokens must be positive")

    def with_messages(self, messages: Sequence[Message]) -> "ChatRequest":
        return replace(self, messages=tuple(messages))


@dataclass(frozen=True, slots=True)
class Completion:
    text: str
    model: str
    input_tokens: int = 0
    output_tokens: int = 0
    latency_ms: int = 0


class ChatModel(Protocol):
    def available(self) -> bool: ...

    async def complete(self, request: ChatRequest) -> Completion: ...

    def stream(self, request: ChatRequest) -> AsyncIterator[str]: ...


_RETRYABLE = {408, 409, 429}
_SCHEMA_NAME = re.compile(r"[^A-Za-z0-9_-]")


def _base_url(url: str) -> str:
    url = url.rstrip("/")
    return url if url.endswith("/v1") else url + "/v1"


def _failover(error: Exception) -> bool:
    if isinstance(error, openai.APIStatusError):
        return error.status_code in _RETRYABLE or error.status_code >= 500
    return isinstance(error, openai.APITimeoutError | openai.APIConnectionError)


def _describe(error: Exception) -> str:
    if isinstance(error, openai.APIStatusError):
        return f"HTTP {error.status_code}"
    if isinstance(error, openai.APITimeoutError):
        return "timeout"
    if isinstance(error, openai.APIConnectionError):
        return "connection error"
    return type(error).__name__


class Gateway:
    def __init__(self, settings: Settings, recorder: UsageRecorder | None = None, transport: Any = None) -> None:
        """`transport` replaces the HTTP transport (tests pass a mock one)."""
        self._models = {Tier.FAST: list(settings.ai_models_fast), Tier.STRONG: list(settings.ai_models_strong)}
        self._realtime_models = list(settings.ai_models_realtime)
        self._realtime_timeout = settings.realtime_request_timeout
        self._realtime_reasoning = settings.realtime_reasoning_effort
        self._recorder = recorder or DbUsageRecorder()
        self._timeout = settings.ai_request_timeout
        self._connect_timeout = settings.ai_connect_timeout
        self._client: AsyncOpenAI | None = None
        if settings.ai_gateway_url and settings.ai_gateway_key:
            self._client = AsyncOpenAI(
                base_url=_base_url(settings.ai_gateway_url),
                api_key=settings.ai_gateway_key,
                max_retries=0,
                timeout=openai.Timeout(settings.ai_request_timeout, connect=settings.ai_connect_timeout),
                http_client=openai.DefaultAsyncHttpx2Client(transport=transport) if transport else None,
            )
        self._realtime: AsyncOpenAI | None = None
        if settings.realtime_gateway_url and settings.realtime_gateway_key:
            self._realtime = AsyncOpenAI(
                base_url=_base_url(settings.realtime_gateway_url),
                api_key=settings.realtime_gateway_key,
                max_retries=0,
                timeout=openai.Timeout(settings.realtime_request_timeout, connect=settings.ai_connect_timeout),
                http_client=openai.DefaultAsyncHttpx2Client(transport=transport) if transport else None,
            )

    def available(self) -> bool:
        return self._client is not None and any(self._models.values())

    def _routes(self, request: ChatRequest) -> list[tuple[AsyncOpenAI, str, openai.Timeout, dict[str, Any]]]:
        """(client, model, timeout, extra request fields) to try in order."""
        routes: list[tuple[AsyncOpenAI, str, openai.Timeout, dict[str, Any]]] = []
        tier = request.tier
        if tier is Tier.REALTIME:
            if self._realtime is not None:
                quick = openai.Timeout(self._realtime_timeout, connect=self._connect_timeout)
                extra = {"reasoning_effort": self._realtime_reasoning} if self._realtime_reasoning else {}
                routes += [(self._realtime, model, quick, extra) for model in self._realtime_models]
            tier = Tier.FAST
        if self._client is not None:
            routes += [(self._client, model, self._timeout_for(request), {}) for model in self._models.get(tier, [])]
        if not routes:
            raise AiError(AiErrorKind.DISABLED, f"AI is not configured for tier {request.tier}")
        return routes

    def _timeout_for(self, request: ChatRequest) -> openai.Timeout:
        """Long generations (a set of personal questions is a few thousand tokens) need longer than a grade does;
        budget about 50 output tokens a second, never less than the configured timeout."""
        return openai.Timeout(max(self._timeout, request.max_tokens / 50), connect=self._connect_timeout)

    def _payload(self, request: ChatRequest, model: str) -> dict[str, Any]:
        payload: dict[str, Any] = {
            "model": model,
            "temperature": request.temperature,
            "max_tokens": request.max_tokens,
            "messages": [{"role": m.role, "content": m.content} for m in request.messages],
        }
        if request.json_schema is not None:
            payload["response_format"] = {
                "type": "json_schema",
                "json_schema": {
                    "name": _SCHEMA_NAME.sub("_", request.prompt_id),
                    "strict": True,
                    "schema": request.json_schema,
                },
            }
        return payload

    async def _record(
        self,
        request: ChatRequest,
        model: str,
        started: float,
        ok: bool,
        error: str | None = None,
        input_tokens: int = 0,
        output_tokens: int = 0,
    ) -> int:
        latency = int((time.monotonic() - started) * 1000)
        await self._recorder.record(
            Call(
                request.prompt_id,
                request.prompt_version,
                request.tier.value,
                model,
                input_tokens,
                output_tokens,
                latency,
                ok,
                error,
            )
        )
        return latency

    async def complete(self, request: ChatRequest) -> Completion:
        failures: list[str] = []
        for client, model, timeout, extra in self._routes(request):
            started = time.monotonic()
            try:
                response = await client.chat.completions.create(
                    **self._payload(request, model), timeout=timeout, extra_body=extra or None
                )
            except Exception as error:
                await self._record(request, model, started, False, _describe(error))
                failures.append(f"{model}: {_describe(error)}")
                if _failover(error):
                    continue
                break
            text = (response.choices[0].message.content or "") if response.choices else ""
            usage = response.usage
            tokens_in, tokens_out = (usage.prompt_tokens, usage.completion_tokens) if usage else (0, 0)
            latency = await self._record(request, model, started, True, None, tokens_in, tokens_out)
            return Completion(text, response.model or model, tokens_in, tokens_out, latency)
        raise AiError(AiErrorKind.UNAVAILABLE, "; ".join(failures))

    async def stream(self, request: ChatRequest) -> AsyncIterator[str]:
        failures: list[str] = []
        for client, model, timeout, extra in self._routes(request):
            started = time.monotonic()
            sent = False
            tokens_in = tokens_out = 0
            try:
                chunks = await client.chat.completions.create(
                    **self._payload(request, model),
                    stream=True,
                    stream_options={"include_usage": True},
                    timeout=timeout,
                    extra_body=extra or None,
                )
                async for chunk in chunks:
                    if chunk.usage:
                        tokens_in, tokens_out = chunk.usage.prompt_tokens, chunk.usage.completion_tokens
                    for choice in chunk.choices:
                        if choice.delta and choice.delta.content:
                            sent = True
                            yield choice.delta.content
            except Exception as error:
                await self._record(request, model, started, False, _describe(error), tokens_in, tokens_out)
                failures.append(f"{model}: {_describe(error)}")
                if not sent and _failover(error):
                    continue
                raise AiError(AiErrorKind.UNAVAILABLE, "; ".join(failures)) from error
            await self._record(request, model, started, True, None, tokens_in, tokens_out)
            return
        raise AiError(AiErrorKind.UNAVAILABLE, "; ".join(failures))
