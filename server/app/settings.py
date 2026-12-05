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
    ai_connect_timeout: float = 3.0
    ai_request_timeout: float = 30.0

    @field_validator("ai_models_fast", "ai_models_strong", mode="before")
    @classmethod
    def _split(cls, value: object) -> object:
        if isinstance(value, str):
            return [name.strip() for name in value.split(",") if name.strip()]
        return value


@lru_cache
def settings() -> Settings:
    return Settings()
