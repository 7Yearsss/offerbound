"""Questions written for one candidate from their profile (docs/13-personalization.md, P2).

Revision ID: 0005
Revises: 0004
"""

from alembic import op

revision = "0005"
down_revision = "0004"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        create table personal_question (
            device_id        uuid        not null references device (id) on delete cascade,
            id               text        not null,
            position         int         not null,
            kind             text        not null check (kind in ('deep_dive', 'behavioral')),
            project          text,
            prompt           text        not null,
            reference_answer text        not null,
            rubric           jsonb       not null,
            created_at       timestamptz not null default now(),
            primary key (device_id, id)
        );
    """)


def downgrade() -> None:
    op.execute("drop table personal_question")
