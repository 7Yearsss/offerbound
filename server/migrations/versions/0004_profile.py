"""The candidate's documents and the profile derived from them (docs/13-personalization.md).

Revision ID: 0004
Revises: 0003
"""

from alembic import op

revision = "0004"
down_revision = "0003"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        create table profile_document (
            id         uuid primary key,
            device_id  uuid        not null references device (id) on delete cascade,
            kind       text        not null check (kind in ('resume', 'job', 'notes')),
            title      text        not null,
            body       text        not null,
            created_at timestamptz not null default now()
        );
        create index profile_document_device on profile_document (device_id, created_at);

        create table profile (
            device_id  uuid primary key references device (id) on delete cascade,
            data       jsonb       not null,
            updated_at timestamptz not null default now()
        );
    """)


def downgrade() -> None:
    op.execute("drop table profile")
    op.execute("drop table profile_document")
