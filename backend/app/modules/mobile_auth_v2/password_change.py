"""Isolated Profile A password replacement; never a recovery or OTP path."""
from collections.abc import Callable
from datetime import UTC, datetime
from typing import Protocol
from uuid import uuid4

from sqlalchemy import delete, select, update
from sqlalchemy.orm import Session

from ...core.exceptions.http import DomainHTTPException
from ...db.models import MobilePasswordReauthProof, MobilePhoneCredential, MobileRecoveryCode, MobileSession, MobileUser
from ..mobile_auth.schemas import MobileAuthResponse
from .foundation import consume_password_proof
from .session_authority import V2AuthorityUnavailable


class PasswordChangeCheckpoint(Protocol):
    def begin_password_change(self, user_id: str, session_id: str, generation: int, operation_id: str) -> bool:
        """CAS a current session and live generation to pending; deny both generations and all old V2 sessions.

        Must be durable and external to application backups. Unknown outcome is
        never retried as an abort. The implementation may record only opaque IDs.
        """
        ...

    def finish_password_change(self, user_id: str, generation: int, operation_id: str,
                               replacement_session_id: str) -> bool:
        """Activate the exact pending generation and authorize only its staged replacement session."""
        ...


def _unavailable() -> DomainHTTPException:
    return DomainHTTPException(
        code='auth_temporarily_unavailable', status_code=503,
        message='Unable to complete authentication.', headers={'Retry-After': '1'}, retry_after_seconds=1,
    )


def stage_and_commit_password_change(
    db: Session, *, user_id: str, session_id: str, generation: int, proof_digest: str, password_hash: str,
    handle_key_version: int, checkpoint: PasswordChangeCheckpoint,
    stage_replacement: Callable[[MobileUser, MobilePhoneCredential], tuple[str, MobileAuthResponse]],
) -> MobileAuthResponse:
    """Commit authentication data only after fencing the previous generation.

    A crash or uncertain commit after fencing leaves the account fail-closed;
    no request handler may reactivate the old floor or guess whether to retry.
    """
    operation_id = uuid4().hex
    try:
        user = db.scalar(select(MobileUser).where(MobileUser.id == user_id)
                         .execution_options(populate_existing=True).with_for_update())
        credential = db.scalar(select(MobilePhoneCredential).where(MobilePhoneCredential.user_id == user_id)
                               .execution_options(populate_existing=True).with_for_update())
        session = db.scalar(select(MobileSession).where(
            MobileSession.id == session_id, MobileSession.mobile_user_id == user_id,
        ).execution_options(populate_existing=True).with_for_update())
        now = datetime.now(UTC)
        if (user is None or not user.is_active or user.deleted_at is not None
                or credential is None or credential.generation != generation or credential.revoked_at is not None
                or session is None or session.v2_credential_generation != generation
                or session.revoked_at is not None or session.expires_at <= now
                or not consume_password_proof(db, digest=proof_digest, account_id=user_id,
                                              session_id=session_id, purpose='password_change')):
            raise DomainHTTPException(code='invalid_or_expired_proof', status_code=401,
                                      message='Unable to complete authentication.')

        # Limited accounts keep the existing key+password resume path even
        # after lookup eligibility ends. Verified identities are intentionally
        # excluded until replacement recovery is independently accepted.
        if (credential.state not in {'unverified', 'detached'}
                or credential.handle_digest is None or credential.key_version != handle_key_version):
            raise DomainHTTPException(code='feature_unavailable', status_code=404,
                                      message='This method of signing in is unavailable.')
        # Never strand non-V2 sessions under a V2-only external authority.
        if db.scalar(select(MobileSession.id).where(
            MobileSession.mobile_user_id == user_id, MobileSession.v2_credential_generation.is_(None),
            MobileSession.revoked_at.is_(None), MobileSession.expires_at > now,
        ).limit(1)) is not None:
            raise DomainHTTPException(code='feature_unavailable', status_code=404,
                                      message='This method of signing in is unavailable.')

        credential.password_hash = password_hash
        credential.generation = generation + 1
        db.execute(update(MobileSession).where(
            MobileSession.mobile_user_id == user_id, MobileSession.revoked_at.is_(None),
        ).values(revoked_at=now))
        db.execute(delete(MobilePasswordReauthProof).where(MobilePasswordReauthProof.user_id == user_id))
        db.execute(delete(MobileRecoveryCode).where(MobileRecoveryCode.user_id == user_id))
        replacement_id, response = stage_replacement(user, credential)
        db.flush()
        if not checkpoint.begin_password_change(user_id, session_id, generation, operation_id):
            raise _unavailable()
        db.commit()
        if not checkpoint.finish_password_change(user_id, generation, operation_id, replacement_id):
            raise _unavailable()
    except V2AuthorityUnavailable as exc:
        db.rollback()
        raise _unavailable() from exc
    except Exception:
        db.rollback()
        raise
    return response
