from datetime import date, datetime
from uuid import uuid4

from sqlalchemy import CheckConstraint, Date, DateTime, ForeignKey, Integer, String, UniqueConstraint, func
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class BirthdayBooking(Base):
    """A confirmed birthday room/slot reservation.

    The presence of a row is the occupancy authority. Lead/CRM status is not
    used for availability decisions.
    """

    __tablename__ = 'birthday_bookings'
    __table_args__ = (
        UniqueConstraint(
            'branch_id', 'booking_date', 'room_id', 'slot_code',
            name='uq_birthday_bookings_branch_date_room_slot',
        ),
        UniqueConstraint(
            'birthday_request_id',
            name='uq_birthday_bookings_request',
        ),
        CheckConstraint('room_id BETWEEN 1 AND 4', name='ck_birthday_bookings_room_range'),
        CheckConstraint(
            "slot_code IN ('10_14', '14_18', '18_22')",
            name='ck_birthday_bookings_slot_code',
        ),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    birthday_request_id: Mapped[str] = mapped_column(
        String(32),
        ForeignKey('birthday_requests.id', ondelete='CASCADE'),
        nullable=False,
        index=True,
    )
    branch_id: Mapped[str] = mapped_column(
        String(32),
        ForeignKey('branches.id', ondelete='RESTRICT'),
        nullable=False,
        index=True,
    )
    booking_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    room_id: Mapped[int] = mapped_column(Integer, nullable=False)
    slot_code: Mapped[str] = mapped_column(String(16), nullable=False)
    confirmed_by_admin_id: Mapped[str | None] = mapped_column(
        String(32), ForeignKey('admin_users.id', ondelete='SET NULL'), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )


class BirthdaySlotBlock(Base):
    """An explicit administrator block independent from a confirmed booking."""

    __tablename__ = 'birthday_slot_blocks'
    __table_args__ = (
        UniqueConstraint(
            'branch_id', 'booking_date', 'room_id', 'slot_code',
            name='uq_birthday_slot_blocks_branch_date_room_slot',
        ),
        CheckConstraint('room_id BETWEEN 1 AND 4', name='ck_birthday_slot_blocks_room_range'),
        CheckConstraint(
            "slot_code IN ('10_14', '14_18', '18_22')",
            name='ck_birthday_slot_blocks_slot_code',
        ),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    branch_id: Mapped[str] = mapped_column(
        String(32),
        ForeignKey('branches.id', ondelete='RESTRICT'),
        nullable=False,
        index=True,
    )
    booking_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    room_id: Mapped[int] = mapped_column(Integer, nullable=False)
    slot_code: Mapped[str] = mapped_column(String(16), nullable=False)
    reason: Mapped[str] = mapped_column(String(255), nullable=False)
    blocked_by_admin_id: Mapped[str | None] = mapped_column(
        String(32), ForeignKey('admin_users.id', ondelete='SET NULL'), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
