"""Verified-phone stamp for WhatsApp OTP sign-in and explicit account linking."""

from alembic import op
import sqlalchemy as sa


revision = '20261207_0065'
down_revision = '20261206_0064'
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Existing phone values were never proven by a real channel, so they stay
    # NULL here on purpose: such accounts cannot be reached by phone sign-in.
    op.add_column(
        'mobile_users',
        sa.Column('phone_verified_at', sa.DateTime(timezone=True), nullable=True),
    )


def downgrade() -> None:
    op.drop_column('mobile_users', 'phone_verified_at')
