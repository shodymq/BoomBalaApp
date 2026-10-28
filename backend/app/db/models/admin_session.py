from datetime import datetime
from uuid import uuid4

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Index, String
from sqlalchemy.orm import Mapped, mapped_column
from sqlalchemy.sql import func, text

from .base import Base


class AdminSession(Base):
    __tablename__ = 'admin_sessions'
    __table_args__ = (
        CheckConstraint("source IN ('login', 'crm_bridge')", name='ck_admin_sessions_source'),
        Index('ix_admin_sessions_source_user', 'admin_user_id', 'source'),
        Index(
            'uq_admin_sessions_one_active_bridge',
            'admin_user_id',
            unique=True,
            postgresql_where=text("source = 'crm_bridge' AND revoked_at IS NULL"),
            sqlite_where=text("source = 'crm_bridge' AND revoked_at IS NULL"),
        ),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: uuid4().hex)
    admin_user_id: Mapped[str] = mapped_column(
        String(32),
        ForeignKey('admin_users.id', ondelete='CASCADE'),
        index=True,
    )
    refresh_token_hash: Mapped[str] = mapped_column(String(255))
    # 'login' sessions come from password login; 'crm_bridge' sessions are short-lived server-to-server issuances.
    source: Mapped[str] = mapped_column(String(16), default='login', server_default='login', nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        server_default=func.now(),
    )
    last_used_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    revoked_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
