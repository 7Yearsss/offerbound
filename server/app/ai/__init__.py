"""Model access for features (docs/12-ai-integration.md §4.5–4.6): our own thin client over an OpenAI-compatible
gateway, with per-tier failover, structured output and a log of every call."""

from app.ai.errors import AiError, AiErrorKind
from app.ai.gateway import ChatModel, ChatRequest, Completion, Gateway, Message, Tier
from app.ai.prompts import Prompt, PromptRegistry
from app.ai.structured import structured_call

__all__ = [
    "AiError",
    "AiErrorKind",
    "ChatModel",
    "ChatRequest",
    "Completion",
    "Gateway",
    "Message",
    "Prompt",
    "PromptRegistry",
    "Tier",
    "structured_call",
]
