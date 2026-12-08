from datetime import datetime
from uuid import uuid4

from sqlalchemy import DateTime, String, func
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base


class AccountDeletionRequest(Base):
    """A deletion request received through the public web form.

    Identity is NOT verified at intake; staff verify out of band before
    anything is erased (scripts/delete_mobile_account.py --process-request).
    """

    __tablename__ = 'account_deletion_requests'

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    contact: Mapped[str] = mapped_column(String(255), nullable=False)
    note: Mapped[str | None] = mapped_column(String(1000), nullable=True)
    # received -> processed | no_account | rejected
    status: Mapped[str] = mapped_column(String(24), nullable=False, default='received', index=True)
    mobile_user_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    operator: Mapped[str | None] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    closed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
