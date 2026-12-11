"""Internal Auth V2 foundations. Not connected to public login or OTP."""
from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime

from sqlalchemy import select, update
from sqlalchemy.orm import Session

from ...core.security.passwords import PasswordPolicyError, normalize_v2_password, verify_password
from ...db.models import MobilePasswordReauthProof, MobilePhoneCredential, MobileSession, MobileUser


@dataclass(frozen=True)
class TrustedCredentialState:
    """Supplied by a verified, independent live authority, never the restored DB.

    The caller must verify checkpoint provenance and freshness before building
    this value. No production implementation or bootstrap fallback in PR1.
    """
    generation: int
    active: bool
    handle_revision: int = 1


def credential_may_authenticate(
    credential: MobilePhoneCredential,
    trusted_lookup: Callable[[str], TrustedCredentialState | None] | None = None,
    *, require_handle_revision: bool = False,
) -> bool:
    """Deny before password verification if external state cannot be trusted."""
    if credential.state not in {'unverified', 'detached', 'verified'} or credential.revoked_at is not None:
        return False
    if trusted_lookup is None:
        return False
    # Known adapter outages are mapped to None by the trusted adapter.
    # An unexpected exception propagates and cannot turn into successful login.
    authority = trusted_lookup(credential.user_id)
    return bool(authority and authority.active and credential.generation == authority.generation
                and (not require_handle_revision or credential.handle_revision == authority.handle_revision))


def verify_restored_password(
    credential: MobilePhoneCredential,
    password: str,
    *,
    trusted_lookup: Callable[[str], TrustedCredentialState | None] | None = None,
) -> bool:
    """DR verification primitive. Caller must wrap KDF work in admission.

    This is not a session issuer; verified ownership and account/session
    checks remain prerequisites for wiring a login route.
    """
    if not credential_may_authenticate(credential, trusted_lookup):
        return False
    try:
        candidate = normalize_v2_password(password)
    except PasswordPolicyError:
        return False
    return verify_password(candidate, credential.password_hash)


def consume_password_proof(
    db: Session,
    *,
    digest: str,
    account_id: str,
    session_id: str,
    purpose: str,
) -> bool:
    """Consume for the caller's DB transaction; no commit or independent auto-consume.

    Call before the protected action using the same database transaction and
    rollback on failure. Locks are account → credential → session → proof.
    No password, bearer, or raw reauth token enters this persistence layer.
    """
    now = datetime.now(UTC)
    user = db.scalar(select(MobileUser).where(MobileUser.id == account_id)
                     .execution_options(populate_existing=True).with_for_update())
    if not user or not user.is_active or user.deleted_at is not None:
        return False
    credential = db.scalar(select(MobilePhoneCredential).where(MobilePhoneCredential.user_id == account_id)
                           .execution_options(populate_existing=True).with_for_update())
    if credential is None or credential.revoked_at is not None:
        return False
    session = db.scalar(select(MobileSession).where(
        MobileSession.id == session_id,
        MobileSession.mobile_user_id == account_id,
        MobileSession.revoked_at.is_(None),
        MobileSession.expires_at > now,
    ).with_for_update())
    if session is None:
        return False
    # Re-evaluate time after lock waits.
    now = datetime.now(UTC)
    if session.expires_at <= now:
        return False
    consumed = db.scalar(update(MobilePasswordReauthProof).where(
        MobilePasswordReauthProof.digest == digest,
        MobilePasswordReauthProof.user_id == account_id,
        MobilePasswordReauthProof.session_id == session_id,
        MobilePasswordReauthProof.purpose == purpose,
        MobilePasswordReauthProof.generation == credential.generation,
        MobilePasswordReauthProof.expires_at > now,
        MobilePasswordReauthProof.consumed_at.is_(None),
    ).values(consumed_at=now).returning(MobilePasswordReauthProof.digest))
    return consumed is not None
