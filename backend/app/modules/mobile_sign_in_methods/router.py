from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from ...core.config.settings import Settings, get_settings
from ...core.database.session import get_db_session
from ...core.exceptions.schemas import ErrorResponse
from ...db.models.mobile_user import MobileUser
from ..mobile_account_deletion.clerk_deleter import ClerkIdentityDeleter
from ..mobile_auth.clerk_verifier import ClerkSessionVerifier
from ..mobile_auth.dependencies import get_clerk_session_verifier
from ..mobile_phone_auth.dependencies import get_phone_auth_service
from ..mobile_phone_auth.service import PhoneAuthService
from ..mobile_profile.dependencies import get_authenticated_mobile_user
from .schemas import LinkClerkIdentityRequest, SignInIdentityOut, SignInMethodsResponse, UnlinkRequest
from .service import SignInMethods, SignInMethodsService

router = APIRouter()
_ERRORS = {401: {'model': ErrorResponse}, 403: {'model': ErrorResponse}, 404: {'model': ErrorResponse},
           409: {'model': ErrorResponse}, 503: {'model': ErrorResponse}}


def get_sign_in_methods_service(
    session: Session = Depends(get_db_session),
    settings: Settings = Depends(get_settings),
    verifier: ClerkSessionVerifier = Depends(get_clerk_session_verifier),
    phone_service: PhoneAuthService = Depends(get_phone_auth_service),
) -> SignInMethodsService:
    return SignInMethodsService(
        session=session, settings=settings, verifier=verifier,
        clerk_deleter=ClerkIdentityDeleter(settings), phone_reauth=phone_service.verify_for_deletion,
    )


def _out(m: SignInMethods) -> SignInMethodsResponse:
    return SignInMethodsResponse(
        identities=[SignInIdentityOut(id=i.id, method=i.method, created_at=i.created_at) for i in m.identities],
        phone=m.phone, phone_sign_in=m.phone_sign_in,
    )


@router.get('/me/sign-in-methods', response_model=SignInMethodsResponse, response_model_by_alias=True,
            responses=_ERRORS)
def list_methods(user: MobileUser = Depends(get_authenticated_mobile_user),
                 service: SignInMethodsService = Depends(get_sign_in_methods_service)):
    return _out(service.list(user))


@router.post('/me/sign-in-methods/clerk', response_model=SignInMethodsResponse, response_model_by_alias=True,
             responses=_ERRORS)
def link_clerk(payload: LinkClerkIdentityRequest,
               user: MobileUser = Depends(get_authenticated_mobile_user),
               service: SignInMethodsService = Depends(get_sign_in_methods_service)):
    return _out(service.link_clerk(user, payload.clerk_session_token))


@router.post('/me/sign-in-methods/{identity_id}/unlink', response_model=SignInMethodsResponse,
             response_model_by_alias=True, responses=_ERRORS)
def unlink(identity_id: str, payload: UnlinkRequest,
           user: MobileUser = Depends(get_authenticated_mobile_user),
           service: SignInMethodsService = Depends(get_sign_in_methods_service)):
    return _out(service.unlink(
        user, identity_id, clerk_session_token=payload.clerk_session_token,
        phone_verification_id=payload.phone_verification_id, phone_code=payload.phone_code,
    ))
