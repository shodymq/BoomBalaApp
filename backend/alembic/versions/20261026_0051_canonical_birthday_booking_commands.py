"""Add idempotency and audit records for the canonical birthday booking writer."""

from alembic import op
import sqlalchemy as sa


revision = '20261026_0051'
down_revision = '20261026_0050'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'birthday_booking_commands',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('admin_user_id', sa.String(length=32), nullable=False),
        sa.Column('operation', sa.String(length=16), nullable=False),
        sa.Column('idempotency_key', sa.String(length=128), nullable=False),
        sa.Column('request_hash', sa.String(length=64), nullable=False),
        sa.Column('status', sa.String(length=16), nullable=False),
        sa.Column('reservation_id', sa.String(length=32), nullable=True),
        sa.Column('error_code', sa.String(length=64), nullable=True),
        sa.Column('response_json', sa.JSON(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column('completed_at', sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(['admin_user_id'], ['admin_users.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['reservation_id'], ['birthday_slot_reservations.id'], ondelete='SET NULL'),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint(
            'admin_user_id', 'operation', 'idempotency_key',
            name='uq_birthday_booking_commands_actor_operation_key',
        ),
    )
    op.create_index(
        'ix_birthday_booking_commands_admin_user_id',
        'birthday_booking_commands',
        ['admin_user_id'],
    )

    op.create_table(
        'birthday_booking_audit',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('reservation_id', sa.String(length=32), nullable=False),
        sa.Column('branch_id', sa.String(length=32), nullable=False),
        sa.Column('admin_user_id', sa.String(length=32), nullable=False),
        sa.Column('action', sa.String(length=32), nullable=False),
        sa.Column('idempotency_key', sa.String(length=128), nullable=False),
        sa.Column('before_json', sa.JSON(), nullable=True),
        sa.Column('after_json', sa.JSON(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.ForeignKeyConstraint(['reservation_id'], ['birthday_slot_reservations.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['branch_id'], ['branches.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['admin_user_id'], ['admin_users.id'], ondelete='RESTRICT'),
        sa.PrimaryKeyConstraint('id'),
    )
    op.create_index(
        'ix_birthday_booking_audit_reservation_id',
        'birthday_booking_audit',
        ['reservation_id'],
    )
    op.create_index(
        'ix_birthday_booking_audit_branch_id',
        'birthday_booking_audit',
        ['branch_id'],
    )


def downgrade() -> None:
    op.drop_index('ix_birthday_booking_audit_branch_id', table_name='birthday_booking_audit')
    op.drop_index('ix_birthday_booking_audit_reservation_id', table_name='birthday_booking_audit')
    op.drop_table('birthday_booking_audit')
    op.drop_index('ix_birthday_booking_commands_admin_user_id', table_name='birthday_booking_commands')
    op.drop_table('birthday_booking_commands')
