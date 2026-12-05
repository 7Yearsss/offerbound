"""Daily count of AI interview turns per device.

Revision ID: 0003
Revises: 0002
"""

from alembic import op

revision = "0003"
down_revision = "0002"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("alter table ai_usage add column mock_turns int not null default 0")


def downgrade() -> None:
    op.execute("alter table ai_usage drop column mock_turns")
