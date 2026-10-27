"""Preserve room and slot preferences on birthday leads.

These values are user preferences only. They intentionally do not reference
the booking catalog yet: the branch-scoped catalog mapping is still a release
blocker, and a pending lead must never occupy a slot.
"""

from alembic import op
import sqlalchemy as sa


revision = '20261027_0052'
down_revision = '20261026_0051'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        'birthday_requests',
        sa.Column('preferred_room_id', sa.String(length=32), nullable=True),
    )
    op.add_column(
        'birthday_requests',
        sa.Column('preferred_slot_id', sa.String(length=32), nullable=True),
    )


def downgrade() -> None:
    op.drop_column('birthday_requests', 'preferred_slot_id')
    op.drop_column('birthday_requests', 'preferred_room_id')
