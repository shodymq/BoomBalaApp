from fastapi import APIRouter, Depends

from ...core.exceptions.schemas import ErrorResponse
from ...db.models.mobile_user import MobileUser
from ..mobile_profile.dependencies import get_authenticated_mobile_user
from .dependencies import get_account_deletion_service
from .schemas import AccountDeletionRequest, AccountDeletionResponse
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
    payload: AccountDeletionRequest,
    user: MobileUser = Depends(get_authenticated_mobile_user),
    service: AccountDeletionService = Depends(get_account_deletion_service),
) -> AccountDeletionResponse:
    outcome = service.delete_with_reauthentication(
        user=user,
        clerk_session_token=payload.clerk_session_token,
        confirmation=payload.confirmation,
    )
    return AccountDeletionResponse(status='deleted', identityDeletion=outcome.identity_deletion)
