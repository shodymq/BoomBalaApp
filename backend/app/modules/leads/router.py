from fastapi import APIRouter, Depends, Request, status
from sqlalchemy.orm import Session

from ...core.config.settings import get_settings
from ...core.database.session import get_db_session
from ...core.exceptions.http import DomainHTTPException
from ...core.rate_limit.service import get_rate_limit_service
from ..auth_security.dependencies import resolve_client_ip
from ...db.models.mobile_user import MobileUser
from ...db.repositories.branch_repository import BranchRepository
from ...db.repositories.birthday_package_repository import BirthdayPackageRepository
from ...db.repositories.lead_repository import LeadRepository
from ...db.repositories.mobile_child_repository import MobileChildRepository
from ..mobile_auth.dependencies import get_optional_authenticated_mobile_user
from ..mobile_children.dependencies import get_authenticated_mobile_user
from .schemas import (
    BirthdayLeadCreate,
    BirthdayLeadGenericErrorResponse,
    BirthdayLeadListResponse,
    BirthdayLeadResponse,
    BirthdayLeadSubmittedResponse,
    BirthdayLeadValidationErrorResponse,
    ContactLeadCreate,
    LeadCreatedResponse,
)
from .service import LeadService

router = APIRouter()


def _ensure_mobile_intake_enabled() -> None:
    """Server-side switch for mobile-app requests (see Settings.mobile_lead_intake_enabled).
    The app flag only hides the form; this is the control that matters."""
    if not get_settings().mobile_lead_intake_is_enabled:
        raise DomainHTTPException(
            code='lead_intake_disabled',
            message='Online requests are not accepted yet. Please call or visit Boom Bala.',
            status_code=503,
        )


def _enforce_lead_rate_limit(
    request: Request,
    mobile_user: MobileUser | None,
    *,
    replay_of_existing: bool = False,
) -> None:
    """Public lead forms feed the managers' inbox: cap submissions per signed-in
    parent, or per client IP when anonymous (shared RateLimitService; fails
    closed with 503 in staging/production when Redis is unavailable)."""
    settings = get_settings()
    if mobile_user is not None:
        actor = f'user:{mobile_user.id}'
    else:
        actor = 'ip:' + resolve_client_ip(
            immediate_peer=request.client.host if request.client is not None else '',
            forwarded_for=request.headers.get('x-forwarded-for'),
            trusted_proxy_networks=settings.trusted_proxy_networks,
        )
    # An idempotent retry of an already stored request creates nothing new, so it
    # must not burn the creation quota, but it is still bounded by its own, higher
    # per-actor limit (no unlimited lookup/abuse path).
    status_ = get_rate_limit_service().consume(
        f'leads:replay:{actor}' if replay_of_existing else f'leads:submit:{actor}',
        limit=(
            settings.lead_replay_limit_per_actor
            if replay_of_existing
            else settings.lead_submit_limit_per_actor
        ),
        window_seconds=settings.lead_submit_window_seconds,
    )
    if not status_.allowed:
        raise DomainHTTPException(
            code='rate_limited',
            message='Too many requests. Try again later.',
            status_code=429,
        )


@router.post(
    '/leads/contact',
    response_model=LeadCreatedResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_contact_lead(
    payload: ContactLeadCreate,
    request: Request,
    session: Session = Depends(get_db_session),
    mobile_user: MobileUser | None = Depends(get_optional_authenticated_mobile_user),
) -> LeadCreatedResponse:
    _ensure_mobile_intake_enabled()
    _enforce_lead_rate_limit(request, mobile_user)
    contact_lead_service = LeadService(
        repository=LeadRepository(session),
    )
    return contact_lead_service.create_contact_lead(
        payload,
        mobile_user_id=mobile_user.id if mobile_user is not None else None,
    )


@router.post(
    '/leads/birthday',
    response_model=BirthdayLeadSubmittedResponse,
    status_code=status.HTTP_201_CREATED,
    responses={
        404: {'model': BirthdayLeadValidationErrorResponse},
        422: {'model': BirthdayLeadValidationErrorResponse},
        500: {'model': BirthdayLeadGenericErrorResponse},
    },
)
def create_birthday_lead(
    payload: BirthdayLeadCreate,
    request: Request,
    session: Session = Depends(get_db_session),
    mobile_user: MobileUser | None = Depends(get_optional_authenticated_mobile_user),
) -> BirthdayLeadSubmittedResponse:
    if payload.source == 'mobile_app':
        _ensure_mobile_intake_enabled()
    replay = bool(payload.idempotencyKey) and (
        LeadRepository(session).get_birthday_lead_by_idempotency_key(
            mobile_user_id=mobile_user.id if mobile_user is not None else None,
            idempotency_key=payload.idempotencyKey,
        )
        is not None
    )
    _enforce_lead_rate_limit(request, mobile_user, replay_of_existing=replay)
    birthday_lead_service = LeadService(
        repository=LeadRepository(session),
        branch_repository=BranchRepository(session),
        package_repository=BirthdayPackageRepository(session),
        child_repository=MobileChildRepository(session),
    )
    return birthday_lead_service.create_birthday_lead(
        payload,
        mobile_user_id=mobile_user.id if mobile_user is not None else None,
    )


def _authenticated_lead_service(session: Session) -> LeadService:
    return LeadService(
        repository=LeadRepository(session),
        branch_repository=BranchRepository(session),
        package_repository=BirthdayPackageRepository(session),
        child_repository=MobileChildRepository(session),
    )


@router.get('/leads/birthday', response_model=BirthdayLeadListResponse)
def list_birthday_leads(
    session: Session = Depends(get_db_session),
    mobile_user: MobileUser = Depends(get_authenticated_mobile_user),
) -> BirthdayLeadListResponse:
    return _authenticated_lead_service(session).list_birthday_leads(mobile_user.id)


@router.get('/leads/birthday/{lead_id}', response_model=BirthdayLeadResponse)
def get_birthday_lead(
    lead_id: str,
    session: Session = Depends(get_db_session),
    mobile_user: MobileUser = Depends(get_authenticated_mobile_user),
) -> BirthdayLeadResponse:
    return _authenticated_lead_service(session).get_birthday_lead(lead_id, mobile_user.id)
