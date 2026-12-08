from fastapi import APIRouter, Depends, Request, Response, status

from ...core.config.settings import get_settings
from ...core.exceptions.http import DomainHTTPException
from ...core.network.client_ip import client_ip
from ...core.rate_limit.service import get_rate_limit_service

from ...core.exceptions.schemas import ErrorResponse
from ..auth_security.dependencies import AuthRequestContext, get_auth_request_context
from .dependencies import (
    get_clerk_session_verifier,
    get_current_mobile_user,
    get_mobile_access_token,
    get_mobile_auth_service,
)
from .clerk_verifier import ClerkSessionVerifier
from .schemas import (
    MobileClerkExchangeRequest,
    MobileAuthResponse,
    MobileCurrentUserResponse,
    MobileEmailLoginRequest,
    MobileEmailRegistrationRequest,
    MobileRefreshRequest,
    OTPRequest,
    OTPRequestResponse,
    OTPVerifyRequest,
    DevLoginRequest,
    StageDeviceChallengeResponse,
    StageDeviceExchangeRequest,
)
from .service import MobileAuthService

router = APIRouter()
dev_router = APIRouter()
# Mounted only when APP_ENV=staging and STAGE_SYNTHETIC_LOGIN_ENABLED=true.
stage_router = APIRouter()


def enforce_clerk_exchange_rate_limit(request: Request) -> None:
    """F-06: bound unauthenticated exchange attempts per client IP.

    Runs before the verifier, so a limited request never reaches Clerk. In
    staging/production the limiter is Redis-backed and fails closed (503).
    """
    settings = get_settings()
    snapshot = get_rate_limit_service().consume(
        f'mobile_clerk_exchange:{client_ip(request, settings)}',
        limit=settings.clerk_exchange_rate_limit_per_minute,
        window_seconds=60,
    )
    if not snapshot.allowed:
        raise DomainHTTPException(
            code='auth_rate_limited',
            message='Слишком много попыток входа. Повторите позже.',
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            headers={'Retry-After': str(snapshot.retry_after_seconds)},
        )


@dev_router.post(
    '/dev-login',
    response_model=MobileAuthResponse,
    response_model_exclude_none=True,
    responses={
        401: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def dev_login(
    payload: DevLoginRequest,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> MobileAuthResponse:
    return service.dev_login(payload, context=context)


@stage_router.post(
    '/dev-login',
    response_model=MobileAuthResponse,
    response_model_exclude_none=True,
    responses={
        401: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def stage_synthetic_login(
    payload: DevLoginRequest,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> MobileAuthResponse:
    return service.stage_synthetic_login(payload, context=context)


def _limit_stage_device_attempt(context: AuthRequestContext, kind: str) -> None:
    snapshot = get_rate_limit_service().consume(
        f'mobile_stage_device:{kind}:{context.ip_address}', limit=8, window_seconds=60,
    )
    if not snapshot.allowed:
        raise DomainHTTPException(
            code='auth_rate_limited',
            message='Слишком много попыток входа. Повторите позже.',
            status_code=429,
            headers={'Retry-After': str(snapshot.retry_after_seconds)},
        )


@stage_router.post('/staging-device/challenge', response_model=StageDeviceChallengeResponse)
def stage_device_challenge(
    response: Response,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> StageDeviceChallengeResponse:
    service.require_stage_device_peer(context)
    _limit_stage_device_attempt(context, 'challenge')
    response.headers['Cache-Control'] = 'no-store'
    return StageDeviceChallengeResponse(**service.stage_device_challenge(context))


@stage_router.post(
    '/staging-device/exchange',
    response_model=MobileAuthResponse,
    response_model_exclude_none=True,
)
def stage_device_exchange(
    payload: StageDeviceExchangeRequest,
    response: Response,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> MobileAuthResponse:
    service.require_stage_device_peer(context)
    _limit_stage_device_attempt(context, 'exchange')
    response.headers['Cache-Control'] = 'no-store'
    return service.stage_device_exchange(payload.challenge_id, payload.message, payload.signature, context)


@router.post(
    '/register',
    response_model=MobileAuthResponse,
    response_model_exclude_none=True,
    responses={
        404: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def register(
    payload: MobileEmailRegistrationRequest,
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> MobileAuthResponse:
    return service.register_with_email(payload)


@router.post(
    '/login',
    response_model=MobileAuthResponse,
    response_model_exclude_none=True,
    responses={
        404: {'model': ErrorResponse},
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        429: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def login(
    payload: MobileEmailLoginRequest,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> MobileAuthResponse:
    return service.login_with_email(payload, context=context)


@router.post(
    '/clerk/exchange',
    response_model=MobileAuthResponse,
    response_model_exclude_none=True,
    responses={
        404: {'model': ErrorResponse},
        401: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
        429: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
    dependencies=[Depends(enforce_clerk_exchange_rate_limit)],
)
def exchange_clerk_session(
    payload: MobileClerkExchangeRequest,
    service: MobileAuthService = Depends(get_mobile_auth_service),
    verifier: ClerkSessionVerifier = Depends(get_clerk_session_verifier),
) -> MobileAuthResponse:
    return service.exchange_clerk_session(payload, verifier=verifier)


@router.post(
    '/request-otp',
    response_model=OTPRequestResponse,
    responses={429: {'model': ErrorResponse}, 422: {'model': ErrorResponse}},
)
def request_otp(
    payload: OTPRequest,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> OTPRequestResponse:
    return service.request_otp(payload, context=context)


@router.post(
    '/verify-otp',
    response_model=MobileAuthResponse,
    response_model_exclude_none=True,
    responses={
        401: {'model': ErrorResponse},
        429: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def verify_otp(
    payload: OTPVerifyRequest,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> MobileAuthResponse:
    return service.verify_otp(payload, context=context)


@router.post(
    '/refresh',
    response_model=MobileAuthResponse,
    response_model_exclude_none=True,
    responses={401: {'model': ErrorResponse}, 503: {'model': ErrorResponse}},
)
def refresh(
    payload: MobileRefreshRequest,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> MobileAuthResponse:
    service.require_mobile_session_peer(context)
    return service.refresh(payload)


@router.get(
    '/current-user',
    response_model=MobileCurrentUserResponse,
    response_model_exclude_none=True,
    responses={401: {'model': ErrorResponse}, 503: {'model': ErrorResponse}},
)
@router.get(
    '/me',
    response_model=MobileCurrentUserResponse,
    response_model_exclude_none=True,
    responses={401: {'model': ErrorResponse}, 503: {'model': ErrorResponse}},
)
def current_user(
    current_mobile_user: MobileCurrentUserResponse = Depends(get_current_mobile_user),
) -> MobileCurrentUserResponse:
    return current_mobile_user


@router.post(
    '/logout',
    status_code=status.HTTP_204_NO_CONTENT,
    responses={401: {'model': ErrorResponse}, 503: {'model': ErrorResponse}},
)
def logout(
    access_token: str = Depends(get_mobile_access_token),
    service: MobileAuthService = Depends(get_mobile_auth_service),
) -> Response:
    service.logout(access_token)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
