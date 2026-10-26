from datetime import date

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from ...core.database.session import get_db_session
from ...core.exceptions.schemas import ErrorResponse
from .schemas import PublicAvailabilityResponse
from .service import PublicAvailabilityService

router = APIRouter()


@router.get(
    '/availability',
    response_model=PublicAvailabilityResponse,
    responses={
        404: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def get_public_availability(
    branch_id: str = Query(alias='branchId', min_length=1, max_length=32),
    requested_date: date | None = Query(default=None, alias='date'),
    requested_month: str | None = Query(default=None, alias='month', min_length=7, max_length=7),
    room_ids: list[str] = Query(default_factory=list, alias='roomId', max_length=32),
    slot_ids: list[str] = Query(default_factory=list, alias='slotId', max_length=32),
    package_ids: list[str] = Query(default_factory=list, alias='packageId', max_length=32),
    session: Session = Depends(get_db_session),
) -> PublicAvailabilityResponse:
    return PublicAvailabilityService(session).get(
        branch_id=branch_id,
        requested_date=requested_date,
        requested_month=requested_month,
        room_ids=room_ids,
        slot_ids=slot_ids,
        package_ids=package_ids,
    )
