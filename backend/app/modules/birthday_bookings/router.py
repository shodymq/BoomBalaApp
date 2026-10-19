from datetime import date

from fastapi import APIRouter, Depends, Query, Response, status
from sqlalchemy.orm import Session

from ...core.database.session import get_db_session
from ...core.exceptions.schemas import ErrorResponse
from ..admin_leads.branch_scope import AdminLeadAccess, get_admin_lead_access
from .schemas import (
    BirthdayBookingConfirmRequest,
    BirthdayBookingResponse,
    BirthdaySlotAvailabilityResponse,
    BirthdaySlotBlockRequest,
    BirthdaySlotBlockResponse,
)
from .service import BirthdayBookingService

router = APIRouter()


def get_birthday_booking_service(session: Session = Depends(get_db_session)) -> BirthdayBookingService:
    return BirthdayBookingService(session=session)


@router.get(
    '/birthday-slots',
    response_model=BirthdaySlotAvailabilityResponse,
    responses={401: {'model': ErrorResponse}, 403: {'model': ErrorResponse}, 404: {'model': ErrorResponse}},
)
def get_birthday_slot_availability(
    branch_id: str = Query(min_length=1, max_length=32),
    booking_date: date = Query(alias='bookingDate'),
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdaySlotAvailabilityResponse:
    return service.availability(branch_id=branch_id, booking_date=booking_date, access=access)


@router.post(
    '/birthday-bookings/confirm',
    response_model=BirthdayBookingResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
    },
)
def confirm_birthday_booking(
    payload: BirthdayBookingConfirmRequest,
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayBookingResponse:
    return service.confirm(payload, access=access)


@router.delete(
    '/birthday-bookings/{booking_id}',
    status_code=status.HTTP_204_NO_CONTENT,
    responses={401: {'model': ErrorResponse}, 403: {'model': ErrorResponse}, 404: {'model': ErrorResponse}},
)
def cancel_birthday_booking(
    booking_id: str,
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> Response:
    service.cancel(booking_id, access=access)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post(
    '/birthday-slots/block',
    response_model=BirthdaySlotBlockResponse,
    responses={401: {'model': ErrorResponse}, 403: {'model': ErrorResponse}, 404: {'model': ErrorResponse}, 409: {'model': ErrorResponse}},
)
def block_birthday_slot(
    payload: BirthdaySlotBlockRequest,
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdaySlotBlockResponse:
    return service.block_slot(payload, access=access)


@router.delete(
    '/birthday-slots/block/{block_id}',
    status_code=status.HTTP_204_NO_CONTENT,
    responses={401: {'model': ErrorResponse}, 403: {'model': ErrorResponse}, 404: {'model': ErrorResponse}},
)
def unblock_birthday_slot(
    block_id: str,
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> Response:
    service.unblock_slot(block_id, access=access)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
