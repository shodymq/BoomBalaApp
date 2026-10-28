"""Audit manager-recorded birthday payment facts."""

from alembic import op
import sqlalchemy as sa


revision = '20261028_0061'
down_revision = '20261028_0060'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'birthday_payment_audit',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('birthday_payment_fact_id', sa.String(length=32), nullable=False),
        sa.Column('birthday_request_id', sa.String(length=32), nullable=False),
        sa.Column('branch_id', sa.String(length=32), nullable=False),
        sa.Column('admin_user_id', sa.String(length=32), nullable=False),
        sa.Column('action', sa.String(length=32), nullable=False),
        sa.Column('idempotency_key', sa.String(length=128), nullable=False),
        sa.Column('after_json', sa.JSON(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.ForeignKeyConstraint(['birthday_payment_fact_id'], ['birthday_payment_facts.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['birthday_request_id'], ['birthday_requests.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['branch_id'], ['branches.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['admin_user_id'], ['admin_users.id'], ondelete='RESTRICT'),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint('birthday_payment_fact_id', 'action', name='uq_birthday_payment_audit_fact_action'),
    )
    op.create_index('ix_birthday_payment_audit_fact_id', 'birthday_payment_audit', ['birthday_payment_fact_id'])
    op.create_index('ix_birthday_payment_audit_request_id', 'birthday_payment_audit', ['birthday_request_id'])
    op.create_index('ix_birthday_payment_audit_branch_id', 'birthday_payment_audit', ['branch_id'])


def downgrade() -> None:
    op.drop_index('ix_birthday_payment_audit_branch_id', table_name='birthday_payment_audit')
    op.drop_index('ix_birthday_payment_audit_request_id', table_name='birthday_payment_audit')
    op.drop_index('ix_birthday_payment_audit_fact_id', table_name='birthday_payment_audit')
    op.drop_table('birthday_payment_audit')
