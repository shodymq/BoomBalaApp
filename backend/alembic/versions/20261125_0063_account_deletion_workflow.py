"""Account deletion workflow: scheduled requests and the public web queue."""

from alembic import op
import sqlalchemy as sa


revision = '20261125_0063'
down_revision = '20261124_0062'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column('mobile_users', sa.Column('deletion_requested_at', sa.DateTime(timezone=True), nullable=True))
    op.add_column('mobile_users', sa.Column('deletion_channel', sa.String(length=64), nullable=True))
    op.create_table(
        'account_deletion_requests',
        sa.Column('id', sa.String(length=32), primary_key=True),
        # Contact the requester gave on the public web form. Personal data:
        # cleared (set to the redaction marker) when the request is closed.
        sa.Column('contact', sa.String(length=255), nullable=False),
        sa.Column('note', sa.String(length=1000), nullable=True),
        sa.Column('status', sa.String(length=24), nullable=False, server_default='received'),
        sa.Column('mobile_user_id', sa.String(length=32), nullable=True),
        sa.Column('operator', sa.String(length=64), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column('closed_at', sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index('ix_account_deletion_requests_status', 'account_deletion_requests', ['status'])


def downgrade() -> None:
    op.drop_index('ix_account_deletion_requests_status', table_name='account_deletion_requests')
    op.drop_table('account_deletion_requests')
    op.drop_column('mobile_users', 'deletion_channel')
    op.drop_column('mobile_users', 'deletion_requested_at')
