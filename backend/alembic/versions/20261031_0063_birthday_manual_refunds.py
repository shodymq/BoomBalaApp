"""Add immutable manager-recorded birthday refund facts."""

from alembic import op
import sqlalchemy as sa


revision = '20261031_0063'
down_revision = '20261031_0062'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'birthday_refund_facts',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('birthday_request_id', sa.String(length=32), nullable=False),
        sa.Column('amount_kzt', sa.Integer(), nullable=False),
        sa.Column('method', sa.String(length=32), nullable=False),
        sa.Column('refunded_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('recorded_by_admin_id', sa.String(length=32), nullable=False),
        sa.Column('source', sa.String(length=32), nullable=False),
        sa.Column('idempotency_key', sa.String(length=128), nullable=False),
        sa.Column('request_hash', sa.String(length=64), nullable=False),
        sa.Column('reason', sa.String(length=300), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.ForeignKeyConstraint(['birthday_request_id'], ['birthday_requests.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['recorded_by_admin_id'], ['admin_users.id'], ondelete='RESTRICT'),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint(
            'recorded_by_admin_id', 'idempotency_key',
            name='uq_birthday_refund_facts_admin_idempotency',
        ),
        sa.CheckConstraint('length(trim(reason)) BETWEEN 1 AND 300', name='ck_birthday_refund_reason'),
        sa.CheckConstraint('amount_kzt > 0', name='ck_birthday_refund_facts_amount_positive'),
        sa.CheckConstraint(
            "method IN ('cash', 'card_terminal', 'bank_transfer', 'other_manual')",
            name='ck_birthday_refund_facts_method',
        ),
    )
    op.create_index(
        'ix_birthday_refund_facts_request_id',
        'birthday_refund_facts',
        ['birthday_request_id'],
    )
    op.execute(
        """
        CREATE OR REPLACE FUNCTION bb_reject_birthday_refund_fact_mutation()
        RETURNS trigger AS $$
        BEGIN
            RAISE EXCEPTION 'birthday_refund_facts are append-only';
        END;
        $$ LANGUAGE plpgsql
        """
    )
    op.execute(
        """
        CREATE TRIGGER birthday_refund_facts_immutable
        BEFORE UPDATE OR DELETE ON birthday_refund_facts
        FOR EACH ROW EXECUTE FUNCTION bb_reject_birthday_refund_fact_mutation()
        """
    )

    op.create_table(
        'birthday_refund_audit',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('birthday_refund_fact_id', sa.String(length=32), nullable=False),
        sa.Column('birthday_request_id', sa.String(length=32), nullable=False),
        sa.Column('branch_id', sa.String(length=32), nullable=False),
        sa.Column('admin_user_id', sa.String(length=32), nullable=False),
        sa.Column('action', sa.String(length=32), nullable=False),
        sa.Column('idempotency_key', sa.String(length=128), nullable=False),
        sa.Column('after_json', sa.JSON(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.ForeignKeyConstraint(['birthday_refund_fact_id'], ['birthday_refund_facts.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['birthday_request_id'], ['birthday_requests.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['branch_id'], ['branches.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['admin_user_id'], ['admin_users.id'], ondelete='RESTRICT'),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint('birthday_refund_fact_id', 'action', name='uq_birthday_refund_audit_fact_action'),
    )
    op.create_index('ix_birthday_refund_audit_fact_id', 'birthday_refund_audit', ['birthday_refund_fact_id'])
    op.create_index('ix_birthday_refund_audit_request_id', 'birthday_refund_audit', ['birthday_request_id'])
    op.create_index('ix_birthday_refund_audit_branch_id', 'birthday_refund_audit', ['branch_id'])

    op.execute("""
        CREATE TRIGGER birthday_refund_audit_immutable
        BEFORE UPDATE OR DELETE ON birthday_refund_audit
        FOR EACH ROW EXECUTE FUNCTION bb_reject_birthday_refund_fact_mutation()
    """)
    # Preserve deployment-specific application roles without assuming a role name.
    # Only read/append privileges are inherited from the payment tables to both new tables.
    op.execute("""
        DO $$ DECLARE grant_row record; BEGIN
            FOR grant_row IN
                SELECT DISTINCT grantee, privilege_type
                FROM information_schema.role_table_grants
                WHERE table_schema = current_schema()
                  AND table_name IN ('birthday_payment_facts', 'birthday_payment_audit')
                  AND privilege_type IN ('SELECT', 'INSERT')
                  AND grantee <> current_user AND grantee <> 'PUBLIC'
            LOOP
                EXECUTE format('GRANT %s ON TABLE %I.birthday_refund_facts, %I.birthday_refund_audit TO %I',
                    grant_row.privilege_type, current_schema(), current_schema(), grant_row.grantee);
            END LOOP;
        END $$
    """)


def downgrade() -> None:
    op.drop_table('birthday_refund_audit')
    op.execute('DROP TRIGGER IF EXISTS birthday_refund_facts_immutable ON birthday_refund_facts')
    op.execute('DROP FUNCTION IF EXISTS bb_reject_birthday_refund_fact_mutation()')
    op.drop_index('ix_birthday_refund_facts_request_id', table_name='birthday_refund_facts')
    op.drop_table('birthday_refund_facts')
