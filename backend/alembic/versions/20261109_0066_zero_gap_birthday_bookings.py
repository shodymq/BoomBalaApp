"""Use half-open four-hour event intervals for room overlap protection."""

from alembic import op


revision = '20261109_0066'
down_revision = '20261102_0065'
branch_labels = None
depends_on = None

CONSTRAINT = 'ex_birthday_reservations_room_overlap'


def upgrade() -> None:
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


def downgrade() -> None:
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
             AND tstzrange(a.starts_at, a.occupied_ends_at, '[)')
                 && tstzrange(b.starts_at, b.occupied_ends_at, '[)');
            IF overlap_count > 0 THEN
                RAISE EXCEPTION 'cannot restore the old buffer constraint while occupied intervals overlap';
            END IF;
        END $$;
        """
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
