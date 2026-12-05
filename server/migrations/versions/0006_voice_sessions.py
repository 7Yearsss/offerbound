"""Daily count of real-time voice interviews per device.

Revision ID: 0006
Revises: 0005
"""

from alembic import op

revision = "0006"
down_revision = "0005"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("alter table ai_usage add column voice_sessions int not null default 0")


def downgrade() -> None:
    op.execute("alter table ai_usage drop column voice_sessions")
