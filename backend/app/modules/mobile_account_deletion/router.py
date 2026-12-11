from dataclasses import dataclass
import hashlib
from typing import Protocol

from fastapi import APIRouter, Depends, Request, Response
from sqlalchemy.orm import Session

from ...core.config.settings import get_settings
from ...core.database.session import get_db_session
from ...core.rate_limit.service import get_rate_limit_service
from ..auth_security.dependencies import resolve_client_ip
from ...core.exceptions.http import DomainHTTPException
from ...core.exceptions.schemas import ErrorResponse
from ...db.models.account_deletion_request import AccountDeletionRequest
from ...db.models.mobile_user import MobileUser
from ..mobile_auth.service import MobileAuthService
from ..mobile_auth_v2.profile_a_credentials import ProfileACredentials
from ..mobile_profile.dependencies import get_authenticated_mobile_user
from .dependencies import get_account_deletion_service
from .schemas import (
    AccountDeletionRequest as AccountDeletionPayload,
    AccountDeletionResponse,
    PublicDeletionReceipt,
    PublicDeletionRequest,
)
from .service import AccountDeletionService

router = APIRouter()


class DeletionCheckpoint(Protocol):
    def erase_account(self, user_id: str, session_id: str, generation: int) -> bool:
        """Record terminal erasure outside the app DB after checking the authorized session."""
        ...


@dataclass(frozen=True)
class PasswordDeletionRuntime:
    auth: MobileAuthService
    credentials: ProfileACredentials
    checkpoint: DeletionCheckpoint


def get_password_deletion_runtime() -> PasswordDeletionRuntime | None:
    return None


def _password_delete(payload, request, user, service, runtime):
    if runtime is None or not runtime.auth.settings.is_test:
        raise DomainHTTPException(code='feature_unavailable', status_code=404,
                                  message='This method of account deletion is unavailable.')
    if service.session is not runtime.auth.user_repository.db:
        raise RuntimeError('Profile A deletion requires a single shared database transaction')
    scheme, _, access = request.headers.get('authorization', '').partition(' ')
    if scheme.lower() != 'bearer' or not access:
        raise runtime.auth.authentication_required_exception()
    current_user, session = runtime.auth.authenticate_access_context(access)
    if current_user.id != user.id or session.v2_credential_generation is None:
        raise runtime.auth.authentication_required_exception()
    uid, sid, generation = current_user.id, session.id, session.v2_credential_generation

    def current():
        locked_user, locked_session = runtime.auth.authenticate_access_context(access)
        return (locked_user.id, locked_session.id, locked_session.v2_credential_generation) == (uid, sid, generation)

    return service.delete_with_password_proof(
        user=user, confirmation=payload.confirmation, session_id=sid,
        proof_digest=runtime.credentials.proof_digest(payload.password_reauth_proof.get_secret_value()),
        session_is_current=current, record_tombstone=lambda: runtime.checkpoint.erase_account(uid, sid, generation),
    )


@router.post(
    '/me/account-deletion',
    response_model=AccountDeletionResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
    },
)
def delete_account(
    payload: AccountDeletionPayload, request: Request, response: Response,
    user: MobileUser = Depends(get_authenticated_mobile_user),
    service: AccountDeletionService = Depends(get_account_deletion_service),
    runtime: PasswordDeletionRuntime | None = Depends(get_password_deletion_runtime),
) -> AccountDeletionResponse:
    if payload.password_reauth_proof is not None:
        response.headers['Cache-Control'] = 'no-store'
        outcome = _password_delete(payload, request, user, service, runtime)
    else:
        outcome = service.delete_with_reauthentication(
            user=user,
            clerk_session_token=payload.clerk_session_token,
            phone_verification_id=payload.phone_verification_id,
            phone_code=payload.phone_code,
            confirmation=payload.confirmation,
            apple_authorization_code=payload.apple_authorization_code,
        )
    return AccountDeletionResponse(
        status=outcome.status,
        identityDeletion=outcome.identity_deletion,
        appleRevocation=outcome.apple_revocation,
        blockers=list(outcome.blockers),
    )


# ---- public web path (Google Play "delete account" URL) --------------------

public_router = APIRouter()


def _client_ip(request: Request) -> str:
    return resolve_client_ip(
        immediate_peer=request.client.host if request.client is not None else '',
        forwarded_for=request.headers.get('x-forwarded-for'),
        trusted_proxy_networks=get_settings().trusted_proxy_networks,
    )


def _too_many() -> DomainHTTPException:
    return DomainHTTPException(
        code='rate_limited', message='Too many requests. Try again later.', status_code=429
    )


@public_router.post(
    '/account-deletion-requests',
    response_model=PublicDeletionReceipt,
    status_code=201,
    responses={429: {'model': ErrorResponse}, 503: {'model': ErrorResponse}},
)
def create_public_deletion_request(
    payload: PublicDeletionRequest,
    request: Request,
    session: Session = Depends(get_db_session),
) -> PublicDeletionReceipt:
    """Queue a deletion request from the web. Identity is NOT verified here and
    nothing is erased: staff verify the requester out of band first. The reply
    is identical whatever the contact is, so it cannot be used to probe which
    emails or phones have accounts.

    Abuse limits use the shared RateLimitService (atomic in Redis; in staging
    and production it fails closed with 503 if Redis is unavailable): per
    client IP, per contact (stored as a hash, never the address), and a global
    backstop. The IP is checked first so one client cannot burn the shared
    budgets of the others."""
    settings = get_settings()
    limiter = get_rate_limit_service()
    window = settings.account_deletion_public_window_seconds
    ip_status = limiter.consume(
        f'account-deletion:ip:{_client_ip(request)}',
        limit=settings.account_deletion_public_limit_per_ip,
        window_seconds=window,
    )
    if not ip_status.allowed:
        raise _too_many()
    contact = payload.contact
    contact_key = hashlib.sha256(contact.encode('utf-8')).hexdigest()[:32]
    contact_status = limiter.consume(
        f'account-deletion:contact:{contact_key}',
        limit=settings.account_deletion_public_limit_per_contact,
        window_seconds=window,
    )
    if not contact_status.allowed:
        # Same receipt, nothing stored: repeated submissions add no work.
        return PublicDeletionReceipt(reference='duplicate')
    global_status = limiter.consume(
        'account-deletion:global',
        limit=settings.account_deletion_public_limit_global,
        window_seconds=window,
    )
    if not global_status.allowed:
        raise _too_many()
    row = AccountDeletionRequest(contact=contact, note=(payload.note or '').strip() or None)
    session.add(row)
    session.commit()
    return PublicDeletionReceipt(reference=row.id[:12])
