"""Add immutable CRM request audit events."""

from alembic import op
import sqlalchemy as sa


revision = '20261031_0064'
down_revision = '20261031_0063'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'birthday_request_audit',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('birthday_request_id', sa.String(length=32), nullable=False),
        sa.Column('branch_id', sa.String(length=32), nullable=False),
        sa.Column('admin_user_id', sa.String(length=32), nullable=False),
        sa.Column('action', sa.String(length=32), nullable=False),
        sa.Column('before_json', sa.JSON(), nullable=True),
        sa.Column('after_json', sa.JSON(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.ForeignKeyConstraint(['birthday_request_id'], ['birthday_requests.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['branch_id'], ['branches.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['admin_user_id'], ['admin_users.id'], ondelete='RESTRICT'),
        sa.PrimaryKeyConstraint('id'),
    )
    op.create_index(
        'ix_birthday_request_audit_request_id',
        'birthday_request_audit',
        ['birthday_request_id'],
    )
    op.create_index(
        'ix_birthday_request_audit_branch_id',
        'birthday_request_audit',
        ['branch_id'],
    )
    op.execute(
        """
        CREATE OR REPLACE FUNCTION bb_reject_birthday_request_audit_mutation()
        RETURNS trigger AS $$
        BEGIN
            RAISE EXCEPTION 'birthday_request_audit is append-only';
        END;
        $$ LANGUAGE plpgsql
        """
    )
    op.execute(
        """
        CREATE TRIGGER birthday_request_audit_immutable
        BEFORE UPDATE OR DELETE ON birthday_request_audit
        FOR EACH ROW EXECUTE FUNCTION bb_reject_birthday_request_audit_mutation()
        """
    )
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
                EXECUTE format('GRANT %s ON TABLE %I.birthday_request_audit TO %I',
                    grant_row.privilege_type, current_schema(), grant_row.grantee);
            END LOOP;
        END $$
    """)


def downgrade() -> None:
    op.drop_table('birthday_request_audit')
    op.execute('DROP FUNCTION IF EXISTS bb_reject_birthday_request_audit_mutation()')
