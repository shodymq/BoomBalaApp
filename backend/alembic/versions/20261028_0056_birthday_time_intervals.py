"""Store birthday reservations as real time intervals and forbid overlaps per room.

Existing rows are backfilled from their confirmed slot catalog in Asia/Almaty
time. If any active rows already overlap, the migration stops and nothing is
changed: those rows need manual reconciliation (scripts/reconcile_birthday_overlaps.sql).
"""

from alembic import op
import sqlalchemy as sa


revision = '20261028_0056'
down_revision = '20261027_0055'
branch_labels = None
depends_on = None

CONSTRAINT = 'ex_birthday_reservations_room_overlap'


def upgrade() -> None:
    op.execute('CREATE EXTENSION IF NOT EXISTS btree_gist')
    op.add_column('birthday_slot_reservations', sa.Column('starts_at', sa.DateTime(timezone=True), nullable=True))
    op.add_column('birthday_slot_reservations', sa.Column('ends_at', sa.DateTime(timezone=True), nullable=True))
    op.execute(
        """
        UPDATE birthday_slot_reservations AS r
        SET starts_at = (r.booking_date + s.starts_at) AT TIME ZONE 'Asia/Almaty',
            ends_at = (
                CASE WHEN s.ends_at > s.starts_at THEN r.booking_date ELSE r.booking_date + 1 END
                + s.ends_at
            ) AT TIME ZONE 'Asia/Almaty'
        FROM birthday_booking_slots AS s
        WHERE s.id = r.slot_id
        """
    )
    op.execute(
        """
        DO $$
        DECLARE overlap_count integer;
        BEGIN
            SELECT count(*) INTO overlap_count
            FROM birthday_slot_reservations a
            JOIN birthday_slot_reservations b
              ON a.room_id = b.room_id AND a.id < b.id
             AND a.released_at IS NULL AND b.released_at IS NULL
             AND tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(b.starts_at, b.ends_at, '[)');
            IF overlap_count > 0 THEN
                RAISE EXCEPTION 'birthday reservations overlap; reconcile before migrating';
            END IF;
        END $$;
        """
    )
    op.alter_column('birthday_slot_reservations', 'starts_at', nullable=False)
    op.alter_column('birthday_slot_reservations', 'ends_at', nullable=False)
    # Time-based bookings have no catalog slot; occupancy is the interval. The fixed-cell index is replaced by the
    # exclusion constraint below, which also covers rows without a slot.
    op.drop_index('birthday_reservations_active_cell_idx', table_name='birthday_slot_reservations')
    op.alter_column('birthday_slot_reservations', 'slot_id', nullable=True)
    op.create_check_constraint(
        'ck_birthday_reservation_interval_order',
        'birthday_slot_reservations',
        '(ends_at > starts_at)',
    )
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


def downgrade() -> None:
    # Fails loudly if time-based rows without a slot exist: they cannot be expressed in the old schema.
    op.alter_column('birthday_slot_reservations', 'slot_id', nullable=False)
    op.create_index(
        'birthday_reservations_active_cell_idx',
        'birthday_slot_reservations',
        ['branch_id', 'booking_date', 'room_id', 'slot_id'],
        unique=True,
        postgresql_where=sa.text('released_at IS NULL'),
    )
    op.execute(f'ALTER TABLE birthday_slot_reservations DROP CONSTRAINT IF EXISTS {CONSTRAINT}')
    op.drop_constraint('ck_birthday_reservation_interval_order', 'birthday_slot_reservations', type_='check')
    op.drop_column('birthday_slot_reservations', 'ends_at')
    op.drop_column('birthday_slot_reservations', 'starts_at')
