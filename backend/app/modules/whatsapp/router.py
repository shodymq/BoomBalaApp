from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from ...core.database.session import get_db_session
from ...core.exceptions.schemas import ErrorResponse
from ...db.models.mobile_user import MobileUser
from ...db.repositories.branch_repository import BranchRepository
from ...db.repositories.birthday_package_repository import BirthdayPackageRepository
from ...db.repositories.lead_repository import LeadRepository
from ...db.repositories.mobile_child_repository import MobileChildRepository
from ..leads.schemas import BirthdayLeadSubmittedResponse
from ..leads.service import LeadService
from .dependencies import require_whatsapp_service
from .schemas import WhatsAppBirthdayLeadCreate

router = APIRouter(dependencies=[Depends(require_whatsapp_service)])


@router.post(
    '/leads/birthday',
    response_model=BirthdayLeadSubmittedResponse,
    status_code=status.HTTP_201_CREATED,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
        429: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def create_whatsapp_birthday_lead(
    payload: WhatsAppBirthdayLeadCreate,
    session: Session = Depends(get_db_session),
) -> BirthdayLeadSubmittedResponse:
    service = LeadService(
        repository=LeadRepository(session),
        branch_repository=BranchRepository(session),
        package_repository=BirthdayPackageRepository(session),
        child_repository=MobileChildRepository(session),
    )
    # No MobileUser is inferred from the WhatsApp phone number. The lead is
    # anonymous until a separately verified account-linking flow exists.
    return service.create_birthday_lead(
        payload,
        mobile_user_id=None,
        allow_whatsapp_source=True,
    )
