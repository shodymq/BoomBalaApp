from datetime import datetime
from uuid import uuid4

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Index, Integer, String, Text, UniqueConstraint, func, text
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class BirthdayPaymentFact(Base):
    """Immutable manual payment evidence for a birthday request.

    This is deliberately separate from the legacy mutable amount columns on
    ``birthday_requests``. It does not represent an online provider event and
    never changes the booking status by itself.
    """

    __tablename__ = 'birthday_payment_facts'
    __table_args__ = (
        UniqueConstraint(
            'recorded_by_admin_id', 'idempotency_key',
            name='uq_birthday_payment_facts_admin_idempotency',
        ),
        UniqueConstraint(
            'id', 'birthday_request_id',
            name='uq_birthday_payment_facts_id_request',
        ),
        CheckConstraint('amount_kzt > 0', name='ck_birthday_payment_facts_amount_positive'),
        CheckConstraint(
            "payment_kind IS NULL OR payment_kind IN ('initial_deposit', 'additional')",
            name='ck_birthday_payment_facts_payment_kind',
        ),
        CheckConstraint(
            "payment_kind IS NULL OR payment_kind <> 'initial_deposit' OR amount_kzt = 10000",
            name='ck_birthday_payment_facts_initial_deposit_amount',
        ),
        Index(
            'uq_birthday_payment_facts_initial_deposit',
            'birthday_request_id',
            unique=True,
            postgresql_where=text("payment_kind = 'initial_deposit'"),
            sqlite_where=text("payment_kind = 'initial_deposit'"),
        ),
        CheckConstraint(
            "method IN ('cash', 'card_terminal', 'bank_transfer', 'other_manual')",
            name='ck_birthday_payment_facts_method',
        ),
        Index('ix_birthday_payment_facts_request_id', 'birthday_request_id'),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    birthday_request_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('birthday_requests.id', ondelete='RESTRICT'), nullable=False
    )
    amount_kzt: Mapped[int] = mapped_column(Integer, nullable=False)
    payment_kind: Mapped[str | None] = mapped_column(String(32), nullable=True)
    method: Mapped[str] = mapped_column(String(32), nullable=False)
    received_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    recorded_by_admin_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('admin_users.id', ondelete='RESTRICT'), nullable=False
    )
    source: Mapped[str] = mapped_column(String(32), nullable=False, default='manager_manual')
    idempotency_key: Mapped[str] = mapped_column(String(128), nullable=False)
    request_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    note: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
