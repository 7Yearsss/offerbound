"""Alembic runs migrations synchronously with the same psycopg driver the app uses."""

from alembic import context
from sqlalchemy import create_engine, pool

from app.settings import settings

url = context.config.attributes.get("url") or settings().database_url


def run_offline() -> None:
    context.configure(url=url, literal_binds=True)
    with context.begin_transaction():
        context.run_migrations()


def run_online() -> None:
    connectable = create_engine(url, poolclass=pool.NullPool)
    with connectable.connect() as connection:
        context.configure(connection=connection)
        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_offline()
else:
    run_online()
