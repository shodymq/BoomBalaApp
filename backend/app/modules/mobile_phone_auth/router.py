from fastapi import APIRouter, Depends

from ...core.config.settings import Settings, get_settings
from ...core.exceptions.schemas import ErrorResponse
from ...db.models.mobile_user import MobileUser
from ..auth_security.dependencies import AuthRequestContext, get_auth_request_context
from ..mobile_auth.schemas import MobileAuthResponse
from ..mobile_profile.dependencies import get_authenticated_mobile_user
from .dependencies import get_phone_auth_service
from .schemas import (
    PhoneAuthConfigResponse,
    PhoneLinkResponse,
    PhoneOtpReauthRequest,
    PhoneOtpRequest,
    PhoneOtpRequestResponse,
    PhoneOtpVerifyRequest,
)
from .service import PhoneAuthService

router = APIRouter()
_ERR = {422: {'model': ErrorResponse}, 429: {'model': ErrorResponse}, 503: {'model': ErrorResponse}}


@router.get('/config', response_model=PhoneAuthConfigResponse)
def phone_auth_config(settings: Settings = Depends(get_settings)) -> PhoneAuthConfigResponse:
    return PhoneAuthConfigResponse(
        enabled=settings.whatsapp_otp_enabled,
        registrationEnabled=settings.whatsapp_otp_enabled and settings.whatsapp_otp_registration_enabled,
    )


@router.post('/otp/request', response_model=PhoneOtpRequestResponse, responses=_ERR)
def request_sign_in_code(
    payload: PhoneOtpRequest,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: PhoneAuthService = Depends(get_phone_auth_service),
) -> PhoneOtpRequestResponse:
    return service.request_sign_in(payload.phone, payload.locale, context)


@router.post(
    '/otp/verify',
    response_model=MobileAuthResponse,
    response_model_exclude_none=True,
    responses={401: {'model': ErrorResponse}, 409: {'model': ErrorResponse}, **_ERR},
)
def verify_sign_in_code(
    payload: PhoneOtpVerifyRequest,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: PhoneAuthService = Depends(get_phone_auth_service),
) -> MobileAuthResponse:
    return service.sign_in(payload.phone, payload.verification_id, payload.code, context)


@router.post('/link/request', response_model=PhoneOtpRequestResponse, responses={409: {'model': ErrorResponse}, **_ERR})
def request_link_code(
    payload: PhoneOtpRequest,
    user: MobileUser = Depends(get_authenticated_mobile_user),
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: PhoneAuthService = Depends(get_phone_auth_service),
) -> PhoneOtpRequestResponse:
    return service.request_link(user, payload.phone, payload.locale, context)


@router.post('/link/verify', response_model=PhoneLinkResponse, responses={401: {'model': ErrorResponse}, 409: {'model': ErrorResponse}, **_ERR})
def verify_link_code(
    payload: PhoneOtpVerifyRequest,
    user: MobileUser = Depends(get_authenticated_mobile_user),
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: PhoneAuthService = Depends(get_phone_auth_service),
) -> PhoneLinkResponse:
    linked = service.link(user, payload.phone, payload.verification_id, payload.code, context)
    return PhoneLinkResponse(phone=linked.phone or '')


@router.post('/reauth/request', response_model=PhoneOtpRequestResponse, responses={409: {'model': ErrorResponse}, **_ERR})
def request_reauth_code(
    payload: PhoneOtpReauthRequest,
    user: MobileUser = Depends(get_authenticated_mobile_user),
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: PhoneAuthService = Depends(get_phone_auth_service),
) -> PhoneOtpRequestResponse:
    return service.request_reauth(user, payload.locale, context)
