"""Require four-hour bookings, whole-hour starts, and no room buffer.

The migration preserves every start time. It stops before changing data if the
four-hour windows would overlap in a room.
"""

from alembic import op


revision = '20261113_0067'
down_revision = '20261109_0066'
branch_labels = None
depends_on = None

CONSTRAINT = 'ex_birthday_reservations_room_overlap'
BUFFER_CONSTRAINT = 'ck_branches_booking_buffer_minutes'


def upgrade() -> None:
    op.execute(
        """
        DO $$
        BEGIN
            IF EXISTS (
                WITH candidate_reservations AS (
                    SELECT id, room_id, starts_at,
                           CASE WHEN kind = 'booking'
                                THEN starts_at + interval '4 hours'
                                ELSE ends_at
                           END AS candidate_end
                    FROM birthday_slot_reservations
                    WHERE released_at IS NULL
                )
                SELECT 1
                FROM candidate_reservations AS a
                JOIN candidate_reservations AS b
                  ON b.room_id = a.room_id
                 AND b.id > a.id
                WHERE tstzrange(a.starts_at, a.candidate_end, '[)')
                      && tstzrange(b.starts_at, b.candidate_end, '[)')
            ) THEN
                RAISE EXCEPTION 'updated birthday reservations overlap; reconcile before migration';
            END IF;
        END $$;
        """
    )

    # Drop and recreate around the set-based update so the existing buffered
    # ranges cannot cause a transient conflict while rows are being shortened.
    op.execute(f'ALTER TABLE birthday_slot_reservations DROP CONSTRAINT IF EXISTS {CONSTRAINT}')
    op.drop_constraint(BUFFER_CONSTRAINT, 'branches', type_='check')
    op.execute('UPDATE branches SET booking_buffer_minutes = 0')
    op.create_check_constraint(BUFFER_CONSTRAINT, 'branches', 'booking_buffer_minutes = 0')
    op.execute(
        """
        UPDATE birthday_slot_reservations
        SET ends_at = starts_at + interval '4 hours',
            occupied_ends_at = starts_at + interval '4 hours'
        WHERE released_at IS NULL AND kind = 'booking'
        """
    )
    op.execute(
        """
        UPDATE birthday_slot_reservations
        SET occupied_ends_at = ends_at
        WHERE released_at IS NULL AND kind = 'block'
        """
    )
    op.execute(
        """
        UPDATE birthday_slot_reservations
        SET occupied_ends_at = ends_at
        WHERE released_at IS NOT NULL
        """
    )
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
    # Keep the zero-buffer data in place on downgrade. The prior API rejects a
    # zero buffer, which fails closed until the operator chooses a compatible
    # application version and data policy.
    op.drop_constraint(BUFFER_CONSTRAINT, 'branches', type_='check')
    op.create_check_constraint(
        BUFFER_CONSTRAINT,
        'branches',
        'booking_buffer_minutes >= 0 AND booking_buffer_minutes <= 240',
    )
