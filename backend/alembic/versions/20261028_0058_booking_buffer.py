"""Per-branch booking buffer. A room stays occupied for the booking plus `booking_buffer_minutes` after it ends.

Adjacent bookings are allowed when the gap is at least the buffer. The exclusion constraint now covers the
occupied range [starts_at, ends_at + buffer). Existing rows are backfilled with the branch buffer (0 by default).
"""

from alembic import op
import sqlalchemy as sa


revision = '20261028_0058'
down_revision = '20261028_0057'
branch_labels = None
depends_on = None

CONSTRAINT = 'ex_birthday_reservations_room_overlap'


def upgrade() -> None:
    op.add_column(
        'branches',
        sa.Column('booking_buffer_minutes', sa.Integer(), nullable=False, server_default='0'),
    )
    op.create_check_constraint(
        'ck_branches_booking_buffer_minutes',
        'branches',
        'booking_buffer_minutes >= 0 AND booking_buffer_minutes <= 240',
    )
    op.add_column('birthday_slot_reservations', sa.Column('occupied_ends_at', sa.DateTime(timezone=True), nullable=True))
    op.execute(
        """
        UPDATE birthday_slot_reservations AS r
        SET occupied_ends_at = r.ends_at + make_interval(mins => b.booking_buffer_minutes)
        FROM branches AS b
        WHERE b.id = r.branch_id
        """
    )
    op.alter_column('birthday_slot_reservations', 'occupied_ends_at', nullable=False)
    op.create_check_constraint(
        'ck_birthday_reservation_occupied_order',
        'birthday_slot_reservations',
        '(occupied_ends_at >= ends_at)',
    )
    op.execute(f'ALTER TABLE birthday_slot_reservations DROP CONSTRAINT IF EXISTS {CONSTRAINT}')
    op.execute(
        f"""
        ALTER TABLE birthday_slot_reservations
        ADD CONSTRAINT {CONSTRAINT}
        EXCLUDE USING gist (
            room_id WITH =,
            tstzrange(starts_at, occupied_ends_at, '[)') WITH &&
        )
        WHERE (released_at IS NULL)
        """
    )


def downgrade() -> None:
    op.execute(f'ALTER TABLE birthday_slot_reservations DROP CONSTRAINT IF EXISTS {CONSTRAINT}')
    op.execute(
        f"""
        ALTER TABLE birthday_slot_reservations
        ADD CONSTRAINT {CONSTRAINT}
        EXCLUDE USING gist (
            room_id WITH =,
            tstzrange(starts_at, ends_at, '[)') WITH &&
        )
        WHERE (released_at IS NULL)
        """
    )
    op.drop_constraint('ck_birthday_reservation_occupied_order', 'birthday_slot_reservations', type_='check')
    op.drop_column('birthday_slot_reservations', 'occupied_ends_at')
    op.drop_constraint('ck_branches_booking_buffer_minutes', 'branches', type_='check')
    op.drop_column('branches', 'booking_buffer_minutes')
