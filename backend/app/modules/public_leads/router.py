import hashlib
import json
import re
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, Header
from pydantic import ConfigDict, Field, StrictBool, field_validator
from sqlalchemy.orm import Session

from ...core.database.session import get_db_session
from ...core.exceptions.http import DomainHTTPException
from ...db.repositories.birthday_package_repository import BirthdayPackageRepository
from ...db.repositories.branch_repository import BranchRepository
from ...db.repositories.lead_repository import LeadRepository
from ...db.repositories.mobile_child_repository import MobileChildRepository
from ..leads.schemas import BirthdayLeadCreate, BirthdayLeadSubmittedResponse
from ..leads.service import LeadService
from .dependencies import require_website_service

router = APIRouter()


class WebsiteBirthdayLeadCreate(BirthdayLeadCreate):
    model_config = ConfigDict(extra='forbid', coerce_numbers_to_str=False)

    guestCount: Annotated[int, Field(strict=True, ge=1, le=60)] | None = None
    consentDocumentVersion: Annotated[int, Field(strict=True, ge=1, le=100_000)]
    consentDocumentKind: str = Field(min_length=1, max_length=64)
    consentMethod: Literal['web_checkbox']

    consent: StrictBool
    # Anonymous website input cannot claim family or campaign ownership.
    childId: None = None
    sourceCampaignId: None = None
    birthdayCycleId: None = None
    conversationId: None = None
    idempotencyKey: None = None

    @field_validator('name', 'branchId', 'consentDocumentKind')
    @classmethod
    def reject_blank(cls, value: str) -> str:
        if not value.strip():
            raise ValueError('Value must not be blank.')
        return value

    @field_validator('preferredDate', mode='before')
    @classmethod
    def require_iso_date(cls, value):
        if value is not None and (
            not isinstance(value, str) or not re.fullmatch(r'[0-9]{4}-[0-9]{2}-[0-9]{2}', value)
        ):
            raise ValueError('Date must use YYYY-MM-DD.')
        return value

    @field_validator('phone')
    @classmethod
    def require_phone_digits(cls, value: str) -> str:
        if not 10 <= sum(character.isdigit() for character in value) <= 15:
            raise ValueError('Phone must contain 10 to 15 digits.')
        return value

    @field_validator('consent')
    @classmethod
    def require_consent(cls, value: bool) -> bool:
        if not value:
            raise ValueError('Consent must be true.')
        return value


class WebsiteLeadRepository(LeadRepository):
    """Persist the fingerprint in the same transaction as the existing lead."""

    def __init__(self, session: Session, fingerprint: str):
        super().__init__(session)
        self.fingerprint = fingerprint

    def create_birthday_lead(self, payload):
        return super().create_birthday_lead({
            **payload, 'website_input_fingerprint': self.fingerprint,
        })


@router.post('/leads/birthday', response_model=BirthdayLeadSubmittedResponse, status_code=201)
def create_website_birthday_lead(
    payload: WebsiteBirthdayLeadCreate,
    idempotency_key: Annotated[str, Header(
        alias='Idempotency-Key', min_length=8, max_length=128,
        pattern=r'^[A-Za-z0-9_-]+$',
    )],
    service_id: str = Depends(require_website_service),
    session: Session = Depends(get_db_session),
) -> BirthdayLeadSubmittedResponse:
    # Scope the legacy lead key to this service and operation, without storing
    # the externally supplied key. The endpoint owns attribution, not the body.
    scoped_key = hashlib.sha256(
        f'{service_id}\nPOST /api/v1/public/leads/birthday\n{idempotency_key}'.encode(),
    ).hexdigest()
    command = BirthdayLeadCreate.model_validate({
        **payload.model_dump(), 'source': 'website', 'idempotencyKey': scoped_key,
    })
    # Canonical validated input: omitted/default/null fields and JSON key order
    # do not change the operation. Attribution is owned by this endpoint.
    canonical = payload.model_dump(mode='json', exclude={'source'})
    fingerprint = hashlib.sha256(json.dumps(
        canonical, sort_keys=True, separators=(',', ':'), ensure_ascii=True,
    ).encode()).hexdigest()
    repository = WebsiteLeadRepository(session, fingerprint)
    response = LeadService(
        repository=repository,
        branch_repository=BranchRepository(session),
        package_repository=BirthdayPackageRepository(session),
        child_repository=MobileChildRepository(session),
    ).create_birthday_lead(command, mobile_user_id=None)

    # Also check after LeadService's unique-constraint race recovery. A competing
    # body with the same key must never be acknowledged as this submission.
    existing = repository.get_birthday_lead_by_idempotency_key(
        mobile_user_id=None, idempotency_key=scoped_key,
    )
    if existing.website_input_fingerprint != fingerprint:
        raise DomainHTTPException(
            code='idempotency_conflict',
            message='Idempotency key was already used for a different request.',
            status_code=409,
        )
    return response
