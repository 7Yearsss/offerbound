import os
from collections.abc import AsyncIterator, Iterator

import pytest
from httpx import ASGITransport, AsyncClient

from app.settings import Settings


@pytest.fixture(scope="session")
def database_url() -> Iterator[str]:
    """A throwaway Postgres: from TEST_DATABASE_URL (CI service) or a testcontainer."""
    if url := os.environ.get("TEST_DATABASE_URL"):
        yield url
        return
    from testcontainers.postgres import PostgresContainer

    with PostgresContainer("postgres:16-alpine", driver="psycopg") as pg:
        yield pg.get_connection_url()


@pytest.fixture(scope="session")
def config(database_url: str) -> Settings:
    return Settings(
        database_url=database_url, ai_gateway_url="", ai_gateway_key="", app_attest_required=False, token_secret="t"
    )


async def client_for(app, register: bool = True) -> AsyncIterator[AsyncClient]:
    """A client for `app` with its lifespan running; signed in as a new (unattested) device unless told not to."""
    async with (
        app.router.lifespan_context(app),
        AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client,
    ):
        if register:
            token = (await client.post("/api/v1/devices", json={})).json()["token"]
            client.headers["Authorization"] = f"Bearer {token}"
        yield client
