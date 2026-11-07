from datetime import datetime
from uuid import uuid4

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, ForeignKeyConstraint, Index, Integer, String, UniqueConstraint, func
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class BirthdayRefundFact(Base):
    """Immutable completed manual refund evidence for a birthday request.

    This is deliberately separate from the legacy mutable amount columns on
    ``birthday_requests``. It does not represent an online provider event and
    never changes the booking status by itself.
    """

    __tablename__ = 'birthday_refund_facts'
    __table_args__ = (
        UniqueConstraint(
            'recorded_by_admin_id', 'idempotency_key',
            name='uq_birthday_refund_facts_admin_idempotency',
        ),
        CheckConstraint("length(trim(reason)) BETWEEN 1 AND 300", name='ck_birthday_refund_reason'),
        CheckConstraint('amount_kzt > 0', name='ck_birthday_refund_facts_amount_positive'),
        CheckConstraint(
            "method IN ('cash', 'card_terminal', 'bank_transfer', 'other_manual')",
            name='ck_birthday_refund_facts_method',
        ),
        ForeignKeyConstraint(
            ['payment_fact_id', 'birthday_request_id'],
            ['birthday_payment_facts.id', 'birthday_payment_facts.birthday_request_id'],
            name='fk_birthday_refund_facts_payment_request',
            ondelete='RESTRICT',
        ),
        Index('ix_birthday_refund_facts_request_id', 'birthday_request_id'),
        Index('ix_birthday_refund_facts_payment_fact_id', 'payment_fact_id'),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    birthday_request_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('birthday_requests.id', ondelete='RESTRICT'), nullable=False
    )
    payment_fact_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    amount_kzt: Mapped[int] = mapped_column(Integer, nullable=False)
    method: Mapped[str] = mapped_column(String(32), nullable=False)
    refunded_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    recorded_by_admin_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('admin_users.id', ondelete='RESTRICT'), nullable=False
    )
    source: Mapped[str] = mapped_column(String(32), nullable=False, default='manager_manual')
    idempotency_key: Mapped[str] = mapped_column(String(128), nullable=False)
    request_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    reason: Mapped[str] = mapped_column(String(300), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
