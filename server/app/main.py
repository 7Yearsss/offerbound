"""The API app: catalog + AI feedback. Run with `uv run uvicorn app.main:app`."""

import asyncio
import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse
from sqlalchemy import text

from app import db
from app.account.routes import router as account_router
from app.ai import ChatModel, Gateway
from app.catalog import importer
from app.catalog.routes import router as catalog_router
from app.feedback.routes import router as feedback_router
from app.mock.routes import router as mock_router
from app.profile.routes import router as profile_router
from app.settings import Settings, settings
from app.voice.routes import router as voice_router

log = logging.getLogger(__name__)


def create_app(config: Settings | None = None, chat: ChatModel | None = None) -> FastAPI:
    config = config or settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        if config.migrate_on_startup:
            await asyncio.to_thread(db.migrate, config.database_url)
        db.init_engine(config.database_url)
        app.state.chat_model = chat or Gateway(config)
        if config.catalog_import_on_startup:
            if config.catalog_source.is_file():
                await importer.import_file(config.catalog_source)
            else:
                log.warning("No catalog bundle at %s; serving what the database has", config.catalog_source)
        yield
        await db.dispose()

    app = FastAPI(title="Offerbound API", version="0.2.0", lifespan=lifespan)
    app.state.settings = config
    app.include_router(account_router)
    app.include_router(catalog_router)
    app.include_router(feedback_router)
    app.include_router(mock_router)
    app.include_router(profile_router)
    app.include_router(voice_router)

    @app.exception_handler(HTTPException)
    async def coded_errors(_: Request, error: HTTPException) -> JSONResponse:
        # Errors with a code are sent as {"code": ...}, the same shape as the feedback endpoint's.
        body = error.detail if isinstance(error.detail, dict) else {"detail": error.detail}
        return JSONResponse(body, status_code=error.status_code, headers=error.headers)

    @app.get("/health")
    async def health() -> dict[str, str]:
        async with db.connect() as conn:
            await conn.execute(text("select 1"))
        return {"status": "ok"}

    return app


app = create_app()
