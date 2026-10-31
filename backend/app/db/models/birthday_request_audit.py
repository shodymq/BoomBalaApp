from datetime import datetime
from uuid import uuid4

from sqlalchemy import DateTime, ForeignKey, JSON, String, func
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class BirthdayRequestAudit(Base):
    """Append-only audit row for CRM request changes."""

    __tablename__ = 'birthday_request_audit'

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    birthday_request_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('birthday_requests.id', ondelete='RESTRICT'), index=True
    )
    branch_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('branches.id', ondelete='RESTRICT'), index=True
    )
    admin_user_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('admin_users.id', ondelete='RESTRICT'), nullable=False
    )
    action: Mapped[str] = mapped_column(String(32), nullable=False)
    before_json: Mapped[dict[str, object] | None] = mapped_column(JSON, nullable=True)
    after_json: Mapped[dict[str, object] | None] = mapped_column(JSON, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
