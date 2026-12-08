from datetime import datetime
from uuid import uuid4

from sqlalchemy import DateTime, ForeignKey, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column
from sqlalchemy.sql import func

from .base import Base


class MobileUserIdentity(Base):
    """A sign-in identity linked to exactly one mobile account.

    `provider='clerk'`, `subject` = Clerk user id. Google and Apple with
    different emails are separate Clerk users, so one account can hold several
    rows. UNIQUE(provider, subject) is what makes linking and concurrent
    registration race-free: an identity can never belong to two accounts.
    The verified phone stays on `mobile_users` (phone + phone_verified_at).
    """

    __tablename__ = 'mobile_user_identities'
    __table_args__ = (UniqueConstraint('provider', 'subject', name='uq_mobile_user_identities_provider_subject'),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    mobile_user_id: Mapped[str] = mapped_column(
        String(32), ForeignKey('mobile_users.id', ondelete='CASCADE'), index=True
    )
    provider: Mapped[str] = mapped_column(String(16))
    subject: Mapped[str] = mapped_column(String(255))
    # 'google' | 'apple' | 'email' | 'unknown' - display only, never trusted for auth.
    method: Mapped[str] = mapped_column(String(16), default='unknown')
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
