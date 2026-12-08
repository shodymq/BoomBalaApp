"""Linked sign-in identities: one account, several Google/Apple identities.

Additive: creates `mobile_user_identities` and backfills one row per existing
`mobile_users.clerk_user_id`. The column stays (read-compatible, primary
identity) so a rollback to the previous release keeps working.
"""

from uuid import uuid4

from alembic import op
import sqlalchemy as sa


revision = '20261208_0068'
down_revision = '20261208_0067'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'mobile_user_identities',
        sa.Column('id', sa.String(32), primary_key=True),
        sa.Column('mobile_user_id', sa.String(32), sa.ForeignKey('mobile_users.id', ondelete='CASCADE'), nullable=False),
        sa.Column('provider', sa.String(16), nullable=False),
        sa.Column('subject', sa.String(255), nullable=False),
        sa.Column('method', sa.String(16), nullable=False, server_default='unknown'),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.UniqueConstraint('provider', 'subject', name='uq_mobile_user_identities_provider_subject'),
    )
    op.create_index('ix_mobile_user_identities_mobile_user_id', 'mobile_user_identities', ['mobile_user_id'])
    bind = op.get_bind()
    rows = bind.execute(sa.text('SELECT id, clerk_user_id FROM mobile_users WHERE clerk_user_id IS NOT NULL')).all()
    table = sa.table(
        'mobile_user_identities',
        sa.column('id', sa.String), sa.column('mobile_user_id', sa.String),
        sa.column('provider', sa.String), sa.column('subject', sa.String), sa.column('method', sa.String),
    )
    if rows:
        op.bulk_insert(table, [
            {'id': uuid4().hex, 'mobile_user_id': uid, 'provider': 'clerk', 'subject': cid.strip(), 'method': 'unknown'}
            for uid, cid in rows
        ])


def downgrade() -> None:
    op.drop_index('ix_mobile_user_identities_mobile_user_id', table_name='mobile_user_identities')
    op.drop_table('mobile_user_identities')
