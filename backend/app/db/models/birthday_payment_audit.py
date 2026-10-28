from datetime import datetime
from uuid import uuid4

from sqlalchemy import DateTime, ForeignKey, JSON, String, UniqueConstraint, func
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class BirthdayPaymentAudit(Base):
    """Append-only audit record for manager-recorded payment evidence."""

    __tablename__ = 'birthday_payment_audit'
    __table_args__ = (
        UniqueConstraint(
            'birthday_payment_fact_id', 'action',
            name='uq_birthday_payment_audit_fact_action',
        ),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    birthday_payment_fact_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('birthday_payment_facts.id', ondelete='RESTRICT'), nullable=False, index=True
    )
    birthday_request_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('birthday_requests.id', ondelete='RESTRICT'), nullable=False, index=True
    )
    branch_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('branches.id', ondelete='RESTRICT'), nullable=False, index=True
    )
    admin_user_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('admin_users.id', ondelete='RESTRICT'), nullable=False
    )
    action: Mapped[str] = mapped_column(String(32), nullable=False)
    idempotency_key: Mapped[str] = mapped_column(String(128), nullable=False)
    after_json: Mapped[dict[str, object] | None] = mapped_column(JSON, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
