"""Transactional outbox for delivering mobile leads to the employee CRM."""

from alembic import op
import sqlalchemy as sa


revision = '20261206_0064'
down_revision = '20261125_0063'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'lead_delivery_outbox',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('lead_type', sa.String(length=16), nullable=False),
        sa.Column('lead_id', sa.String(length=32), nullable=False),
        sa.Column('event', sa.String(length=16), nullable=False),
        sa.Column('dedup_key', sa.String(length=80), nullable=False),
        sa.Column('payload', sa.JSON(), nullable=False),
        sa.Column('status', sa.String(length=16), nullable=False),
        sa.Column('attempts', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('next_attempt_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column('locked_until', sa.DateTime(timezone=True), nullable=True),
        sa.Column('last_error', sa.Text(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column('delivered_at', sa.DateTime(timezone=True), nullable=True),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint('dedup_key', name='uq_lead_delivery_outbox_dedup_key'),
    )
    op.create_index('ix_lead_delivery_outbox_lead_id', 'lead_delivery_outbox', ['lead_id'])
    op.create_index('ix_lead_delivery_outbox_status', 'lead_delivery_outbox', ['status'])


def downgrade() -> None:
    op.drop_index('ix_lead_delivery_outbox_status', table_name='lead_delivery_outbox')
    op.drop_index('ix_lead_delivery_outbox_lead_id', table_name='lead_delivery_outbox')
    op.drop_table('lead_delivery_outbox')
