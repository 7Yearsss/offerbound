"""Catalog (docs/04-data-model.md) and the AI call log (docs/12-ai-integration.md §4.5).

Points keep their nested parts (card, rubric, questions) as JSONB: they are always read whole.

Revision ID: 0001
Revises:
"""

from alembic import op

revision = "0001"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        create table catalog_import (
            id             bigserial primary key,
            checksum       text        not null unique,
            bundle_version int         not null,
            point_count    int         not null,
            imported_at    timestamptz not null default now()
        );

        create table track (
            id       text primary key,
            title    text   not null,
            kind     text   not null check (kind in ('technical', 'behavioral')),
            levels   text[] not null,
            position int    not null
        );

        create table domain (
            id       text primary key,
            track_id text not null references track (id) on delete cascade,
            title    text not null,
            position int  not null
        );

        create table knowledge_point (
            id              text primary key,
            track_id        text    not null references track (id) on delete cascade,
            domain_id       text    not null references domain (id) on delete cascade,
            title           text    not null,
            levels          text[]  not null,
            importance      int     not null check (importance between 1 and 3),
            priority        text,
            available       boolean not null default false,
            position        int     not null,
            prerequisites   text[]  not null default '{}',
            card            jsonb,
            rubric          jsonb,
            common_mistakes jsonb,
            follow_ups      jsonb,
            questions       jsonb,
            updated_at      timestamptz not null default now()
        );

        create index knowledge_point_domain on knowledge_point (domain_id, position);

        create table ai_call (
            id             bigint generated always as identity primary key,
            created_at     timestamptz not null default now(),
            prompt_id      text        not null,
            prompt_version text,
            tier           text        not null,
            model          text,
            input_tokens   int         not null default 0,
            output_tokens  int         not null default 0,
            latency_ms     bigint      not null default 0,
            ok             boolean     not null,
            error          text
        );

        create index ai_call_prompt_created on ai_call (prompt_id, created_at);
    """)


def downgrade() -> None:
    for table in ("ai_call", "knowledge_point", "domain", "track", "catalog_import"):
        op.execute(f"drop table {table}")
