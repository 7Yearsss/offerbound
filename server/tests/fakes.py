from collections.abc import AsyncIterator

from app.ai import ChatRequest, Completion


class ScriptedModel:
    """Answers each call with the next scripted text and keeps the requests it got."""

    def __init__(self, *texts: str, available: bool = True) -> None:
        self.texts = list(texts)
        self.requests: list[ChatRequest] = []
        self._available = available

    def available(self) -> bool:
        return self._available

    async def complete(self, request: ChatRequest) -> Completion:
        self.requests.append(request)
        return Completion(self.texts.pop(0), "scripted")

    async def stream(self, request: ChatRequest) -> AsyncIterator[str]:
        yield (await self.complete(request)).text
