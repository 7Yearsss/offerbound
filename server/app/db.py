"""One async engine for the app. Queries are plain SQL (like the schema in migrations/): the catalog keeps its
nested parts as JSONB and is always read whole, so an ORM would add little."""

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from pathlib import Path

from alembic import command
from alembic.config import Config
from sqlalchemy.ext.asyncio import AsyncConnection, AsyncEngine, create_async_engine

_engine: AsyncEngine | None = None


def init_engine(url: str) -> AsyncEngine:
    global _engine
    _engine = create_async_engine(url, pool_pre_ping=True)
    return _engine


def engine() -> AsyncEngine:
    if _engine is None:
        raise RuntimeError("Database engine not initialized")
    return _engine


async def dispose() -> None:
    global _engine
    if _engine is not None:
        await _engine.dispose()
        _engine = None


@asynccontextmanager
async def connect() -> AsyncIterator[AsyncConnection]:
    async with engine().connect() as connection:
        yield connection


@asynccontextmanager
async def transaction() -> AsyncIterator[AsyncConnection]:
    async with engine().begin() as connection:
        yield connection


_SERVER = Path(__file__).resolve().parent.parent


def migrate(url: str) -> None:
    """Brings the schema up to date (blocking; call it in a thread from async code)."""
    config = Config(str(_SERVER / "alembic.ini"))
    config.set_main_option("script_location", str(_SERVER / "migrations"))
    config.attributes["url"] = url
    command.upgrade(config, "head")
