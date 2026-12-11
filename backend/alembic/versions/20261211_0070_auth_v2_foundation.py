"""Add dormant Auth V2 credential storage without rewriting legacy accounts."""
from alembic import op
import sqlalchemy as sa

revision = '20261211_0070'
down_revision = '20261208_0069'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'mobile_phone_credentials',
        sa.Column('user_id', sa.String(32), sa.ForeignKey('mobile_users.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('state', sa.String(16), nullable=False),
        sa.Column('generation', sa.BigInteger(), nullable=False),
        sa.Column('key_version', sa.Integer(), nullable=False),
        sa.Column('lookup_digest', sa.String(64)),
        sa.Column('handle_digest', sa.String(64)),
        sa.Column('lease_expires_at', sa.DateTime(timezone=True)),
        sa.Column('revoked_at', sa.DateTime(timezone=True)),
        sa.Column('password_hash', sa.String(255), nullable=False),
        sa.CheckConstraint('generation >= 1 AND key_version >= 1', name='ck_v2_credential_version'),
        sa.CheckConstraint(
            "(state = 'unverified' AND lookup_digest IS NOT NULL AND lease_expires_at IS NOT NULL "
            "AND handle_digest IS NOT NULL AND revoked_at IS NULL) OR "
            "(state IN ('detached', 'verified') AND lookup_digest IS NULL AND lease_expires_at IS NULL "
            "AND revoked_at IS NULL) OR "
            "(state = 'revoked' AND lookup_digest IS NULL AND lease_expires_at IS NULL AND revoked_at IS NOT NULL)",
            name='ck_v2_credential_state',
        ),
    )
    active = sa.text("state = 'unverified'")
    op.create_index('uq_v2_active_lookup', 'mobile_phone_credentials', ['key_version', 'lookup_digest'],
                    unique=True, postgresql_where=active, sqlite_where=active)
    op.create_index('uq_v2_handle', 'mobile_phone_credentials', ['key_version', 'handle_digest'], unique=True)
    op.create_table(
        'mobile_recovery_codes',
        sa.Column('digest', sa.String(64), primary_key=True),
        sa.Column('user_id', sa.String(32), sa.ForeignKey('mobile_phone_credentials.user_id', ondelete='CASCADE'), nullable=False),
        sa.Column('generation', sa.BigInteger(), nullable=False),
        sa.Column('key_version', sa.Integer(), nullable=False),
        sa.Column('issued_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('consumed_at', sa.DateTime(timezone=True)),
        sa.CheckConstraint('generation >= 1 AND key_version >= 1', name='ck_v2_recovery_version'),
    )
    op.create_index('ix_v2_recovery_user', 'mobile_recovery_codes', ['user_id'])
    op.create_table(
        'mobile_password_reauth_proofs',
        sa.Column('digest', sa.String(64), primary_key=True),
        sa.Column('user_id', sa.String(32), sa.ForeignKey('mobile_phone_credentials.user_id', ondelete='CASCADE'), nullable=False),
        sa.Column('session_id', sa.String(32), sa.ForeignKey('mobile_sessions.id', ondelete='CASCADE'), nullable=False),
        sa.Column('purpose', sa.String(32), nullable=False),
        sa.Column('generation', sa.BigInteger(), nullable=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('consumed_at', sa.DateTime(timezone=True)),
        sa.CheckConstraint('generation >= 1', name='ck_v2_proof_generation'),
    )
    op.create_index('ix_v2_proof_user', 'mobile_password_reauth_proofs', ['user_id'])
    op.create_index('ix_v2_proof_expires', 'mobile_password_reauth_proofs', ['expires_at'])


def downgrade() -> None:
    # Data-bearing downgrades are deliberately refused. Roll back the binary,
    # not credentials. This downgrade is only for an unused schema.
    conn = op.get_bind()
    if conn.execute(sa.text('SELECT 1 FROM mobile_phone_credentials LIMIT 1')).first() is not None:
        raise RuntimeError('Refusing Auth V2 downgrade with retained credentials')
    op.drop_table('mobile_password_reauth_proofs')
    op.drop_table('mobile_recovery_codes')
    op.drop_table('mobile_phone_credentials')
