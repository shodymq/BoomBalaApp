"""Dormant Auth V2 persistence; never use a temporary lookup as ownership."""
from datetime import datetime

from sqlalchemy import BigInteger, CheckConstraint, DateTime, ForeignKey, Index, Integer, String, text
from sqlalchemy.orm import Mapped, mapped_column

from .base import Base

_ACTIVE_LEASE = text("state = 'unverified'")

class MobilePhoneCredential(Base):
    __tablename__ = 'mobile_phone_credentials'
    __table_args__ = (
        CheckConstraint('generation >= 1 AND key_version >= 1', name='ck_v2_credential_version'),
        CheckConstraint('handle_revision >= 1', name='ck_v2_handle_revision'),
        CheckConstraint(
            "(state = 'unverified' AND lookup_digest IS NOT NULL "
            "AND ((lookup_mode = 'timed' AND lease_expires_at IS NOT NULL) "
            "OR (lookup_mode = 'no_otp_launch' AND lease_expires_at IS NULL)) "
            "AND handle_digest IS NOT NULL AND revoked_at IS NULL) OR "
            "(state IN ('detached', 'verified') AND lookup_mode = 'timed' AND lookup_digest IS NULL AND lease_expires_at IS NULL "
            "AND revoked_at IS NULL) OR "
            "(state = 'revoked' AND lookup_mode = 'timed' AND lookup_digest IS NULL AND lease_expires_at IS NULL AND revoked_at IS NOT NULL)",
            name='ck_v2_credential_state',
        ),
        Index('uq_v2_active_lookup', 'key_version', 'lookup_digest', unique=True,
              postgresql_where=_ACTIVE_LEASE, sqlite_where=_ACTIVE_LEASE),
        Index('uq_v2_handle', 'key_version', 'handle_digest', unique=True),
    )
    user_id: Mapped[str] = mapped_column(String(32), ForeignKey('mobile_users.id', ondelete='CASCADE'), primary_key=True)
    state: Mapped[str] = mapped_column(String(16))
    lookup_mode: Mapped[str] = mapped_column(String(16), server_default='timed')
    generation: Mapped[int] = mapped_column(BigInteger)
    key_version: Mapped[int] = mapped_column(Integer)
    lookup_digest: Mapped[str | None] = mapped_column(String(64))
    handle_revision: Mapped[int] = mapped_column(BigInteger, server_default='1')
    handle_digest: Mapped[str | None] = mapped_column(String(64))
    lease_expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    password_hash: Mapped[str] = mapped_column(String(255))


class MobileRecoveryCode(Base):
    __tablename__ = 'mobile_recovery_codes'
    __table_args__ = (
        CheckConstraint('generation >= 1 AND key_version >= 1', name='ck_v2_recovery_version'),
        Index('ix_v2_recovery_user', 'user_id'),
    )
    digest: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(String(32), ForeignKey('mobile_phone_credentials.user_id', ondelete='CASCADE'))
    generation: Mapped[int] = mapped_column(BigInteger)
    key_version: Mapped[int] = mapped_column(Integer)
    issued_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    consumed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class MobilePasswordReauthProof(Base):
    __tablename__ = 'mobile_password_reauth_proofs'
    __table_args__ = (
        CheckConstraint('generation >= 1', name='ck_v2_proof_generation'),
        Index('ix_v2_proof_user', 'user_id'),
        Index('ix_v2_proof_expires', 'expires_at'),
    )
    digest: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(String(32), ForeignKey('mobile_phone_credentials.user_id', ondelete='CASCADE'))
    session_id: Mapped[str] = mapped_column(String(32), ForeignKey('mobile_sessions.id', ondelete='CASCADE'))
    purpose: Mapped[str] = mapped_column(String(32))
    generation: Mapped[int] = mapped_column(BigInteger)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    consumed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
