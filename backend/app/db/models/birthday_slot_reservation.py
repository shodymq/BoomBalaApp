from datetime import date, datetime
from uuid import uuid4

from sqlalchemy import (
    CheckConstraint,
    Date,
    DateTime,
    ForeignKey,
    Integer,
    String,
    Text,
    Index,
    func,
    text,
)
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class BirthdaySlotReservation(Base):
    """The single occupancy authority for confirmed bookings and manual blocks."""

    __tablename__ = 'birthday_slot_reservations'
    __table_args__ = (
        Index(
            'birthday_reservations_active_request_idx',
            'birthday_request_id',
            unique=True,
            postgresql_where=text('released_at IS NULL AND birthday_request_id IS NOT NULL'),
            sqlite_where=text('released_at IS NULL AND birthday_request_id IS NOT NULL'),
        ),
        # Room overlap is enforced by ex_birthday_reservations_room_overlap (GiST exclusion, migration 20261028_0056).
        CheckConstraint('(ends_at > starts_at)', name='ck_birthday_reservation_interval_order'),
        CheckConstraint('(occupied_ends_at >= ends_at)', name='ck_birthday_reservation_occupied_order'),
        CheckConstraint("kind IN ('booking', 'block')", name='ck_birthday_reservation_kind'),
        CheckConstraint(
            "kind = 'block' OR (package_id IS NOT NULL AND price_kzt IS NOT NULL AND price_source IS NOT NULL)",
            name='ck_birthday_reservation_booking_fields',
        ),
        CheckConstraint(
            "kind = 'booking' OR (birthday_request_id IS NULL AND package_id IS NULL AND price_kzt IS NULL AND price_source IS NULL)",
            name='ck_birthday_reservation_block_fields',
        ),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    kind: Mapped[str] = mapped_column(String(16), nullable=False)
    branch_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('branches.id', ondelete='RESTRICT'), index=True
    )
    booking_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    room_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('birthday_booking_rooms.id', ondelete='RESTRICT'), nullable=False
    )
    # Set for catalog-slot bookings; null for free-time bookings, whose occupancy is the interval below.
    slot_id: Mapped[str | None] = mapped_column(
        String(32), ForeignKey('birthday_booking_slots.id', ondelete='RESTRICT'), nullable=True
    )
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    # ends_at plus the branch buffer: the room is occupied until here (exclusion constraint range).
    occupied_ends_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    birthday_request_id: Mapped[str | None] = mapped_column(
        String(32), ForeignKey('birthday_requests.id', ondelete='RESTRICT'), nullable=True
    )
    package_id: Mapped[str | None] = mapped_column(
        String(32), ForeignKey('birthday_packages.id', ondelete='RESTRICT'), nullable=True
    )
    price_kzt: Mapped[int | None] = mapped_column(Integer, nullable=True)
    price_source: Mapped[str | None] = mapped_column(String(32), nullable=True)
    note: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_by_admin_id: Mapped[str | None] = mapped_column(
        String(32), ForeignKey('admin_users.id', ondelete='SET NULL'), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    released_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    released_by_admin_id: Mapped[str | None] = mapped_column(
        String(32), ForeignKey('admin_users.id', ondelete='SET NULL'), nullable=True
    )
    release_reason: Mapped[str | None] = mapped_column(String(300), nullable=True)

