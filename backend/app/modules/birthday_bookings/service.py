from __future__ import annotations

from datetime import UTC, date, datetime, time, timedelta
import hashlib
import json

from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ...core.config.settings import get_settings
from ...core.exceptions.http import DomainHTTPException, NotFoundException
from ...db.models.birthday_booking_audit import BirthdayBookingAudit
from ...db.models.birthday_booking_command import BirthdayBookingCommand
from ...db.models.birthday_booking_room import BirthdayBookingRoom
from ...db.models.birthday_booking_slot import BirthdayBookingSlot
from ...db.models.admin_user import AdminUser
from ...db.models.birthday_payment_fact import BirthdayPaymentFact
from ...db.models.birthday_refund_fact import BirthdayRefundFact
from ...db.models.birthday_refund_audit import BirthdayRefundAudit
from ...db.models.birthday_request_audit import BirthdayRequestAudit
from ...db.models.birthday_payment_audit import BirthdayPaymentAudit
from ...db.models.birthday_package import BirthdayPackage
from ...db.models.birthday_request import BirthdayRequest
from ...db.models.birthday_slot_reservation import BirthdaySlotReservation
from ...db.models.branch import Branch
from ...core.time.business_time import business_today
from ..admin_leads.branch_scope import AdminLeadAccess
from ..leads.constants import ACTIVE_BIRTHDAY_LEAD_STATUSES
from .intervals import (
    BUSINESS_TZ,
    ensure_not_in_past,
    ensure_within_working_hours,
    parse_start_time,
    window_from_slot,
    window_from_start,
)
from .schemas import (
    BirthdayAuditEvent,
    BirthdayStaffRequestCreate,
    BirthdayStaffRequestResponse,
    BirthdayReservationRescheduleRequest,
    BirthdayTimelineReservation,
    BirthdayTimelineResponse,
    BirthdayTimelineRoom,
    BirthdayBookingCatalogBranch,
    BirthdayBookingCatalogPackage,
    BirthdayBookingCatalogResponse,
    BirthdayBookingCatalogRoom,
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

BOOKING_ROLES = {'super_admin', 'sales_manager'}
BLOCK_ROLES = {'super_admin', 'sales_manager'}
CLIENT_DATA_ROLES = {'super_admin', 'sales_manager'}


ROOM_OVERLAP_CONSTRAINT = 'ex_birthday_reservations_room_overlap'


def _as_business_time(value: datetime) -> datetime:
    """Return timeline timestamps with an explicit Asia/Almaty offset.

    PostgreSQL preserves timezone information, while SQLite intentionally used by
    endpoint tests returns naive values.  The public contract must not vary by
    database driver, so naive persisted values are interpreted as business-local
    time and aware values are normalized to the same timezone.
    """
    if value.tzinfo is None:
        return value.replace(tzinfo=BUSINESS_TZ)
    return value.astimezone(BUSINESS_TZ)


class BirthdayBookingService:
    """The only FastAPI writer for canonical birthday reservations."""

    def __init__(self, session: Session) -> None:
        self.session = session

    def confirm(
        self,
        payload: BirthdayBookingConfirmRequest,
        *,
        access: AdminLeadAccess,
    ) -> BirthdayReservationResponse:
        self._ensure_enabled()
        self._require_role(access, BOOKING_ROLES)
        request_hash = self._hash_payload(payload.model_dump(mode='json'))
        response: BirthdayReservationResponse | None = None
        conflict: DomainHTTPException | None = None

        with self.session.begin_nested():
            branch, request = self._request_for_update(payload.requestId, access)
            self._ensure_buffer_occupancy(branch)
            command, created = self._get_or_create_command(
                operation='confirm',
                idempotency_key=payload.idempotencyKey,
                request_hash=request_hash,
                admin_user_id=access.admin_user.id,
            )
            if not created:
                response = self._command_response(command)
            else:
                if request.status not in ACTIVE_BIRTHDAY_LEAD_STATUSES:
                    raise DomainHTTPException(
                        code='birthday_request_not_bookable',
                        message='This birthday request cannot be confirmed.',
                        status_code=409,
                    )
                unallocated_refund = self.session.scalar(
                    select(func.count()).select_from(BirthdayRefundFact).where(
                        BirthdayRefundFact.birthday_request_id == request.id,
                        BirthdayRefundFact.payment_fact_id.is_(None),
                    )
                )
                if unallocated_refund:
                    raise DomainHTTPException(
                        code='birthday_refund_allocation_required',
                        message='Existing refunds must be reconciled before confirming this booking.',
                        status_code=409,
                    )
                unclassified_payment = self.session.scalar(
                    select(func.count()).select_from(BirthdayPaymentFact).where(
                        BirthdayPaymentFact.birthday_request_id == request.id,
                        BirthdayPaymentFact.payment_kind.is_(None),
                    )
                )
                if unclassified_payment:
                    raise DomainHTTPException(
                        code='birthday_payment_reconciliation_required',
                        message='Existing payments must be reconciled before confirming this booking.',
                        status_code=409,
                    )
                initial_deposit = self.session.scalar(
                    select(BirthdayPaymentFact)
                    .where(
                        BirthdayPaymentFact.birthday_request_id == request.id,
                        BirthdayPaymentFact.payment_kind == 'initial_deposit',
                        BirthdayPaymentFact.source == 'manager_manual',
                    )
                    .with_for_update()
                )
                deposit_refunds = (
                    self._refund_total_for_payment(initial_deposit.id)
                    if initial_deposit is not None else 0
                )
                if initial_deposit is None or initial_deposit.amount_kzt - deposit_refunds < 10000:
                    raise DomainHTTPException(
                        code='birthday_prepayment_required',
                        message='A non-refunded 10,000 KZT initial deposit is required before booking.',
                        status_code=409,
                    )
                room = self.session.scalar(
                    select(BirthdayBookingRoom).where(
                        BirthdayBookingRoom.id == payload.roomId,
                        BirthdayBookingRoom.branch_id == branch.id,
                        BirthdayBookingRoom.is_active.is_(True),
                    )
                )
                slot = self._active_slot(payload.slotId) if payload.slotId else None
                package = self.session.scalar(
                    select(BirthdayPackage).where(
                        BirthdayPackage.id == payload.packageId,
                        BirthdayPackage.branch_id == branch.id,
                        BirthdayPackage.is_active.is_(True),
                    )
                )
                if room is None:
                    raise DomainHTTPException(
                        code='room_not_configured',
                        message='The selected room is not configured for this branch.',
                        status_code=409,
                    )
                if package is None:
                    raise DomainHTTPException(
                        code='package_not_configured',
                        message='The selected birthday package is not configured for this branch.',
                        status_code=409,
                    )
                self._ensure_not_past(payload.bookingDate)
                if payload.startTime is not None:
                    starts_at, ends_at = window_from_start(
                        payload.bookingDate, parse_start_time(payload.startTime)
                    )
                else:
                    if slot is None:
                        raise DomainHTTPException(
                            code='slot_not_configured',
                            message='The selected slot is not configured.',
                            status_code=409,
                        )
                    starts_at, ends_at = window_from_slot(
                        payload.bookingDate, slot.starts_at, slot.ends_at
                    )
                ensure_within_working_hours(starts_at, ends_at, branch.working_hours)
                ensure_not_in_past(starts_at)
                existing_request_booking = self.session.scalar(
                    select(BirthdaySlotReservation).where(
                        BirthdaySlotReservation.birthday_request_id == request.id,
                        BirthdaySlotReservation.released_at.is_(None),
                    ).with_for_update()
                )
                if existing_request_booking is not None:
                    raise DomainHTTPException(
                        code='request_already_booked',
                        message='This birthday request already has an active booking.',
                        status_code=409,
                    )

                occupied_ends_at = self._occupied_end(branch, ends_at)
                self._ensure_room_free(room.id, starts_at, occupied_ends_at)
                reservation = BirthdaySlotReservation(
                    kind='booking',
                    branch_id=branch.id,
                    booking_date=payload.bookingDate,
                    room_id=room.id,
                    slot_id=slot.id if slot else None,
                    starts_at=starts_at,
                    ends_at=ends_at,
                    occupied_ends_at=occupied_ends_at,
                    birthday_request_id=request.id,
                    package_id=package.id,
                    price_kzt=payload.agreedPriceKzt,
                    price_source='manager_agreed',
                    note=payload.note.strip() if payload.note else None,
                    created_by_admin_id=access.admin_user.id,
                )
                try:
                    with self.session.begin_nested():
                        self.session.add(reservation)
                        self.session.flush()
                except IntegrityError as error:
                    if ROOM_OVERLAP_CONSTRAINT in str(error.orig):
                        conflict = DomainHTTPException(
                            code='time_conflict',
                            message='The room is already booked for an overlapping time.',
                            status_code=409,
                        )
                    else:
                        conflict = DomainHTTPException(
                            code='slot_taken',
                            message='The selected birthday slot is already occupied.',
                            status_code=409,
                        )
                    self._complete_failed_command(command, conflict.code)
                else:
                    request.status = 'booked'
                    request.booked_at = datetime.now(UTC)
                    # The lead's package_price_snapshot remains the public
                    # catalog "from" value. These fields record the final
                    # manager-agreed amount for the booked request.
                    request.agreed_amount_tenge = payload.agreedPriceKzt
                    request.expected_amount_tenge = payload.agreedPriceKzt
                    response = self._reservation_response(reservation, status='confirmed')
                    self._complete_command(command, reservation, response)
                    self._add_audit(
                        reservation,
                        access.admin_user.id,
                        payload.idempotencyKey,
                        action='booking.confirmed',
                        after=self._audit_after(reservation, response),
                    )

        self.session.commit()
        if conflict is not None:
            raise conflict
        assert response is not None
        return response

    def create_staff_request(
        self,
        payload: BirthdayStaffRequestCreate,
        *,
        access: AdminLeadAccess,
    ) -> BirthdayStaffRequestResponse:
        """A request for a client who called or came in. Idempotent by key within the branch. Provenance is kept in
        `source` as crm:<staff id>; no consent is recorded."""
        self._ensure_enabled()
        self._require_role(access, BOOKING_ROLES)
        with self.session.begin_nested():
            branch_id = self._resolve_branch(access, payload.branchId)
            existing = self.session.scalar(
                select(BirthdayRequest).where(
                    BirthdayRequest.branch_id == branch_id,
                    BirthdayRequest.idempotency_key == payload.idempotencyKey,
                    BirthdayRequest.source.like('crm:%'),
                )
            )
            if existing is not None:
                return self._staff_request_response(existing)
            package = self.session.scalar(
                select(BirthdayPackage).where(
                    BirthdayPackage.id == payload.packageId,
                    BirthdayPackage.branch_id == branch_id,
                    BirthdayPackage.is_active.is_(True),
                )
            )
            if package is None:
                raise DomainHTTPException(
                    code='package_not_configured',
                    message='The selected birthday package is not configured for this branch.',
                    status_code=409,
                )
            request = BirthdayRequest(
                branch_id=branch_id,
                birthday_package_id=package.id,
                customer_name=payload.customerName.strip(),
                phone=payload.phone.strip(),
                child_name=payload.childName.strip() if payload.childName else None,
                child_age=payload.childAge,
                guest_count=payload.guestCount,
                requested_date=payload.requestedDate,
                contact_method='phone',
                notes=payload.notes.strip() if payload.notes else None,
                source=f'crm:{access.admin_user.id}'[:64],
                status='new',
                idempotency_key=payload.idempotencyKey,
                package_name_snapshot=package.name,
                package_price_snapshot=package.price_from,
            )
            self.session.add(request)
            self.session.flush()
            response = self._staff_request_response(request)
        self.session.commit()
        return response

    @staticmethod
    def _staff_request_response(request: BirthdayRequest) -> BirthdayStaffRequestResponse:
        return BirthdayStaffRequestResponse(
            id=request.id,
            status=request.status,
            branchId=request.branch_id,
            packageId=request.birthday_package_id,
            requestedDate=request.requested_date,
            guestCount=request.guest_count,
            source=request.source,
        )

    def block(
        self,
        payload: BirthdaySlotBlockRequest,
        *,
        access: AdminLeadAccess,
    ) -> BirthdayReservationResponse:
        self._ensure_enabled()
        self._require_role(access, BLOCK_ROLES)
        request_hash = self._hash_payload(payload.model_dump(mode='json'))
        response: BirthdayReservationResponse | None = None
        conflict: DomainHTTPException | None = None

        with self.session.begin_nested():
            branch = self._lock_branch(self._resolve_branch(access, payload.branchId))
            self._ensure_buffer_occupancy(branch)
            self._ensure_not_past(payload.bookingDate)
            command, created = self._get_or_create_command(
                operation='block',
                idempotency_key=payload.idempotencyKey,
                request_hash=request_hash,
                admin_user_id=access.admin_user.id,
            )
            if not created:
                response = self._command_response(command)
            else:
                room = self.session.scalar(
                    select(BirthdayBookingRoom).where(
                        BirthdayBookingRoom.id == payload.roomId,
                        BirthdayBookingRoom.branch_id == branch.id,
                        BirthdayBookingRoom.is_active.is_(True),
                    )
                )
                slot = self._active_slot(payload.slotId) if payload.slotId else None
                if room is None:
                    raise DomainHTTPException(
                        code='room_not_configured',
                        message='The selected room is not configured for this branch.',
                        status_code=409,
                    )
                if payload.startTime is not None:
                    block_starts_at, block_ends_at = window_from_start(
                        payload.bookingDate, parse_start_time(payload.startTime)
                    )
                else:
                    if slot is None:
                        raise DomainHTTPException(
                            code='slot_not_configured',
                            message='The selected slot is not configured.',
                            status_code=409,
                        )
                    block_starts_at, block_ends_at = window_from_slot(
                        payload.bookingDate, slot.starts_at, slot.ends_at
                    )
                ensure_within_working_hours(
                    block_starts_at, block_ends_at, branch.working_hours
                )
                ensure_not_in_past(block_starts_at)
                block_occupied_ends_at = self._occupied_end(branch, block_ends_at)
                self._ensure_room_free(room.id, block_starts_at, block_occupied_ends_at)
                reservation = BirthdaySlotReservation(
                    kind='block',
                    branch_id=branch.id,
                    booking_date=payload.bookingDate,
                    room_id=room.id,
                    slot_id=slot.id if slot else None,
                    starts_at=block_starts_at,
                    ends_at=block_ends_at,
                    occupied_ends_at=block_occupied_ends_at,
                    note=payload.reason.strip(),
                    created_by_admin_id=access.admin_user.id,
                )
                try:
                    with self.session.begin_nested():
                        self.session.add(reservation)
                        self.session.flush()
                except IntegrityError:
                    conflict = DomainHTTPException(
                        code='slot_taken',
                        message='The selected birthday slot is already occupied.',
                        status_code=409,
                    )
                    self._complete_failed_command(command, conflict.code)
                else:
                    response = self._reservation_response(reservation, status='blocked')
                    self._complete_command(command, reservation, response)
                    self._add_audit(
                        reservation,
                        access.admin_user.id,
                        payload.idempotencyKey,
                        action='booking.blocked',
                        after=self._audit_after(reservation, response),
                    )

        self.session.commit()
        if conflict is not None:
            raise conflict
        assert response is not None
        return response

    def release(
        self,
        reservation_id: str,
        payload: BirthdayReservationReleaseRequest,
        *,
        access: AdminLeadAccess,
    ) -> BirthdayReservationResponse:
        self._ensure_enabled()
        self._require_role(access, BOOKING_ROLES)
        request_hash = self._hash_payload(
            {'reservationId': reservation_id, **payload.model_dump(mode='json')}
        )
        with self.session.begin_nested():
            _, reservation = self._reservation_for_update(
                reservation_id, access, validate_operating_model=False, require_active=False,
            )
            command, created = self._get_or_create_command(
                operation='release',
                idempotency_key=payload.idempotencyKey,
                request_hash=request_hash,
                admin_user_id=access.admin_user.id,
            )
            if not created:
                response = self._command_response(command)
            else:
                if reservation.released_at is not None:
                    raise DomainHTTPException(
                        code='reservation_already_released',
                        message='The birthday reservation was already released.',
                        status_code=409,
                    )
                before = self._audit_before(reservation)
                reservation.released_at = datetime.now(UTC)
                reservation.released_by_admin_id = access.admin_user.id
                reservation.release_reason = payload.reason.strip() if payload.reason else None
                if reservation.birthday_request_id:
                    request = self.session.get(BirthdayRequest, reservation.birthday_request_id)
                    if request is not None and request.status in {'booked', 'confirmed', 'paid'}:
                        request.status = 'cancelled'
                        request.closed_at = request.closed_at or datetime.now(UTC)
                response = self._reservation_response(reservation, status='released')
                self._complete_command(command, reservation, response)
                self._add_audit(
                    reservation,
                    access.admin_user.id,
                    payload.idempotencyKey,
                    action='booking.released',
                    before=before,
                    after=self._audit_after(reservation, response),
                )

        self.session.commit()
        assert response is not None
        return response

    def reschedule(
        self,
        reservation_id: str,
        payload: BirthdayReservationRescheduleRequest,
        *,
        access: AdminLeadAccess,
    ) -> BirthdayReservationResponse:
        """Atomic move of one active reservation. The room check excludes the reservation's own old window."""
        self._ensure_enabled()
        self._require_role(access, BOOKING_ROLES)
        request_hash = self._hash_payload(
            {'reservationId': reservation_id, **payload.model_dump(mode='json')}
        )
        response: BirthdayReservationResponse | None = None
        with self.session.begin_nested():
            branch, reservation = self._reservation_for_update(reservation_id, access)
            self._ensure_buffer_occupancy(branch)
            command, created = self._get_or_create_command(
                operation='reschedule',
                idempotency_key=payload.idempotencyKey,
                request_hash=request_hash,
                admin_user_id=access.admin_user.id,
            )
            if not created:
                response = self._command_response(command)
            else:
                if reservation.released_at is not None:
                    raise DomainHTTPException(
                        code='reservation_already_released',
                        message='The birthday reservation was already released.',
                        status_code=409,
                    )
                booking_date = payload.bookingDate or reservation.booking_date
                room_id = payload.roomId or reservation.room_id
                room = self.session.scalar(
                    select(BirthdayBookingRoom).where(
                        BirthdayBookingRoom.id == room_id,
                        BirthdayBookingRoom.branch_id == branch.id,
                        BirthdayBookingRoom.is_active.is_(True),
                    )
                )
                if room is None:
                    raise DomainHTTPException(
                        code='room_not_configured',
                        message='The selected room is not configured for this branch.',
                        status_code=409,
                    )
                self._ensure_not_past(booking_date)
                starts_at, ends_at = window_from_start(
                    booking_date, parse_start_time(payload.startTime)
                )
                ensure_within_working_hours(starts_at, ends_at, branch.working_hours)
                ensure_not_in_past(starts_at)
                occupied_ends_at = self._occupied_end(branch, ends_at)
                self._ensure_room_free(
                    room.id, starts_at, occupied_ends_at, exclude_reservation_id=reservation.id
                )
                before = self._audit_before(reservation)
                reservation.booking_date = booking_date
                reservation.room_id = room.id
                reservation.starts_at = starts_at
                reservation.ends_at = ends_at
                reservation.occupied_ends_at = occupied_ends_at
                reservation.slot_id = None
                status = 'confirmed' if reservation.kind == 'booking' else 'blocked'
                response = self._reservation_response(reservation, status=status)
                self._complete_command(command, reservation, response)
                self._add_audit(
                    reservation,
                    access.admin_user.id,
                    payload.idempotencyKey,
                    action='booking.rescheduled',
                    before=before,
                    after=self._audit_after(reservation, response),
                )

        self.session.commit()
        assert response is not None
        return response

    def timeline(
        self,
        *,
        branch_id: str,
        booking_date: date,
        access: AdminLeadAccess,
    ) -> BirthdayTimelineResponse:
        """One business day for one branch: every room, every reservation with its exact interval, including released
        rows so the history is visible. Released rows do not occupy time."""
        self._require_role(access, BOOKING_ROLES)
        resolved_branch = self._resolve_branch(access, branch_id)
        self._ensure_crm_operating_model(resolved_branch)
        can_see_clients = access.admin_user.role in CLIENT_DATA_ROLES
        day_start = datetime.combine(booking_date, time(0), tzinfo=BUSINESS_TZ)
        day_end = day_start + timedelta(days=1)
        branch = self.session.scalar(
            select(Branch).where(Branch.id == resolved_branch, Branch.is_active.is_(True))
        )
        if branch is None:
            raise NotFoundException(code='branch_not_found', message='Branch was not found.')
        rooms = list(
            self.session.scalars(
                select(BirthdayBookingRoom)
                .where(BirthdayBookingRoom.branch_id == resolved_branch, BirthdayBookingRoom.is_active.is_(True))
                .order_by(BirthdayBookingRoom.display_order, BirthdayBookingRoom.id)
            ).all()
        )
        rows = self.session.execute(
            select(BirthdaySlotReservation, BirthdayRequest, BirthdayPackage, AdminUser)
            .outerjoin(BirthdayRequest, BirthdayRequest.id == BirthdaySlotReservation.birthday_request_id)
            .outerjoin(BirthdayPackage, BirthdayPackage.id == BirthdaySlotReservation.package_id)
            .outerjoin(AdminUser, AdminUser.id == BirthdaySlotReservation.created_by_admin_id)
            .where(
                BirthdaySlotReservation.branch_id == resolved_branch,
                BirthdaySlotReservation.starts_at < day_end,
                BirthdaySlotReservation.occupied_ends_at > day_start,
            )
            .order_by(BirthdaySlotReservation.starts_at, BirthdaySlotReservation.id)
        ).all()
        reservations: list[BirthdayTimelineReservation] = []
        for reservation, request, package, created_by in rows:
            paid_kzt = 0
            payment_status = 'unpaid'
            if reservation.birthday_request_id:
                has_unclassified_payment = self.session.scalar(
                    select(BirthdayPaymentFact.id).where(
                        BirthdayPaymentFact.birthday_request_id == reservation.birthday_request_id,
                        BirthdayPaymentFact.payment_kind.is_(None),
                    ).limit(1)
                ) is not None
                has_unallocated_refund = self.session.scalar(
                    select(BirthdayRefundFact.id).where(
                        BirthdayRefundFact.birthday_request_id == reservation.birthday_request_id,
                        BirthdayRefundFact.payment_fact_id.is_(None),
                    ).limit(1)
                ) is not None
                if has_unclassified_payment or has_unallocated_refund:
                    payment_status = 'unreconciled'
                else:
                    initial_deposit = self.session.scalar(
                        select(BirthdayPaymentFact).where(
                            BirthdayPaymentFact.birthday_request_id == reservation.birthday_request_id,
                            BirthdayPaymentFact.source == 'manager_manual',
                            BirthdayPaymentFact.payment_kind == 'initial_deposit',
                        )
                    )
                    if initial_deposit is not None:
                        paid_kzt = max(
                            0,
                            initial_deposit.amount_kzt
                            - self._refund_total_for_payment(initial_deposit.id),
                        )
                        if paid_kzt >= 10000:
                            payment_status = 'prepaid'
            if reservation.released_at is not None:
                status = 'released'
            elif reservation.kind == 'booking':
                status = 'confirmed'
            else:
                status = 'blocked'
            reservations.append(
                BirthdayTimelineReservation(
                    id=reservation.id,
                    kind=reservation.kind,
                    status=status,
                    roomId=reservation.room_id,
                    startsAt=_as_business_time(reservation.starts_at),
                    endsAt=_as_business_time(reservation.ends_at),
                    occupiedEndsAt=_as_business_time(reservation.occupied_ends_at),
                    slotId=reservation.slot_id,
                    packageName=package.name if package is not None else None,
                    priceKzt=reservation.price_kzt,
                    priceSource=reservation.price_source,
                    paidKzt=paid_kzt,
                    paymentStatus=payment_status,
                    note=reservation.note,
                    requestId=reservation.birthday_request_id,
                    customerName=request.customer_name if (request is not None and can_see_clients) else None,
                    customerPhone=request.phone if (request is not None and can_see_clients) else None,
                    createdByAdminId=reservation.created_by_admin_id,
                    createdByName=created_by.full_name if created_by is not None else None,
                )
            )
        return BirthdayTimelineResponse(
            branchId=resolved_branch,
            date=booking_date,
            bufferMinutes=branch.booking_buffer_minutes or 0,
            bufferStatus=self._buffer_status(branch),
            rooms=[BirthdayTimelineRoom(id=room.id, name=room.name) for room in rooms],
            reservations=reservations,
        )

    def catalog(
        self,
        *,
        branch_id: str | None,
        access: AdminLeadAccess,
    ) -> BirthdayBookingCatalogResponse:
        """Read-only booking catalog scoped by the authenticated staff actor."""
        self._require_role(access, BOOKING_ROLES)
        resolved_branch = access.resolve_requested_branch(branch_id)
        self._ensure_crm_operating_model(resolved_branch)
        branches_statement = select(Branch).where(Branch.is_active.is_(True))
        if resolved_branch is not None:
            branches_statement = branches_statement.where(Branch.id == resolved_branch)
        branches = list(
            self.session.scalars(
                branches_statement.order_by(Branch.display_order, Branch.name, Branch.id)
            ).all()
        )
        if resolved_branch is not None and not branches:
            raise NotFoundException(code='branch_not_found', message='Branch was not found.')
        branch_ids = [branch.id for branch in branches]
        rooms = []
        packages = []
        if branch_ids:
            rooms = list(
                self.session.scalars(
                    select(BirthdayBookingRoom)
                    .where(
                        BirthdayBookingRoom.branch_id.in_(branch_ids),
                        BirthdayBookingRoom.is_active.is_(True),
                    )
                    .order_by(
                        BirthdayBookingRoom.branch_id,
                        BirthdayBookingRoom.display_order,
                        BirthdayBookingRoom.name,
                        BirthdayBookingRoom.id,
                    )
                ).all()
            )
            packages = list(
                self.session.scalars(
                    select(BirthdayPackage)
                    .where(
                        BirthdayPackage.branch_id.in_(branch_ids),
                        BirthdayPackage.is_active.is_(True),
                    )
                    .order_by(
                        BirthdayPackage.branch_id,
                        BirthdayPackage.display_order,
                        BirthdayPackage.name,
                        BirthdayPackage.id,
                    )
                ).all()
            )
        return BirthdayBookingCatalogResponse(
            branches=[
                BirthdayBookingCatalogBranch(
                    id=branch.id,
                    slug=branch.slug,
                    name=branch.name,
                    city=branch.city,
                    workingHours=branch.working_hours,
                    bufferMinutes=branch.booking_buffer_minutes or 0,
                    bufferStatus=self._buffer_status(branch),
                )
                for branch in branches
            ],
            rooms=[
                BirthdayBookingCatalogRoom(id=room.id, branchId=room.branch_id, name=room.name)
                for room in rooms
            ],
            packages=[
                BirthdayBookingCatalogPackage(
                    id=package.id,
                    branchId=package.branch_id,
                    name=package.name,
                    priceFrom=package.price_from,
                    priceLabel=package.price_label,
                    guestCapacityLabel=package.guest_capacity_label,
                )
                for package in packages
            ],
        )

    def list_audit_events(
        self,
        *,
        access: AdminLeadAccess,
        branch_id: str | None = None,
        limit: int = 100,
    ) -> list[BirthdayAuditEvent]:
        self._require_role(access, {'super_admin'})
        resolved_branch_id = access.resolve_requested_branch(branch_id)
        events: list[BirthdayAuditEvent] = []

        booking_query = (
            select(BirthdayBookingAudit, BirthdaySlotReservation.birthday_request_id, AdminUser.full_name)
            .join(BirthdaySlotReservation, BirthdaySlotReservation.id == BirthdayBookingAudit.reservation_id)
            .join(AdminUser, AdminUser.id == BirthdayBookingAudit.admin_user_id)
            .order_by(BirthdayBookingAudit.created_at.desc(), BirthdayBookingAudit.id.desc())
            .limit(limit)
        )
        payment_query = (
            select(BirthdayPaymentAudit, AdminUser.full_name)
            .join(AdminUser, AdminUser.id == BirthdayPaymentAudit.admin_user_id)
            .order_by(BirthdayPaymentAudit.created_at.desc(), BirthdayPaymentAudit.id.desc())
            .limit(limit)
        )
        refund_query = (
            select(BirthdayRefundAudit, AdminUser.full_name)
            .join(AdminUser, AdminUser.id == BirthdayRefundAudit.admin_user_id)
            .order_by(BirthdayRefundAudit.created_at.desc(), BirthdayRefundAudit.id.desc())
            .limit(limit)
        )
        request_query = (
            select(BirthdayRequestAudit, AdminUser.full_name)
            .join(AdminUser, AdminUser.id == BirthdayRequestAudit.admin_user_id)
            .order_by(BirthdayRequestAudit.created_at.desc(), BirthdayRequestAudit.id.desc())
            .limit(limit)
        )
        if resolved_branch_id is not None:
            booking_query = booking_query.where(BirthdayBookingAudit.branch_id == resolved_branch_id)
            payment_query = payment_query.where(BirthdayPaymentAudit.branch_id == resolved_branch_id)
            refund_query = refund_query.where(BirthdayRefundAudit.branch_id == resolved_branch_id)
            request_query = request_query.where(BirthdayRequestAudit.branch_id == resolved_branch_id)

        for audit, request_id, actor_name in self.session.execute(booking_query):
            events.append(BirthdayAuditEvent(
                id=audit.id,
                action=audit.action,
                entityType='booking',
                entityId=audit.reservation_id,
                requestId=request_id,
                reservationId=audit.reservation_id,
                branchId=audit.branch_id,
                actorId=audit.admin_user_id,
                actorName=actor_name,
                createdAt=audit.created_at,
                before=audit.before_json,
                after=audit.after_json,
            ))

        for audit, actor_name in self.session.execute(payment_query):
            after = {
                key: value for key, value in (audit.after_json or {}).items()
                if key in {'paymentFactId', 'requestId', 'branchId', 'amountKzt', 'paymentKind', 'method', 'receivedAt', 'source'}
            }
            events.append(BirthdayAuditEvent(
                id=audit.id,
                action=audit.action,
                entityType='payment',
                entityId=audit.birthday_request_id,
                requestId=audit.birthday_request_id,
                branchId=audit.branch_id,
                actorId=audit.admin_user_id,
                actorName=actor_name,
                createdAt=audit.created_at,
                after=after,
            ))

        for audit, actor_name in self.session.execute(refund_query):
            after = {
                key: value for key, value in (audit.after_json or {}).items()
                if key in {'id', 'requestId', 'paymentFactId', 'amountKzt', 'method', 'refundedAt', 'reason', 'source', 'createdAt'}
            }
            events.append(BirthdayAuditEvent(
                id=audit.id,
                action=audit.action,
                entityType='refund',
                entityId=audit.birthday_request_id,
                requestId=audit.birthday_request_id,
                branchId=audit.branch_id,
                actorId=audit.admin_user_id,
                actorName=actor_name,
                createdAt=audit.created_at,
                after=after,
            ))

        for audit, actor_name in self.session.execute(request_query):
            events.append(BirthdayAuditEvent(
                id=audit.id,
                action=audit.action,
                entityType='lead',
                entityId=audit.birthday_request_id,
                requestId=audit.birthday_request_id,
                branchId=audit.branch_id,
                actorId=audit.admin_user_id,
                actorName=actor_name,
                createdAt=audit.created_at,
                before=audit.before_json,
                after=audit.after_json,
            ))

        events.sort(key=lambda event: (event.createdAt, event.id), reverse=True)
        return events[:limit]

    def record_manual_payment(
        self,
        request_id: str,
        payload: BirthdayManualPaymentRequest,
        *,
        access: AdminLeadAccess,
    ) -> BirthdayManualPaymentResponse:
        """Record manager evidence without changing booking or lead status."""
        self._ensure_enabled()
        self._require_role(access, BOOKING_ROLES)
        received_at = payload.receivedAt or datetime.now(UTC)
        if received_at.tzinfo is None:
            received_at = received_at.replace(tzinfo=UTC)
        request_hash = self._hash_payload(
            {
                'requestId': request_id,
                'amountKzt': payload.amountKzt,
                'paymentKind': payload.paymentKind,
                'method': payload.method,
                'receivedAt': (
                    received_at.astimezone(UTC).isoformat()
                    if payload.receivedAt is not None
                    else None
                ),
                'note': payload.note.strip() if payload.note else None,
            }
        )
        with self.session.begin_nested():
            _, request = self._request_for_update(request_id, access)
            if request.status not in ACTIVE_BIRTHDAY_LEAD_STATUSES:
                raise DomainHTTPException(
                    code='birthday_request_not_payable',
                    message='A manual payment cannot be recorded for this request.',
                    status_code=409,
                )
            existing = self.session.scalar(
                select(BirthdayPaymentFact)
                .where(
                    BirthdayPaymentFact.recorded_by_admin_id == access.admin_user.id,
                    BirthdayPaymentFact.idempotency_key == payload.idempotencyKey,
                )
                .with_for_update()
            )
            if existing is not None:
                if existing.request_hash != request_hash:
                    raise DomainHTTPException(
                        code='idempotency_conflict',
                        message='The idempotency key is bound to a different payment fact.',
                        status_code=409,
                    )
                return self._manual_payment_response(existing)

            if payload.paymentKind == 'initial_deposit':
                unclassified_payment = self.session.scalar(
                    select(func.count()).select_from(BirthdayPaymentFact).where(
                        BirthdayPaymentFact.birthday_request_id == request.id,
                        BirthdayPaymentFact.payment_kind.is_(None),
                    )
                )
                if unclassified_payment:
                    raise DomainHTTPException(
                        code='birthday_payment_reconciliation_required',
                        message='Existing payments must be reconciled before recording an initial deposit.',
                        status_code=409,
                    )
                unallocated_refund = self.session.scalar(
                    select(func.count()).select_from(BirthdayRefundFact).where(
                        BirthdayRefundFact.birthday_request_id == request.id,
                        BirthdayRefundFact.payment_fact_id.is_(None),
                    )
                )
                if unallocated_refund:
                    raise DomainHTTPException(
                        code='birthday_refund_allocation_required',
                        message='Existing refunds must be reconciled before recording an initial deposit.',
                        status_code=409,
                    )
                existing_deposit = self.session.scalar(
                    select(BirthdayPaymentFact.id).where(
                        BirthdayPaymentFact.birthday_request_id == request.id,
                        BirthdayPaymentFact.payment_kind == 'initial_deposit',
                    )
                )
                if existing_deposit is not None:
                    raise DomainHTTPException(
                        code='birthday_initial_deposit_already_recorded',
                        message='An initial deposit has already been recorded for this request.',
                        status_code=409,
                    )

            fact = BirthdayPaymentFact(
                birthday_request_id=request.id,
                amount_kzt=payload.amountKzt,
                payment_kind=payload.paymentKind,
                method=payload.method,
                received_at=received_at.astimezone(UTC),
                recorded_by_admin_id=access.admin_user.id,
                source='manager_manual',
                idempotency_key=payload.idempotencyKey,
                request_hash=request_hash,
                note=payload.note.strip() if payload.note else None,
            )
            try:
                self.session.add(fact)
                self.session.flush()
            except IntegrityError:
                existing = self.session.scalar(
                    select(BirthdayPaymentFact)
                    .where(
                        BirthdayPaymentFact.recorded_by_admin_id == access.admin_user.id,
                        BirthdayPaymentFact.idempotency_key == payload.idempotencyKey,
                    )
                    .with_for_update()
                )
                if existing is None or existing.request_hash != request_hash:
                    raise DomainHTTPException(
                        code='idempotency_unavailable',
                        message='The payment fact could not be safely retried.',
                        status_code=503,
                    )
                return self._manual_payment_response(existing)
            self.session.add(
                BirthdayPaymentAudit(
                    birthday_payment_fact_id=fact.id,
                    birthday_request_id=request.id,
                    branch_id=request.branch_id,
                    admin_user_id=access.admin_user.id,
                    action='payment.recorded',
                    idempotency_key=payload.idempotencyKey,
                    after_json={
                        'paymentFactId': fact.id,
                        'requestId': request.id,
                        'branchId': request.branch_id,
                        'amountKzt': fact.amount_kzt,
                        'paymentKind': fact.payment_kind,
                        'method': fact.method,
                        'receivedAt': fact.received_at.isoformat(),
                        'source': fact.source,
                        'recordedByAdminId': access.admin_user.id,
                    },
                )
            )
            response = self._manual_payment_response(fact)

        self.session.commit()
        return response

    def _refund_total(self, request_id: str) -> int:
        amount = self.session.scalar(
            select(func.coalesce(func.sum(BirthdayRefundFact.amount_kzt), 0)).where(
                BirthdayRefundFact.birthday_request_id == request_id,
            )
        )
        return int(amount or 0)

    def _refund_total_for_payment(self, payment_fact_id: str) -> int:
        amount = self.session.scalar(
            select(func.coalesce(func.sum(BirthdayRefundFact.amount_kzt), 0)).where(
                BirthdayRefundFact.payment_fact_id == payment_fact_id,
            )
        )
        return int(amount or 0)

    @staticmethod
    def _manual_refund_response(fact: BirthdayRefundFact) -> BirthdayManualRefundResponse:
        return BirthdayManualRefundResponse(
            id=fact.id,
            requestId=fact.birthday_request_id,
            paymentFactId=fact.payment_fact_id,
            amountKzt=fact.amount_kzt,
            method=fact.method,
            refundedAt=fact.refunded_at,
            recordedByAdminId=fact.recorded_by_admin_id,
            reason=fact.reason,
            source='manager_manual',
            idempotencyKey=fact.idempotency_key,
            createdAt=fact.created_at,
        )

    def record_manual_refund(
        self,
        request_id: str,
        payload: BirthdayManualRefundRequest,
        *,
        access: AdminLeadAccess,
    ) -> BirthdayManualRefundResponse:
        """Record an already completed refund; never move money or change a booking."""
        self._ensure_enabled()
        self._require_role(access, BOOKING_ROLES)
        refunded_at = payload.refundedAt
        if refunded_at is not None:
            if refunded_at.tzinfo is None:
                refunded_at = refunded_at.replace(tzinfo=UTC)
            refunded_at = refunded_at.astimezone(UTC)
        # Hash the submitted timestamp, not the generated default: omitted timestamps
        # must remain retryable while the first fact retains its actual server time.
        request_hash = self._hash_payload({
            **payload.model_dump(mode='json', exclude={'idempotencyKey', 'refundedAt'}),
            'requestId': request_id,
            'refundedAt': refunded_at.isoformat() if refunded_at else None,
        })
        with self.session.begin_nested():
            # Payments and confirmation take this same lock. Keep the total checks
            # after acquiring it so concurrent refunds observe committed predecessors.
            _, request = self._request_for_update(request_id, access)
            existing = self.session.scalar(
                select(BirthdayRefundFact).where(
                    BirthdayRefundFact.recorded_by_admin_id == access.admin_user.id,
                    BirthdayRefundFact.idempotency_key == payload.idempotencyKey,
                )
            )
            if existing is not None:
                if existing.request_hash != request_hash:
                    raise DomainHTTPException(
                        code='idempotency_conflict',
                        message='The key is bound to a different refund fact.',
                        status_code=409,
                    )
                return self._manual_refund_response(existing)
            unallocated_refund = self.session.scalar(
                select(func.count()).select_from(BirthdayRefundFact).where(
                    BirthdayRefundFact.birthday_request_id == request_id,
                    BirthdayRefundFact.payment_fact_id.is_(None),
                )
            )
            if unallocated_refund:
                raise DomainHTTPException(
                    code='birthday_refund_allocation_required',
                    message='Existing refunds must be reconciled before recording another refund.',
                    status_code=409,
                )
            payment = self.session.scalar(
                select(BirthdayPaymentFact).where(
                    BirthdayPaymentFact.id == payload.paymentFactId,
                    BirthdayPaymentFact.birthday_request_id == request_id,
                    BirthdayPaymentFact.source == 'manager_manual',
                ).with_for_update()
            )
            if payment is None:
                raise DomainHTTPException(
                    code='birthday_refund_payment_not_found',
                    message='The payment fact was not found for this request.',
                    status_code=409,
                )
            if payment.payment_kind is None:
                raise DomainHTTPException(
                    code='birthday_payment_reconciliation_required',
                    message='Reconcile this payment before recording a refund.',
                    status_code=409,
                )
            if payment.payment_kind == 'initial_deposit':
                active_booking = self.session.scalar(
                    select(BirthdaySlotReservation.id).where(
                        BirthdaySlotReservation.birthday_request_id == request_id,
                        BirthdaySlotReservation.kind == 'booking',
                        BirthdaySlotReservation.released_at.is_(None),
                    )
                    .limit(1)
                    .with_for_update()
                )
                if active_booking is not None:
                    raise DomainHTTPException(
                        code='birthday_booking_cancellation_required',
                        message='Cancel the booking and release its room before refunding the initial deposit.',
                        status_code=409,
                    )
                booking_reservation = self.session.scalar(
                    select(BirthdaySlotReservation.id).where(
                        BirthdaySlotReservation.birthday_request_id == request_id,
                        BirthdaySlotReservation.kind == 'booking',
                    ).limit(1)
                )
                booking_status_needs_cancellation = request.status in {'booked', 'confirmed', 'paid'}
                unreleased_booking_status = (
                    booking_reservation is not None
                    and request.status not in {'cancelled', 'completed'}
                )
                if booking_status_needs_cancellation or unreleased_booking_status:
                    raise DomainHTTPException(
                        code='birthday_booking_cancellation_required',
                        message='Cancel the booking before refunding the initial deposit.',
                        status_code=409,
                    )
            if self._refund_total_for_payment(payment.id) + payload.amountKzt > payment.amount_kzt:
                raise DomainHTTPException(
                    code='birthday_refund_exceeds_paid',
                    message='Recorded refunds cannot exceed the selected payment fact.',
                    status_code=409,
                )
            fact = BirthdayRefundFact(
                birthday_request_id=request_id,
                payment_fact_id=payment.id,
                amount_kzt=payload.amountKzt,
                method=payload.method,
                refunded_at=refunded_at or datetime.now(UTC),
                recorded_by_admin_id=access.admin_user.id,
                source='manager_manual',
                idempotency_key=payload.idempotencyKey,
                request_hash=request_hash,
                reason=payload.reason,
            )
            try:
                with self.session.begin_nested():
                    self.session.add(fact)
                    self.session.flush()
            except IntegrityError as exc:
                # A key used concurrently on another request is still actor scoped.
                raise DomainHTTPException(
                    code='idempotency_conflict',
                    message='The key is bound to another refund fact.',
                    status_code=409,
                ) from exc
            response = self._manual_refund_response(fact)
            self.session.add(
                BirthdayRefundAudit(
                    birthday_refund_fact_id=fact.id,
                    birthday_request_id=request_id,
                    branch_id=request.branch_id,
                    admin_user_id=access.admin_user.id,
                    action='refund.recorded',
                    idempotency_key=payload.idempotencyKey,
                    after_json=response.model_dump(mode='json'),
                )
            )
        self.session.commit()
        return response

    def _get_or_create_command(
        self,
        *,
        operation: str,
        idempotency_key: str,
        request_hash: str,
        admin_user_id: str,
    ) -> tuple[BirthdayBookingCommand, bool]:
        existing = self.session.scalar(
            select(BirthdayBookingCommand)
            .where(
                BirthdayBookingCommand.admin_user_id == admin_user_id,
                BirthdayBookingCommand.operation == operation,
                BirthdayBookingCommand.idempotency_key == idempotency_key,
            )
            .with_for_update()
        )
        if existing is not None:
            self._assert_command_hash(existing, request_hash)
            if existing.status == 'succeeded':
                return existing, False
            if existing.status == 'failed':
                raise DomainHTTPException(
                    code=existing.error_code or 'booking_command_failed',
                    message='The same booking command previously failed.',
                    status_code=409,
                )
            raise DomainHTTPException(
                code='idempotency_in_progress',
                message='The same booking command is still in progress.',
                status_code=409,
            )
        try:
            with self.session.begin_nested():
                command = BirthdayBookingCommand(
                    admin_user_id=admin_user_id,
                    operation=operation,
                    idempotency_key=idempotency_key,
                    request_hash=request_hash,
                )
                self.session.add(command)
                self.session.flush()
        except IntegrityError:
            existing = self.session.scalar(
                select(BirthdayBookingCommand)
                .where(
                    BirthdayBookingCommand.admin_user_id == admin_user_id,
                    BirthdayBookingCommand.operation == operation,
                    BirthdayBookingCommand.idempotency_key == idempotency_key,
                )
                .with_for_update()
            )
            if existing is None:
                raise DomainHTTPException(
                    code='idempotency_unavailable',
                    message='The booking command could not be safely retried.',
                    status_code=503,
                )
            self._assert_command_hash(existing, request_hash)
            if existing.status == 'succeeded':
                return existing, False
            raise DomainHTTPException(
                code='idempotency_in_progress',
                message='The same booking command is still in progress.',
                status_code=409,
            )
        return command, True

    @staticmethod
    def _assert_command_hash(command: BirthdayBookingCommand, request_hash: str) -> None:
        if command.request_hash != request_hash:
            raise DomainHTTPException(
                code='idempotency_conflict',
                message='The idempotency key is bound to a different command.',
                status_code=409,
            )

    @staticmethod
    def _complete_command(
        command: BirthdayBookingCommand,
        reservation: BirthdaySlotReservation,
        response: BirthdayReservationResponse,
    ) -> None:
        command.status = 'succeeded'
        command.reservation_id = reservation.id
        command.response_json = response.model_dump(mode='json')
        command.completed_at = datetime.now(UTC)

    @staticmethod
    def _complete_failed_command(command: BirthdayBookingCommand, code: str) -> None:
        command.status = 'failed'
        command.error_code = code
        command.completed_at = datetime.now(UTC)

    @staticmethod
    def _command_response(command: BirthdayBookingCommand) -> BirthdayReservationResponse:
        if not command.response_json:
            raise DomainHTTPException(
                code='idempotency_unavailable',
                message='The saved booking response is unavailable.',
                status_code=503,
            )
        return BirthdayReservationResponse.model_validate(command.response_json)

    @staticmethod
    def _occupied_end(branch: Branch, ends_at: datetime) -> datetime:
        return ends_at + timedelta(minutes=branch.booking_buffer_minutes)

    def _ensure_buffer_occupancy(self, branch: Branch) -> None:
        buffer_minutes = branch.booking_buffer_minutes
        settings = get_settings()
        if settings.is_staging and buffer_minutes != 30:
            raise DomainHTTPException(
                code='booking_test_buffer_misconfigured',
                message='Staging bookings require the 30-minute test buffer.',
                status_code=503,
            )
        if settings.is_production and self._buffer_status(branch) != 'production_approved':
            raise DomainHTTPException(
                code='booking_buffer_approval_required',
                message='The production room-cleaning buffer must be approved before bookings are enabled.',
                status_code=503,
            )
        if buffer_minutes <= 0:
            raise DomainHTTPException(
                code='booking_buffer_required',
                message='A positive room-cleaning buffer must be configured before booking.',
                status_code=409,
            )

        active_reservations = self.session.scalars(
            select(BirthdaySlotReservation).where(
                BirthdaySlotReservation.branch_id == branch.id,
                BirthdaySlotReservation.booking_date >= business_today(),
                BirthdaySlotReservation.released_at.is_(None),
            )
        ).all()
        for reservation in active_reservations:
            required_occupied_end = reservation.ends_at + timedelta(minutes=buffer_minutes)
            if reservation.occupied_ends_at < required_occupied_end:
                raise DomainHTTPException(
                    code='booking_buffer_reconciliation_required',
                    message='Existing reservations must be reconciled with the configured room-cleaning buffer.',
                    status_code=409,
                )

    def _ensure_room_free(
        self,
        room_id: str,
        starts_at: datetime,
        occupied_ends_at: datetime,
        *,
        exclude_reservation_id: str | None = None,
    ) -> None:
        """Fast, clear 409 before the write. The room row lock serialises writers of one room; the database exclusion
        constraint remains the backstop for any path that skips this method."""
        self.session.scalar(
            select(BirthdayBookingRoom.id)
            .where(BirthdayBookingRoom.id == room_id)
            .with_for_update()
        )
        overlap_filter = [
            BirthdaySlotReservation.room_id == room_id,
            BirthdaySlotReservation.released_at.is_(None),
            BirthdaySlotReservation.starts_at < occupied_ends_at,
            BirthdaySlotReservation.occupied_ends_at > starts_at,
        ]
        if exclude_reservation_id is not None:
            overlap_filter.append(BirthdaySlotReservation.id != exclude_reservation_id)
        overlapping = self.session.scalar(
            select(BirthdaySlotReservation.id).where(*overlap_filter).limit(1)
        )
        if overlapping is not None:
            raise DomainHTTPException(
                code='time_conflict',
                message='The room is already booked for an overlapping time.',
                status_code=409,
            )

    def _lock_branch(
        self, branch_id: str, *, validate_operating_model: bool = True,
        require_active: bool = True,
    ) -> Branch:
        statement = select(Branch).where(Branch.id == branch_id)
        if require_active:
            statement = statement.where(Branch.is_active.is_(True))
        branch = self.session.scalar(statement.with_for_update())
        if branch is None:
            raise NotFoundException(code='branch_not_found', message='Branch was not found.')
        if validate_operating_model:
            self._ensure_crm_operating_model(branch.id)
        return branch

    def _request_for_update(
        self, request_id: str, access: AdminLeadAccess,
    ) -> tuple[Branch, BirthdayRequest]:
        branch_id = self.session.scalar(
            select(BirthdayRequest.branch_id).where(BirthdayRequest.id == request_id)
        )
        if branch_id is None:
            raise NotFoundException(
                code='birthday_request_not_found',
                message='Birthday request was not found.',
            )
        branch = self._lock_branch(self._resolve_branch(access, branch_id))
        request = self.session.scalar(
            select(BirthdayRequest).where(BirthdayRequest.id == request_id).with_for_update()
        )
        if request is None:
            raise NotFoundException(
                code='birthday_request_not_found',
                message='Birthday request was not found.',
            )
        if request.branch_id != branch.id:
            raise DomainHTTPException(
                code='birthday_request_branch_changed',
                message='The birthday request branch changed during the operation.',
                status_code=409,
            )
        return branch, request

    def _reservation_for_update(
        self, reservation_id: str, access: AdminLeadAccess, *,
        validate_operating_model: bool = True,
        require_active: bool = True,
    ) -> tuple[Branch, BirthdaySlotReservation]:
        location = self.session.execute(
            select(
                BirthdaySlotReservation.branch_id,
                BirthdaySlotReservation.birthday_request_id,
            ).where(BirthdaySlotReservation.id == reservation_id)
        ).first()
        if location is None:
            raise NotFoundException(
                code='reservation_not_found',
                message='Birthday reservation was not found.',
            )
        branch_id, request_id = location
        branch = self._lock_branch(
            self._resolve_branch(access, branch_id),
            validate_operating_model=validate_operating_model,
            require_active=require_active,
        )
        if request_id is not None:
            self.session.scalar(
                select(BirthdayRequest.id)
                .where(BirthdayRequest.id == request_id)
                .with_for_update()
            )
        reservation = self.session.scalar(
            select(BirthdaySlotReservation)
            .where(BirthdaySlotReservation.id == reservation_id)
            .with_for_update()
        )
        if reservation is None:
            raise NotFoundException(
                code='reservation_not_found',
                message='Birthday reservation was not found.',
            )
        if reservation.branch_id != branch.id or reservation.birthday_request_id != request_id:
            raise DomainHTTPException(
                code='reservation_scope_changed',
                message='The birthday reservation changed during the operation.',
                status_code=409,
            )
        return branch, reservation

    def _ensure_crm_operating_model(self, requested_branch_id: str | None) -> None:
        settings = get_settings()
        if not (settings.is_staging or settings.is_production):
            return
        branches = list(
            self.session.scalars(select(Branch).where(Branch.is_active.is_(True))).all()
        )
        valid = len(branches) == 1
        if valid:
            branch = branches[0]
            room_count = self.session.scalar(
                select(func.count()).select_from(BirthdayBookingRoom).where(
                    BirthdayBookingRoom.branch_id == branch.id,
                    BirthdayBookingRoom.is_active.is_(True),
                )
            )
            valid = room_count == 4 and (
                requested_branch_id is None or requested_branch_id == branch.id
            )
        if not valid:
            raise DomainHTTPException(
                code='crm_branch_room_configuration_invalid',
                message='CRM requires one active branch with exactly four active rooms.',
                status_code=503,
            )

    @staticmethod
    def _buffer_status(branch: Branch) -> str:
        settings = get_settings()
        if not settings.is_production:
            return 'test_only'
        approved_minutes = settings.birthday_booking_production_buffer_minutes
        if approved_minutes is None or approved_minutes != branch.booking_buffer_minutes:
            return 'approval_required'
        return 'production_approved'

    def _active_slot(self, slot_id: str) -> BirthdayBookingSlot | None:
        return self.session.scalar(
            select(BirthdayBookingSlot).where(
                BirthdayBookingSlot.id == slot_id,
                BirthdayBookingSlot.is_active.is_(True),
            )
        )

    @staticmethod
    def _resolve_branch(access: AdminLeadAccess, branch_id: str) -> str:
        resolved = access.resolve_requested_branch(branch_id)
        if not resolved:
            raise DomainHTTPException(
                code='branch_required',
                message='A branch is required for a booking operation.',
                status_code=422,
            )
        return resolved

    @staticmethod
    def _require_role(access: AdminLeadAccess, allowed_roles: set[str]) -> None:
        if access.admin_user.role not in allowed_roles:
            raise DomainHTTPException(
                code='authorization_required',
                message='Administrator authorization is required.',
                status_code=403,
            )

    @staticmethod
    def _ensure_not_past(value: date) -> None:
        if value < business_today():
            raise DomainHTTPException(
                code='booking_date_in_past',
                message='A past date cannot be booked.',
                status_code=422,
            )

    @staticmethod
    def _ensure_enabled() -> None:
        settings = get_settings()
        if not (settings.is_development or settings.is_test or settings.birthday_booking_enabled):
            raise DomainHTTPException(
                code='booking_not_enabled',
                message='Canonical birthday booking is not enabled for this environment.',
                status_code=503,
            )

    @staticmethod
    def _hash_payload(payload: dict[str, object]) -> str:
        encoded = json.dumps(
            payload, ensure_ascii=False, sort_keys=True, separators=(',', ':')
        ).encode()
        return hashlib.sha256(encoded).hexdigest()

    @staticmethod
    def _reservation_response(
        reservation: BirthdaySlotReservation,
        *,
        status: str,
    ) -> BirthdayReservationResponse:
        return BirthdayReservationResponse(
            id=reservation.id,
            kind=reservation.kind,
            status=status,
            requestId=reservation.birthday_request_id,
            branchId=reservation.branch_id,
            bookingDate=reservation.booking_date,
            roomId=reservation.room_id,
            slotId=reservation.slot_id,
            startsAt=reservation.starts_at,
            endsAt=reservation.ends_at,
            packageId=reservation.package_id,
            priceKzt=reservation.price_kzt,
            priceSource=reservation.price_source,
            note=reservation.note,
            releasedAt=reservation.released_at,
        )

    def _add_audit(
        self,
        reservation: BirthdaySlotReservation,
        admin_user_id: str,
        idempotency_key: str,
        *,
        action: str,
        before: dict[str, object] | None = None,
        after: dict[str, object] | None = None,
    ) -> None:
        self.session.add(
            BirthdayBookingAudit(
                reservation_id=reservation.id,
                branch_id=reservation.branch_id,
                admin_user_id=admin_user_id,
                action=action,
                idempotency_key=idempotency_key,
                before_json=before,
                after_json=after,
            )
        )

    @staticmethod
    def _manual_payment_response(fact: BirthdayPaymentFact) -> BirthdayManualPaymentResponse:
        return BirthdayManualPaymentResponse(
            id=fact.id,
            requestId=fact.birthday_request_id,
            amountKzt=fact.amount_kzt,
            paymentKind=fact.payment_kind,
            method=fact.method,
            receivedAt=fact.received_at,
            recordedByAdminId=fact.recorded_by_admin_id,
            source='manager_manual',
            idempotencyKey=fact.idempotency_key,
            createdAt=fact.created_at,
        )

    @staticmethod
    def _audit_before(reservation: BirthdaySlotReservation) -> dict[str, object]:
        return {
            'status': 'active',
            'kind': reservation.kind,
            'branchId': reservation.branch_id,
            'bookingDate': reservation.booking_date.isoformat(),
            'roomId': reservation.room_id,
            'slotId': reservation.slot_id,
        }

    @staticmethod
    def _audit_after(
        reservation: BirthdaySlotReservation,
        response: BirthdayReservationResponse,
    ) -> dict[str, object]:
        return {
            'status': response.status,
            'kind': reservation.kind,
            'branchId': reservation.branch_id,
            'bookingDate': reservation.booking_date.isoformat(),
            'roomId': reservation.room_id,
            'slotId': reservation.slot_id,
            'packageId': reservation.package_id,
            'priceKzt': reservation.price_kzt,
            'priceSource': reservation.price_source,
            'releasedAt': reservation.released_at.isoformat() if reservation.released_at else None,
        }
