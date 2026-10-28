"""Add the branch-scoped canonical birthday availability schema.

This migration creates empty catalog/reservation tables. It does not seed
branches, rooms, slots or prices; production mapping is a separate approved
cutover step.
"""

from alembic import op
import sqlalchemy as sa


revision = '20261026_0050'
down_revision = '20261003_0049'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        'birthday_booking_rooms',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('branch_id', sa.String(length=32), nullable=False),
        sa.Column('name', sa.String(length=120), nullable=False),
        sa.Column('display_order', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('is_active', sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.ForeignKeyConstraint(['branch_id'], ['branches.id'], ondelete='RESTRICT'),
        sa.PrimaryKeyConstraint('id'),
    )
    op.create_index(
        'ix_birthday_booking_rooms_branch_id',
        'birthday_booking_rooms',
        ['branch_id'],
    )
    op.create_index(
        'ix_birthday_booking_rooms_is_active',
        'birthday_booking_rooms',
        ['is_active'],
    )

    op.create_table(
        'birthday_booking_slots',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('code', sa.String(length=32), nullable=False),
        sa.Column('starts_at', sa.Time(), nullable=False),
        sa.Column('ends_at', sa.Time(), nullable=False),
        sa.Column('is_active', sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.CheckConstraint('ends_at > starts_at', name='ck_birthday_booking_slots_time_order'),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint('code', name='uq_birthday_booking_slots_code'),
    )
    op.create_index(
        'ix_birthday_booking_slots_is_active',
        'birthday_booking_slots',
        ['is_active'],
    )

    op.create_table(
        'birthday_slot_reservations',
        sa.Column('id', sa.String(length=32), nullable=False),
        sa.Column('kind', sa.String(length=16), nullable=False),
        sa.Column('branch_id', sa.String(length=32), nullable=False),
        sa.Column('booking_date', sa.Date(), nullable=False),
        sa.Column('room_id', sa.String(length=32), nullable=False),
        sa.Column('slot_id', sa.String(length=32), nullable=False),
        sa.Column('birthday_request_id', sa.String(length=32), nullable=True),
        sa.Column('package_id', sa.String(length=32), nullable=True),
        sa.Column('price_kzt', sa.Integer(), nullable=True),
        sa.Column('price_source', sa.String(length=32), nullable=True),
        sa.Column('note', sa.Text(), nullable=True),
        sa.Column('created_by_admin_id', sa.String(length=32), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False),
        sa.Column('released_at', sa.DateTime(timezone=True), nullable=True),
        sa.Column('released_by_admin_id', sa.String(length=32), nullable=True),
        sa.Column('release_reason', sa.String(length=300), nullable=True),
        sa.CheckConstraint("kind IN ('booking', 'block')", name='ck_birthday_reservation_kind'),
        sa.CheckConstraint(
            "kind = 'block' OR (package_id IS NOT NULL AND price_kzt IS NOT NULL AND price_source IS NOT NULL)",
            name='ck_birthday_reservation_booking_fields',
        ),
        sa.CheckConstraint(
            "kind = 'booking' OR (birthday_request_id IS NULL AND package_id IS NULL AND price_kzt IS NULL AND price_source IS NULL)",
            name='ck_birthday_reservation_block_fields',
        ),
        sa.ForeignKeyConstraint(['branch_id'], ['branches.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['room_id'], ['birthday_booking_rooms.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['slot_id'], ['birthday_booking_slots.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['birthday_request_id'], ['birthday_requests.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['package_id'], ['birthday_packages.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['created_by_admin_id'], ['admin_users.id'], ondelete='SET NULL'),
        sa.ForeignKeyConstraint(['released_by_admin_id'], ['admin_users.id'], ondelete='SET NULL'),
        sa.PrimaryKeyConstraint('id'),
    )
    op.create_index(
        'ix_birthday_slot_reservations_branch_id',
        'birthday_slot_reservations',
        ['branch_id'],
    )
    op.create_index(
        'ix_birthday_slot_reservations_booking_date',
        'birthday_slot_reservations',
        ['booking_date'],
    )
    op.create_index(
        'birthday_reservations_active_cell_idx',
        'birthday_slot_reservations',
        ['branch_id', 'booking_date', 'room_id', 'slot_id'],
        unique=True,
        postgresql_where=sa.text('released_at IS NULL'),
        sqlite_where=sa.text('released_at IS NULL'),
    )
    op.create_index(
        'birthday_reservations_active_request_idx',
        'birthday_slot_reservations',
        ['birthday_request_id'],
        unique=True,
        postgresql_where=sa.text('released_at IS NULL AND birthday_request_id IS NOT NULL'),
        sqlite_where=sa.text('released_at IS NULL AND birthday_request_id IS NOT NULL'),
    )


def downgrade() -> None:
    op.drop_index('birthday_reservations_active_request_idx', table_name='birthday_slot_reservations')
    op.drop_index('birthday_reservations_active_cell_idx', table_name='birthday_slot_reservations')
    op.drop_index('ix_birthday_slot_reservations_booking_date', table_name='birthday_slot_reservations')
    op.drop_index('ix_birthday_slot_reservations_branch_id', table_name='birthday_slot_reservations')
    op.drop_table('birthday_slot_reservations')
    op.drop_index('ix_birthday_booking_slots_is_active', table_name='birthday_booking_slots')
    op.drop_table('birthday_booking_slots')
    op.drop_index('ix_birthday_booking_rooms_is_active', table_name='birthday_booking_rooms')
    op.drop_index('ix_birthday_booking_rooms_branch_id', table_name='birthday_booking_rooms')
    op.drop_table('birthday_booking_rooms')
