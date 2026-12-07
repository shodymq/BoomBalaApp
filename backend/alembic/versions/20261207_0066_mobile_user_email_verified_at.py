"""Record when a mobile account's email was proven by an identity provider.

Only an email proven by Clerk (Google/Apple) may anchor identity linking.
Existing rows start as unverified: their email may have been set through the
retired unverified profile edit, and a returning Clerk user re-proves it on
the next sign-in.

Revision id 0066 (not 0065): the unmerged WhatsApp OTP candidate already owns
`20261207_0065` (phone_verified_at). If that branch merges first, point this
revision's down_revision at 20261207_0065 to keep a single Alembic head.
"""

from alembic import op
import sqlalchemy as sa


revision = '20261207_0066'
down_revision = '20261206_0064'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        'mobile_users',
        sa.Column('email_verified_at', sa.DateTime(timezone=True), nullable=True),
    )


def downgrade() -> None:
    op.drop_column('mobile_users', 'email_verified_at')
