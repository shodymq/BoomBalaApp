"""Add immutable manager-recorded birthday payment facts."""

from alembic import op
import sqlalchemy as sa


revision = '20261027_0053'
down_revision = '20261027_0052'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'birthday_payment_facts',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('birthday_request_id', sa.String(length=32), nullable=False),
        sa.Column('amount_kzt', sa.Integer(), nullable=False),
        sa.Column('method', sa.String(length=32), nullable=False),
        sa.Column('received_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('recorded_by_admin_id', sa.String(length=32), nullable=False),
        sa.Column('source', sa.String(length=32), nullable=False),
        sa.Column('idempotency_key', sa.String(length=128), nullable=False),
        sa.Column('request_hash', sa.String(length=64), nullable=False),
        sa.Column('note', sa.Text(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.ForeignKeyConstraint(['birthday_request_id'], ['birthday_requests.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['recorded_by_admin_id'], ['admin_users.id'], ondelete='RESTRICT'),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint(
            'recorded_by_admin_id', 'idempotency_key',
            name='uq_birthday_payment_facts_admin_idempotency',
        ),
        sa.CheckConstraint('amount_kzt > 0', name='ck_birthday_payment_facts_amount_positive'),
        sa.CheckConstraint(
            "method IN ('cash', 'card_terminal', 'bank_transfer', 'other_manual')",
            name='ck_birthday_payment_facts_method',
        ),
    )
    op.create_index(
        'ix_birthday_payment_facts_request_id',
        'birthday_payment_facts',
        ['birthday_request_id'],
    )
    op.execute(
        """
        CREATE OR REPLACE FUNCTION bb_reject_birthday_payment_fact_mutation()
        RETURNS trigger AS $$
        BEGIN
            RAISE EXCEPTION 'birthday_payment_facts are append-only';
        END;
        $$ LANGUAGE plpgsql
        """
    )
    op.execute(
        """
        CREATE TRIGGER birthday_payment_facts_immutable
        BEFORE UPDATE OR DELETE ON birthday_payment_facts
        FOR EACH ROW EXECUTE FUNCTION bb_reject_birthday_payment_fact_mutation()
        """
    )


def downgrade() -> None:
    op.execute('DROP TRIGGER IF EXISTS birthday_payment_facts_immutable ON birthday_payment_facts')
    op.execute('DROP FUNCTION IF EXISTS bb_reject_birthday_payment_fact_mutation()')
    op.drop_index('ix_birthday_payment_facts_request_id', table_name='birthday_payment_facts')
    op.drop_table('birthday_payment_facts')
