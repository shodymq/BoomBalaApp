"""Mark erased mobile accounts."""

from alembic import op
import sqlalchemy as sa


revision = '20261124_0062'
down_revision = '20261028_0061'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        'mobile_users',
        sa.Column('deleted_at', sa.DateTime(timezone=True), nullable=True),
    )


def downgrade() -> None:
    op.drop_column('mobile_users', 'deleted_at')
