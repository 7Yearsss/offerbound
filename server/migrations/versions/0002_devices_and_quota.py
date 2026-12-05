"""Anonymous device accounts, App Attest challenges, and daily AI usage (docs/12-ai-integration.md §5).

Revision ID: 0002
Revises: 0001
"""

from alembic import op

revision = "0002"
down_revision = "0001"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        create table device (
            id           uuid primary key,
            key_id       bytea unique,
            public_key   bytea,
            sign_count   bigint      not null default 0,
            environment  text        not null check (environment in ('development', 'production', 'unattested')),
            receipt      bytea,
            revoked      boolean     not null default false,
            created_at   timestamptz not null default now(),
            last_seen_at timestamptz not null default now()
        );

        create table attest_challenge (
            value      bytea primary key,
            expires_at timestamptz not null
        );

        create table ai_usage (
            device_id uuid not null references device (id) on delete cascade,
            day       date not null,
            feedbacks int  not null default 0,
            primary key (device_id, day)
        );
    """)


def downgrade() -> None:
    for table in ("ai_usage", "attest_challenge", "device"):
        op.execute(f"drop table {table}")
