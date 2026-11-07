"""Persist website intake fingerprints for idempotency conflicts."""
from alembic import op
import sqlalchemy as sa

revision = '20261031_0062'
down_revision = '20261028_0061'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column('birthday_requests', sa.Column('website_input_fingerprint', sa.String(64), nullable=True))


def downgrade() -> None:
    op.drop_column('birthday_requests', 'website_input_fingerprint')
