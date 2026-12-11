"""Handle renewal for isolated Profile A; not a password reset or a phone claim."""
from datetime import UTC, datetime
from typing import Protocol

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel, ConfigDict, Field, SecretStr
from sqlalchemy import select

from ...core.exceptions.http import DomainHTTPException
from ...db.models import MobilePhoneCredential, MobileSession, MobileUser
from ..mobile_auth.dependencies import get_mobile_access_token, get_mobile_auth_service
from ..mobile_auth.service import MobileAuthService
from .foundation import consume_password_proof
from .profile_a_router import ProfileARuntime, get_profile_a_runtime
from .session_authority import V2AuthorityUnavailable

router = APIRouter()


class HandleRotationCheckpoint(Protocol):
    def advance_handle_revision(self, user_id: str, session_id: str, credential_generation: int,
                                stored_revision: int) -> int | None:
        """Atomically check current session, then advance a durable, per-account key floor.

        The floor may already exceed stored_revision after an interrupted rotation.
        Advancing it again permits recovery from a still-live authenticated session.
        Never put the key or its digest in the checkpoint.
        """
        ...


def get_handle_rotation_checkpoint() -> HandleRotationCheckpoint:
    raise DomainHTTPException(code='feature_unavailable', status_code=404,
                              message='This method of signing in is unavailable.')


class RotateHandleRequest(BaseModel):
    model_config = ConfigDict(hide_input_in_errors=True, extra='forbid')
    proof: SecretStr = Field(alias='reauthProof', min_length=1, max_length=128)


class RotateHandleResponse(BaseModel):
    recoveryHandle: str


@router.post('/handle/rotate', response_model=RotateHandleResponse)
def rotate_handle(
    payload: RotateHandleRequest, response: Response,
    runtime: ProfileARuntime = Depends(get_profile_a_runtime),
    checkpoint: HandleRotationCheckpoint = Depends(get_handle_rotation_checkpoint),
    service: MobileAuthService = Depends(get_mobile_auth_service),
    access_token: str = Depends(get_mobile_access_token),
) -> RotateHandleResponse:
    response.headers['Cache-Control'] = 'no-store'
    if not service.settings.is_test:
        get_handle_rotation_checkpoint()
    db = service.user_repository.db
    user, live = service.authenticate_access_context(access_token)
    uid, sid, generation = user.id, live.id, live.v2_credential_generation
    if generation is None:
        get_handle_rotation_checkpoint()

    try:
        user = db.scalar(select(MobileUser).where(MobileUser.id == uid)
                         .execution_options(populate_existing=True).with_for_update())
        credential = db.scalar(select(MobilePhoneCredential).where(MobilePhoneCredential.user_id == uid)
                               .execution_options(populate_existing=True).with_for_update())
        session = db.scalar(select(MobileSession).where(
            MobileSession.id == sid, MobileSession.mobile_user_id == uid,
        ).execution_options(populate_existing=True).with_for_update())
        if (user is None or not user.is_active or user.deleted_at is not None or credential is None
                or credential.state not in {'unverified', 'detached'}
                or credential.revoked_at is not None or credential.generation != generation
                or session is None or session.v2_credential_generation != generation
                or session.revoked_at is not None or session.expires_at <= datetime.now(UTC)
                or not consume_password_proof(db, digest=runtime.credentials.proof_digest(payload.proof.get_secret_value()),
                                              account_id=uid, session_id=sid, purpose='handle_rotate')):
            raise DomainHTTPException(code='invalid_or_expired_proof', status_code=401,
                                      message='Unable to complete authentication.')

        key, digest, version = runtime.credentials.new_account_key()
        if credential.key_version != version:
            # The lookup digest shares the key version. Don’t silently remap it.
            raise DomainHTTPException(code='feature_unavailable', status_code=404,
                                      message='This method of signing in is unavailable.')
        # This fence changes only resume eligibility. A lost response or DB
        # commit failure never revokes the live session needed to try again.
        advanced = checkpoint.advance_handle_revision(uid, sid, generation, credential.handle_revision)
        if type(advanced) is not int or advanced <= credential.handle_revision:
            raise V2AuthorityUnavailable()
        credential.handle_revision = advanced
        credential.handle_digest = digest
        db.commit()
    except V2AuthorityUnavailable as exc:
        db.rollback()
        raise DomainHTTPException(code='auth_temporarily_unavailable', status_code=503,
                                  message='Unable to complete authentication.', headers={'Retry-After': '1'},
                                  retry_after_seconds=1) from exc
    except Exception:
        db.rollback()
        raise
    return RotateHandleResponse(recoveryHandle=key)
