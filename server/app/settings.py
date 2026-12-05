"""Configuration from environment variables (and server/.env in development)."""

from functools import lru_cache
from pathlib import Path
from typing import Annotated

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict

_REPO = Path(__file__).resolve().parents[2]
_BUNDLED_CONTENT = _REPO / "ios/Packages/OfferboundKit/Sources/OfferboundCore/Resources/content.json"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+psycopg://offerbound:offerbound@localhost:5432/offerbound"

    # The question bank built by tools/content: the same file the app ships. The Docker image copies it in.
    catalog_source: Path = _BUNDLED_CONTENT
    catalog_import_on_startup: bool = True
    migrate_on_startup: bool = True

    # Model gateway (docs/12-ai-integration.md §4.5): any OpenAI-compatible endpoint, e.g. new-api.
    # Without a URL and key, AI is off and features keep their offline results.
    ai_gateway_url: str = ""
    ai_gateway_key: str = ""
    # Per tier, the models to try in order (comma-separated); the first is the primary, the rest are fallbacks.
    ai_models_fast: Annotated[list[str], NoDecode] = Field(default_factory=list)
    ai_models_strong: Annotated[list[str], NoDecode] = Field(default_factory=list)
    # The REALTIME tier (live voice turns): a low-latency OpenAI-compatible provider, e.g. Groq. Without a key the
    # tier uses the FAST models above.
    realtime_gateway_url: str = "https://api.groq.com/openai/v1"
    realtime_gateway_key: str = ""
    ai_models_realtime: Annotated[list[str], NoDecode] = Field(default_factory=lambda: ["openai/gpt-oss-120b"])
    realtime_request_timeout: float = 2.5
    # Reasoning models (gpt-oss) think before answering; "low" keeps a turn well under a second. Empty: not sent.
    realtime_reasoning_effort: str = "low"
    ai_connect_timeout: float = 3.0
    ai_request_timeout: float = 30.0

    # Accounts (docs/12-ai-integration.md §5). APP_ID is "<team id>.<bundle id>", the App Attest relying party.
    app_id: str = "4C5V45WD8H.com.xxb.offerbound"
    # Off only for local development and the simulator, which has no App Attest.
    app_attest_required: bool = True
    # Signs bearer tokens; must be set (and shared) in production. Empty: a random one per process.
    token_secret: str = ""
    token_ttl_days: int = 90
    free_feedbacks_per_day: int = 5
    # AI interviewer turns; a cap against abuse, well above a day of real interviews.
    mock_turns_per_day: int = 80

    # Real-time voice interviews (docs/12-ai-integration.md §4.8). Without all three, voice is off and the app keeps
    # its on-device interview.
    livekit_url: str = ""
    livekit_api_key: str = ""
    livekit_api_secret: str = ""
    voice_sessions_per_day: int = 3
    # "script": the code runs the interview and the model decides each turn. "task": an experiment where the model
    # runs each question as a LiveKit AgentTask (app/voice/tasked.py). Dispatch metadata can pick one per room.
    interview_mode: str = "script"
    # ElevenLabs voice for the interviewer; ELEVEN_API_KEY is read by the agent's plugins.
    voice_id: str = "JBFqnCBsd6RMkjVDRZzb"

    @field_validator("ai_models_fast", "ai_models_strong", "ai_models_realtime", mode="before")
    @classmethod
    def _split(cls, value: object) -> object:
        if isinstance(value, str):
            return [name.strip() for name in value.split(",") if name.strip()]
        return value


@lru_cache
def settings() -> Settings:
    return Settings()
