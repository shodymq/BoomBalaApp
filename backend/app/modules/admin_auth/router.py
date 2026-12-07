from fastapi import APIRouter, Depends, Header, Request, Response, status

from ...core.config.settings import get_settings
from ...core.network.client_ip import service_source_ip
from ...core.exceptions.schemas import ErrorResponse
from ..auth_security.dependencies import AuthRequestContext, get_auth_request_context
from .dependencies import (
    get_admin_access_token,
    get_admin_auth_service,
    get_current_admin_user,
)
from .schemas import (
    StaffAccessTokenRequest,
    StaffAccessTokenResponse,
    AdminAuthResponse,
    AdminCurrentUserResponse,
    AdminLoginRequest,
    AdminRefreshRequest,
)
from .service import AdminAuthService

router = APIRouter()


@router.post(
    '/login',
    response_model=AdminAuthResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        429: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def login(
    payload: AdminLoginRequest,
    context: AuthRequestContext = Depends(get_auth_request_context),
    service: AdminAuthService = Depends(get_admin_auth_service),
) -> AdminAuthResponse:
    return service.login(payload, context=context)


@router.post(
    '/refresh',
    response_model=AdminAuthResponse,
    responses={401: {'model': ErrorResponse}, 503: {'model': ErrorResponse}},
)
def refresh(
    payload: AdminRefreshRequest,
    service: AdminAuthService = Depends(get_admin_auth_service),
) -> AdminAuthResponse:
    return service.refresh(payload)


@router.get(
    '/current-user',
    response_model=AdminCurrentUserResponse,
    responses={401: {'model': ErrorResponse}, 403: {'model': ErrorResponse}},
)
def current_user(
    current_admin_user: AdminCurrentUserResponse = Depends(get_current_admin_user),
) -> AdminCurrentUserResponse:
    return current_admin_user


@router.post(
    '/logout',
    status_code=status.HTTP_204_NO_CONTENT,
    responses={401: {'model': ErrorResponse}, 503: {'model': ErrorResponse}},
)
def logout(
    access_token: str = Depends(get_admin_access_token),
    service: AdminAuthService = Depends(get_admin_auth_service),
) -> Response:
    service.logout(access_token)
    return Response(status_code=status.HTTP_204_NO_CONTENT)

@router.post(
    '/service/staff-access-token',
    response_model=StaffAccessTokenResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def issue_staff_access_token(
    payload: StaffAccessTokenRequest,
    request: Request,
    x_crm_service_token: str | None = Header(default=None, alias='X-CRM-Service-Token'),
    x_crm_staff_assertion: str | None = Header(default=None, alias='X-CRM-Staff-Assertion'),
    x_request_id: str | None = Header(default=None, alias='X-Request-ID'),
    service: AdminAuthService = Depends(get_admin_auth_service),
) -> StaffAccessTokenResponse:
    return service.issue_staff_access_token(
        payload.email,
        presented_service_token=x_crm_service_token,
        staff_assertion=x_crm_staff_assertion,
        # F-05: resolve through the trusted proxy chain; fail closed.
        source_ip=service_source_ip(request, get_settings()),
        # The signed assertion is bound to the body requestId. X-Request-ID is
        # a transport correlation header and must not replace that binding.
        request_id=payload.requestId,
    )

