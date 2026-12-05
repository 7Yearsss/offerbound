from collections.abc import AsyncIterator

from app.ai import AiError, ChatRequest, Completion


class ScriptedModel:
    """Answers each call with the next scripted text and keeps the requests it got. Texts in `by_prompt` answer
    only that prompt (calls can run concurrently); an exception in a script is raised instead."""

    def __init__(self, *texts: str, available: bool = True, by_prompt: dict[str, list] | None = None) -> None:
        self.texts = list(texts)
        self.by_prompt = by_prompt or {}
        self.requests: list[ChatRequest] = []
        self._available = available

    def available(self) -> bool:
        return self._available

    def _next(self, request: ChatRequest):
        self.requests.append(request)
        queue = self.by_prompt.get(request.prompt_id) or self.texts
        item = queue.pop(0)
        if isinstance(item, AiError):
            raise item
        return item

    async def complete(self, request: ChatRequest) -> Completion:
        return Completion(self._next(request), "scripted")

    async def stream(self, request: ChatRequest) -> AsyncIterator[str]:
        text = self._next(request)
        for word in text.split(" "):
            yield word + " "
