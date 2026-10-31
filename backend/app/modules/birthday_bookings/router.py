from datetime import date

from fastapi import APIRouter, Depends, Path, Query
from sqlalchemy.orm import Session

from ...core.database.session import get_db_session
from ...core.exceptions.schemas import ErrorResponse
from ..admin_leads.branch_scope import AdminLeadAccess, get_admin_lead_access
from .schemas import (
    BirthdayAuditEvent,
    BirthdayStaffRequestCreate,
    BirthdayStaffRequestResponse,
    BirthdayReservationRescheduleRequest,
    BirthdayTimelineResponse,
    BirthdayBookingCatalogResponse,
    BirthdayBookingConfirmRequest,
    BirthdayReservationReleaseRequest,
    BirthdayReservationResponse,
    BirthdaySlotBlockRequest,
)
from .payment_schemas import (
    BirthdayManualPaymentRequest,
    BirthdayManualPaymentResponse,
    BirthdayManualRefundRequest,
    BirthdayManualRefundResponse,
)
from .service import BirthdayBookingService

router = APIRouter()


def get_birthday_booking_service(
    session: Session = Depends(get_db_session),
) -> BirthdayBookingService:
    return BirthdayBookingService(session)


@router.get('/birthday-bookings/audit', response_model=list[BirthdayAuditEvent])
def get_birthday_booking_audit(
    branchId: str | None = Query(default=None, min_length=1, max_length=32),
    limit: int = Query(default=100, ge=1, le=200),
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> list[BirthdayAuditEvent]:
    return service.list_audit_events(access=access, branch_id=branchId, limit=limit)


@router.get(
    '/birthday-bookings/catalog',
    response_model=BirthdayBookingCatalogResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
    },
)
def get_birthday_booking_catalog(
    branchId: str | None = Query(default=None, min_length=1, max_length=32),
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayBookingCatalogResponse:
    return service.catalog(branch_id=branchId, access=access)


@router.post(
    '/birthday-bookings/confirm',
    response_model=BirthdayReservationResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
    },
)
def confirm_birthday_booking(
    payload: BirthdayBookingConfirmRequest,
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayReservationResponse:
    return service.confirm(payload, access=access)


@router.post(
    '/birthday-slots/block',
    response_model=BirthdayReservationResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
    },
)
def block_birthday_slot(
    payload: BirthdaySlotBlockRequest,
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayReservationResponse:
    return service.block(payload, access=access)


@router.post(
    '/birthday-reservations/{reservation_id}/release',
    response_model=BirthdayReservationResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
    },
)
def release_birthday_reservation(
    payload: BirthdayReservationReleaseRequest,
    reservation_id: str = Path(min_length=1, max_length=32),
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayReservationResponse:
    return service.release(reservation_id, payload, access=access)


@router.post(
    '/birthday-requests/{request_id}/manual-payments',
    response_model=BirthdayManualPaymentResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
        503: {'model': ErrorResponse},
    },
)
def record_manual_birthday_payment(
    payload: BirthdayManualPaymentRequest,
    request_id: str = Path(min_length=1, max_length=32),
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayManualPaymentResponse:
    return service.record_manual_payment(request_id, payload, access=access)


@router.get(
    '/birthday-bookings/timeline',
    response_model=BirthdayTimelineResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
    },
)
def get_birthday_timeline(
    branchId: str = Query(min_length=1, max_length=32),
    bookingDate: date = Query(alias='date'),
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayTimelineResponse:
    return service.timeline(branch_id=branchId, booking_date=bookingDate, access=access)


@router.post(
    '/birthday-reservations/{reservation_id}/reschedule',
    response_model=BirthdayReservationResponse,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        404: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
    },
)
def reschedule_birthday_reservation(
    payload: BirthdayReservationRescheduleRequest,
    reservation_id: str = Path(min_length=1, max_length=32),
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayReservationResponse:
    return service.reschedule(reservation_id, payload, access=access)


@router.post(
    '/birthday-requests',
    response_model=BirthdayStaffRequestResponse,
    status_code=201,
    responses={
        401: {'model': ErrorResponse},
        403: {'model': ErrorResponse},
        409: {'model': ErrorResponse},
        422: {'model': ErrorResponse},
    },
)
def create_staff_birthday_request(
    payload: BirthdayStaffRequestCreate,
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayStaffRequestResponse:
    return service.create_staff_request(payload, access=access)



@router.post('/birthday-requests/{request_id}/manual-refunds', response_model=BirthdayManualRefundResponse)
def record_manual_birthday_refund(
    payload: BirthdayManualRefundRequest,
    request_id: str = Path(min_length=1, max_length=32),
    access: AdminLeadAccess = Depends(get_admin_lead_access),
    service: BirthdayBookingService = Depends(get_birthday_booking_service),
) -> BirthdayManualRefundResponse:
    return service.record_manual_refund(request_id, payload, access=access)
