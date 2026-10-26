from datetime import datetime
from uuid import uuid4

from sqlalchemy import DateTime, ForeignKey, JSON, String, UniqueConstraint, func
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class BirthdayBookingCommand(Base):
    """Durable idempotency record for admin booking mutations."""

    __tablename__ = 'birthday_booking_commands'
    __table_args__ = (
        UniqueConstraint(
            'admin_user_id', 'operation', 'idempotency_key',
            name='uq_birthday_booking_commands_actor_operation_key',
        ),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    admin_user_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('admin_users.id', ondelete='RESTRICT'), nullable=False, index=True
    )
    operation: Mapped[str] = mapped_column(String(16), nullable=False)
    idempotency_key: Mapped[str] = mapped_column(String(128), nullable=False)
    request_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    status: Mapped[str] = mapped_column(String(16), nullable=False, default='pending')
    reservation_id: Mapped[str | None] = mapped_column(
        String(32), ForeignKey('birthday_slot_reservations.id', ondelete='SET NULL'), nullable=True
    )
    error_code: Mapped[str | None] = mapped_column(String(64), nullable=True)
    response_json: Mapped[dict[str, object] | None] = mapped_column(JSON, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
