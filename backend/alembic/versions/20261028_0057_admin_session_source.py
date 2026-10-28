"""Mark CRM bridge sessions so they can be limited and revoked separately from login sessions."""

from alembic import op
import sqlalchemy as sa


revision = '20261028_0057'
down_revision = '20261028_0056'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        'admin_sessions',
        sa.Column('source', sa.String(length=16), nullable=False, server_default='login'),
    )
    op.create_check_constraint(
        'ck_admin_sessions_source',
        'admin_sessions',
        "source IN ('login', 'crm_bridge')",
    )
    op.create_index('ix_admin_sessions_source_user', 'admin_sessions', ['admin_user_id', 'source'])


def downgrade() -> None:
    op.drop_index('ix_admin_sessions_source_user', table_name='admin_sessions')
    op.drop_constraint('ck_admin_sessions_source', 'admin_sessions', type_='check')
    op.drop_column('admin_sessions', 'source')
