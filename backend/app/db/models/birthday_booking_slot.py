from datetime import time
from uuid import uuid4

from sqlalchemy import Boolean, String, Time
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class BirthdayBookingSlot(Base):
    """Canonical time-slot catalog; IDs are data, never client-side constants."""

    __tablename__ = 'birthday_booking_slots'

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    code: Mapped[str] = mapped_column(String(32), unique=True)
    starts_at: Mapped[time] = mapped_column(Time, nullable=False)
    ends_at: Mapped[time] = mapped_column(Time, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, index=True)
