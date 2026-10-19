"""Add atomic birthday room/slot bookings and administrator blocks."""

from alembic import op
import sqlalchemy as sa


revision = '20261019_0050'
down_revision = '20261003_0049'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'birthday_bookings',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('birthday_request_id', sa.String(length=32), nullable=False),
        sa.Column('branch_id', sa.String(length=32), nullable=False),
        sa.Column('booking_date', sa.Date(), nullable=False),
        sa.Column('room_id', sa.Integer(), nullable=False),
        sa.Column('slot_code', sa.String(length=16), nullable=False),
        sa.Column('confirmed_by_admin_id', sa.String(length=32), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.CheckConstraint('room_id BETWEEN 1 AND 4', name='ck_birthday_bookings_room_range'),
        sa.CheckConstraint(
            "slot_code IN ('10_14', '14_18', '18_22')",
            name='ck_birthday_bookings_slot_code',
        ),
        sa.ForeignKeyConstraint(['birthday_request_id'], ['birthday_requests.id'], ondelete='CASCADE'),
        sa.ForeignKeyConstraint(['branch_id'], ['branches.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['confirmed_by_admin_id'], ['admin_users.id'], ondelete='SET NULL'),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint('birthday_request_id', name='uq_birthday_bookings_request'),
        sa.UniqueConstraint(
            'branch_id', 'booking_date', 'room_id', 'slot_code',
            name='uq_birthday_bookings_branch_date_room_slot',
        ),
    )
    op.create_index('ix_birthday_bookings_branch_id', 'birthday_bookings', ['branch_id'])
    op.create_index('ix_birthday_bookings_booking_date', 'birthday_bookings', ['booking_date'])
    op.create_index('ix_birthday_bookings_birthday_request_id', 'birthday_bookings', ['birthday_request_id'])

    op.create_table(
        'birthday_slot_blocks',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('branch_id', sa.String(length=32), nullable=False),
        sa.Column('booking_date', sa.Date(), nullable=False),
        sa.Column('room_id', sa.Integer(), nullable=False),
        sa.Column('slot_code', sa.String(length=16), nullable=False),
        sa.Column('reason', sa.String(length=255), nullable=False),
        sa.Column('blocked_by_admin_id', sa.String(length=32), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.CheckConstraint('room_id BETWEEN 1 AND 4', name='ck_birthday_slot_blocks_room_range'),
        sa.CheckConstraint(
            "slot_code IN ('10_14', '14_18', '18_22')",
            name='ck_birthday_slot_blocks_slot_code',
        ),
        sa.ForeignKeyConstraint(['branch_id'], ['branches.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['blocked_by_admin_id'], ['admin_users.id'], ondelete='SET NULL'),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint(
            'branch_id', 'booking_date', 'room_id', 'slot_code',
            name='uq_birthday_slot_blocks_branch_date_room_slot',
        ),
    )
    op.create_index('ix_birthday_slot_blocks_branch_id', 'birthday_slot_blocks', ['branch_id'])
    op.create_index('ix_birthday_slot_blocks_booking_date', 'birthday_slot_blocks', ['booking_date'])


def downgrade() -> None:
    op.drop_index('ix_birthday_slot_blocks_booking_date', table_name='birthday_slot_blocks')
    op.drop_index('ix_birthday_slot_blocks_branch_id', table_name='birthday_slot_blocks')
    op.drop_table('birthday_slot_blocks')
    op.drop_index('ix_birthday_bookings_birthday_request_id', table_name='birthday_bookings')
    op.drop_index('ix_birthday_bookings_booking_date', table_name='birthday_bookings')
    op.drop_index('ix_birthday_bookings_branch_id', table_name='birthday_bookings')
    op.drop_table('birthday_bookings')
