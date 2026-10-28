"""Store WhatsApp conversation correlation on birthday leads."""

from alembic import op
import sqlalchemy as sa


revision = '20261028_0060'
down_revision = '20261028_0059'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        'birthday_requests',
        sa.Column('source_conversation_id', sa.String(length=128), nullable=True),
    )


def downgrade() -> None:
    op.drop_column('birthday_requests', 'source_conversation_id')
