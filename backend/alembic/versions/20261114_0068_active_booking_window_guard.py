"""Guard active birthday booking intervals at the database boundary."""

from alembic import op


revision = '20261114_0068'
down_revision = '20261113_0067'
branch_labels = None
depends_on = None

CONSTRAINT = 'ck_birthday_active_booking_window'


def upgrade() -> None:
    op.execute(
        f"""
        ALTER TABLE birthday_slot_reservations
        ADD CONSTRAINT {CONSTRAINT}
        CHECK (
            released_at IS NOT NULL
            OR kind <> 'booking'
            OR (
                date_trunc(
                    'hour', starts_at AT TIME ZONE 'Asia/Almaty'
                ) = starts_at AT TIME ZONE 'Asia/Almaty'
                AND ends_at = starts_at + interval '4 hours'
                AND occupied_ends_at = ends_at
            )
        ) NOT VALID
        """
    )


def downgrade() -> None:
    op.drop_constraint(CONSTRAINT, 'birthday_slot_reservations', type_='check')
