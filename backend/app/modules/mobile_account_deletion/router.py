from datetime import UTC, datetime, timedelta

from fastapi import APIRouter, Depends
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from ...core.database.session import get_db_session
from ...core.exceptions.http import DomainHTTPException
from ...core.exceptions.schemas import ErrorResponse
from ...db.models.account_deletion_request import AccountDeletionRequest
from ...db.models.mobile_user import MobileUser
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
    payload: AccountDeletionPayload,
    user: MobileUser = Depends(get_authenticated_mobile_user),
    service: AccountDeletionService = Depends(get_account_deletion_service),
) -> AccountDeletionResponse:
    outcome = service.delete_with_reauthentication(
        user=user,
        clerk_session_token=payload.clerk_session_token,
        confirmation=payload.confirmation,
    )
    return AccountDeletionResponse(
        status=outcome.status,
        identityDeletion=outcome.identity_deletion,
        appleRevocation=outcome.apple_revocation,
        blockers=list(outcome.blockers),
    )


# ---- public web path (Google Play "delete account" URL) --------------------

public_router = APIRouter()

_PER_CONTACT_PER_HOUR = 3
_GLOBAL_PER_HOUR = 100


@public_router.post(
    '/account-deletion-requests',
    response_model=PublicDeletionReceipt,
    status_code=201,
    responses={429: {'model': ErrorResponse}},
)
def create_public_deletion_request(
    payload: PublicDeletionRequest,
    session: Session = Depends(get_db_session),
) -> PublicDeletionReceipt:
    """Queue a deletion request from the web. Identity is NOT verified here and
    nothing is erased: staff verify the requester out of band first. The reply
    is identical whatever the contact is, so it cannot be used to probe which
    emails or phones have accounts."""
    contact = payload.contact.strip().lower()
    since = datetime.now(UTC) - timedelta(hours=1)
    recent = session.scalar(
        select(func.count()).select_from(AccountDeletionRequest).where(AccountDeletionRequest.created_at >= since)
    ) or 0
    if recent >= _GLOBAL_PER_HOUR:
        raise DomainHTTPException(code='rate_limited', message='Too many requests. Try again later.', status_code=429)
    same = session.scalar(
        select(func.count())
        .select_from(AccountDeletionRequest)
        .where(AccountDeletionRequest.created_at >= since, AccountDeletionRequest.contact == contact)
    ) or 0
    if same >= _PER_CONTACT_PER_HOUR:
        # Same receipt, nothing stored: repeated submissions add no work.
        return PublicDeletionReceipt(reference='duplicate')
    row = AccountDeletionRequest(contact=contact, note=(payload.note or '').strip() or None)
    session.add(row)
    session.commit()
    return PublicDeletionReceipt(reference=row.id[:12])
