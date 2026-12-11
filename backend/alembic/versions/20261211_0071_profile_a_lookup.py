"""Allow explicitly identified Profile A leases without an OTP countdown."""
from alembic import op
import sqlalchemy as sa

revision = '20261211_0071'
down_revision = '20261211_0070'
branch_labels = None
depends_on = None

_CHECK = 'ck_v2_credential_state'
_TABLE = 'mobile_phone_credentials'
_OLD = (
    "(state = 'unverified' AND lookup_digest IS NOT NULL AND lease_expires_at IS NOT NULL "
    "AND handle_digest IS NOT NULL AND revoked_at IS NULL) OR "
    "(state IN ('detached', 'verified') AND lookup_digest IS NULL AND lease_expires_at IS NULL "
    "AND revoked_at IS NULL) OR "
    "(state = 'revoked' AND lookup_digest IS NULL AND lease_expires_at IS NULL AND revoked_at IS NOT NULL)"
)
_NEW = (
    "(state = 'unverified' AND lookup_digest IS NOT NULL "
    "AND ((lookup_mode = 'timed' AND lease_expires_at IS NOT NULL) "
    "OR (lookup_mode = 'no_otp_launch' AND lease_expires_at IS NULL)) "
    "AND handle_digest IS NOT NULL AND revoked_at IS NULL) OR "
    "(state IN ('detached', 'verified') AND lookup_mode = 'timed' AND lookup_digest IS NULL "
    "AND lease_expires_at IS NULL AND revoked_at IS NULL) OR "
    "(state = 'revoked' AND lookup_mode = 'timed' AND lookup_digest IS NULL AND lease_expires_at IS NULL "
    "AND revoked_at IS NOT NULL)"
)


def upgrade() -> None:
    with op.batch_alter_table(_TABLE) as batch:
        batch.add_column(sa.Column('lookup_mode', sa.String(16), server_default='timed', nullable=False))
        batch.drop_constraint(_CHECK, type_='check')
        batch.create_check_constraint(_CHECK, _NEW)


def downgrade() -> None:
    rows = op.get_bind().execute(sa.text(
        "SELECT 1 FROM mobile_phone_credentials WHERE lookup_mode = 'no_otp_launch' LIMIT 1"
    ))
    if rows.first() is not None:
        raise RuntimeError('Refusing downgrade while Profile A lookups are retained')
    with op.batch_alter_table(_TABLE) as batch:
        batch.drop_constraint(_CHECK, type_='check')
        batch.create_check_constraint(_CHECK, _OLD)
        batch.drop_column('lookup_mode')
