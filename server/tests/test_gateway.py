import json

import httpx2 as httpx
import pytest

from app.ai import AiError, AiErrorKind, ChatRequest, Gateway, Message, Tier
from app.ai.usage import Call
from app.settings import Settings


class Calls:
    def __init__(self) -> None:
        self.calls: list[Call] = []

    async def record(self, call: Call) -> None:
        self.calls.append(call)


class Server:
    """A fake gateway: answers each request with the next scripted response (or raises it)."""

    def __init__(self, *responses) -> None:
        self.responses = list(responses)
        self.requests: list[httpx.Request] = []

    def handle(self, request: httpx.Request) -> httpx.Response:
        self.requests.append(request)
        assert request.url.path == "/v1/chat/completions"
        nxt = self.responses.pop(0) if len(self.responses) > 1 else self.responses[0]
        if isinstance(nxt, Exception):
            raise nxt
        return nxt

    def sent(self, i: int = 0) -> dict:
        return json.loads(self.requests[i].content)


def gateway(recorder: Calls, server: Server, url: str = "https://gw.test", **models: list[str]) -> Gateway:
    config = Settings(
        ai_gateway_url=url,
        ai_gateway_key="key",
        ai_models_fast=models.get("fast", ["f1", "f2"]),
        ai_models_strong=models.get("strong", []),
        ai_request_timeout=1,
        ai_connect_timeout=1,
    )
    return Gateway(config, recorder, httpx.MockTransport(server.handle))


def request(schema: dict | None = None) -> ChatRequest:
    return ChatRequest(Tier.FAST, "feedback/judge", "abcd1234", (Message.user("hi"),), 0.2, 50, schema)


def ok(text: str, model: str = "f1") -> httpx.Response:
    return httpx.Response(
        200,
        json={
            "id": "x",
            "object": "chat.completion",
            "created": 0,
            "model": model,
            "choices": [{"index": 0, "finish_reason": "stop", "message": {"role": "assistant", "content": text}}],
            "usage": {"prompt_tokens": 5, "completion_tokens": 1, "total_tokens": 6},
        },
    )


async def test_sends_the_payload_with_a_strict_schema():
    server = Server(ok("done"))
    recorder = Calls()
    completion = await gateway(recorder, server).complete(request({"type": "object"}))
    assert completion.text == "done"
    sent = server.sent()
    assert sent["model"] == "f1" and sent["max_tokens"] == 50 and sent["temperature"] == 0.2
    assert sent["response_format"]["json_schema"] == {
        "name": "feedback_judge",
        "strict": True,
        "schema": {"type": "object"},
    }
    assert server.requests[0].headers["authorization"] == "Bearer key"
    assert recorder.calls[0].ok and recorder.calls[0].input_tokens == 5


async def test_a_base_url_ending_in_v1_is_used_as_is():
    assert (await gateway(Calls(), Server(ok("x")), url="https://gw.test/v1/").complete(request())).text == "x"


@pytest.mark.parametrize("failure", [429, 500, 408, httpx.ConnectError("down"), httpx.ReadTimeout("slow")])
async def test_fails_over_on_transient_errors(failure):
    side = httpx.Response(failure) if isinstance(failure, int) else failure
    server = Server(side, ok("second", "f2"))
    recorder = Calls()
    assert (await gateway(recorder, server).complete(request())).text == "second"
    assert [server.sent(i)["model"] for i in range(2)] == ["f1", "f2"]
    assert [c.ok for c in recorder.calls] == [False, True]


async def test_stops_on_a_bad_request():
    server = Server(httpx.Response(400))
    with pytest.raises(AiError) as caught:
        await gateway(Calls(), server).complete(request())
    assert caught.value.kind is AiErrorKind.UNAVAILABLE and len(server.requests) == 1


async def test_unavailable_when_every_model_fails():
    with pytest.raises(AiError) as caught:
        await gateway(Calls(), Server(httpx.Response(503))).complete(request())
    assert caught.value.kind is AiErrorKind.UNAVAILABLE and "f1: HTTP 503; f2: HTTP 503" in str(caught.value)


async def test_disabled_without_configuration_or_models():
    plain = Gateway(Settings(ai_gateway_url="", ai_gateway_key=""), Calls())
    assert not plain.available()
    with pytest.raises(AiError) as caught:
        await plain.complete(request())
    assert caught.value.kind is AiErrorKind.DISABLED
    strong = ChatRequest(Tier.STRONG, "p", None, (Message.user("x"),))
    with pytest.raises(AiError):
        await gateway(Calls(), Server(ok("x"))).complete(strong)


def sse_chunks(*parts: str, usage: bool = True) -> bytes:
    lines = []
    for p in parts:
        lines.append(
            {
                "id": "s",
                "object": "chat.completion.chunk",
                "created": 0,
                "model": "f1",
                "choices": [{"index": 0, "delta": {"content": p}, "finish_reason": None}],
            }
        )
    if usage:
        lines.append(
            {
                "id": "s",
                "object": "chat.completion.chunk",
                "created": 0,
                "model": "f1",
                "choices": [],
                "usage": {"prompt_tokens": 7, "completion_tokens": 3, "total_tokens": 10},
            }
        )
    return ("".join(f"data: {json.dumps(x)}\n\n" for x in lines) + "data: [DONE]\n\n").encode()


async def test_streams_deltas_and_records_usage():
    server = Server(httpx.Response(200, content=sse_chunks("Hel", "lo"), headers={"content-type": "text/event-stream"}))
    recorder = Calls()
    parts = [p async for p in gateway(recorder, server).stream(request())]
    assert parts == ["Hel", "lo"]
    sent = server.sent()
    assert sent["stream"] is True and sent["stream_options"] == {"include_usage": True}
    assert recorder.calls[-1].ok and recorder.calls[-1].output_tokens == 3


async def test_a_stream_fails_over_before_any_text():
    server = Server(
        httpx.Response(502),
        httpx.Response(200, content=sse_chunks("ok"), headers={"content-type": "text/event-stream"}),
    )
    assert [p async for p in gateway(Calls(), server).stream(request())] == ["ok"]


def test_long_generations_get_a_longer_timeout() -> None:
    gateway = Gateway(Settings(ai_gateway_url="http://gateway", ai_gateway_key="k", ai_request_timeout=30))
    short = ChatRequest(Tier.FAST, "p", None, (Message.user("hi"),), max_tokens=800)
    long = ChatRequest(Tier.STRONG, "p", None, (Message.user("hi"),), max_tokens=4000)
    assert gateway._timeout_for(short).read == 30
    assert gateway._timeout_for(long).read == 80


def test_realtime_turns_try_their_own_provider_then_the_fast_models() -> None:
    settings = Settings(
        ai_gateway_url="http://gateway",
        ai_gateway_key="k",
        ai_models_fast=["fast-a"],
        realtime_gateway_key="rk",
        ai_models_realtime=["quick"],
    )
    gateway = Gateway(settings)
    request = ChatRequest(Tier.REALTIME, "p", None, (Message.user("hi"),))
    routes = [(model, extra) for _, model, _, extra in gateway._routes(request)]
    assert routes == [("quick", {"reasoning_effort": "low"}), ("fast-a", {})]
    without = Gateway(Settings(ai_gateway_url="http://gateway", ai_gateway_key="k", ai_models_fast=["fast-a"]))
    assert [model for _, model, _, _ in without._routes(request)] == ["fast-a"]
