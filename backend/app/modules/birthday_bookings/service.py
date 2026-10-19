from __future__ import annotations

from datetime import UTC, date, datetime

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ...core.exceptions.http import DomainHTTPException, NotFoundException
from ...db.models.birthday_booking import BirthdayBooking, BirthdaySlotBlock
from ...db.models.birthday_request import BirthdayRequest
from ...db.models.branch import Branch
from ...db.repositories.birthday_booking_repository import (
    BirthdayBookingRepository,
    BirthdaySlotBlockRepository,
)
from ..admin_leads.branch_scope import AdminLeadAccess
from .schemas import (
    ROOM_IDS,
    SLOT_CODES,
    BirthdayBookingConfirmRequest,
    BirthdayBookingResponse,
    BirthdaySlotAvailabilityItem,
    BirthdaySlotAvailabilityResponse,
    BirthdaySlotBlockRequest,
    BirthdaySlotBlockResponse,
)

BOOKING_ROLES = ('super_admin', 'operator', 'sales_manager')
BLOCK_ROLES = ('super_admin', 'operator')
TERMINAL_REQUEST_STATUSES = {'cancelled', 'lost', 'completed'}


class BirthdayBookingService:
    def __init__(
        self,
        *,
        session: Session,
        booking_repository: BirthdayBookingRepository | None = None,
        block_repository: BirthdaySlotBlockRepository | None = None,
    ) -> None:
        self.session = session
        self.bookings = booking_repository or BirthdayBookingRepository(session)
        self.blocks = block_repository or BirthdaySlotBlockRepository(session)

    def confirm(
        self,
        payload: BirthdayBookingConfirmRequest,
        *,
        access: AdminLeadAccess,
    ) -> BirthdayBookingResponse:
        self._require_role(access, BOOKING_ROLES)
        request = self.session.scalar(
            select(BirthdayRequest)
            .where(BirthdayRequest.id == payload.requestId)
            .with_for_update()
        )
        if request is None:
            raise NotFoundException(code='birthday_request_not_found', message='Birthday request was not found.')
        self._require_branch(access, request.branch_id)
        self._lock_active_branch(request.branch_id)

        if request.status in TERMINAL_REQUEST_STATUSES:
            raise DomainHTTPException(
                code='birthday_request_not_bookable',
                message='This birthday request cannot be confirmed.',
                status_code=409,
            )

        existing = self.bookings.get_for_request(request.id, for_update=True)
        if existing is not None:
            if self._booking_matches(existing, payload):
                return self._booking_response(existing)
            raise DomainHTTPException(
                code='birthday_booking_conflict',
                message='This birthday request already has another confirmed slot.',
                status_code=409,
            )

        block = self.blocks.get_for_slot(
            branch_id=request.branch_id,
            booking_date=payload.bookingDate,
            room_id=payload.roomId,
            slot_code=payload.slotCode,
        )
        if block is not None:
            raise DomainHTTPException(
                code='birthday_slot_blocked',
                message='The selected birthday slot is blocked.',
                status_code=409,
            )

        booking = BirthdayBooking(
            birthday_request_id=request.id,
            branch_id=request.branch_id,
            booking_date=payload.bookingDate,
            room_id=payload.roomId,
            slot_code=payload.slotCode,
            confirmed_by_admin_id=access.admin_user.id,
        )
        self.bookings.add(booking)
        # Keep the existing CRM vocabulary: only the booking row is the
        # occupancy authority, while ``booked`` records that this request has
        # an administrator-confirmed reservation. A standalone CRM
        # ``confirmed`` status never reserves a slot.
        request.status = 'booked'
        request.booked_at = datetime.now(UTC)
        try:
            self.session.commit()
        except IntegrityError as exc:
            self.session.rollback()
            existing = self.bookings.get_for_request(request.id)
            if existing is not None and self._booking_matches(existing, payload):
                return self._booking_response(existing)
            raise DomainHTTPException(
                code='birthday_slot_conflict',
                message='The selected birthday slot is already occupied.',
                status_code=409,
            ) from exc
        self.session.refresh(booking)
        return self._booking_response(booking)

    def cancel(self, booking_id: str, *, access: AdminLeadAccess) -> None:
        self._require_role(access, BOOKING_ROLES)
        booking = self.bookings.get_by_id(booking_id)
        if booking is None:
            raise NotFoundException(code='birthday_booking_not_found', message='Birthday booking was not found.')
        self._require_branch(access, booking.branch_id)
        self._lock_active_branch(booking.branch_id)
        booking = self.bookings.get_by_id(booking_id, for_update=True)
        if booking is None:
            return
        self.bookings.delete(booking)
        self.session.commit()

    def block_slot(
        self,
        payload: BirthdaySlotBlockRequest,
        *,
        access: AdminLeadAccess,
    ) -> BirthdaySlotBlockResponse:
        self._require_role(access, BLOCK_ROLES)
        branch_id = self._require_branch(access, payload.branchId)
        self._lock_active_branch(branch_id)
        existing = self.blocks.get_for_slot(
            branch_id=branch_id,
            booking_date=payload.bookingDate,
            room_id=payload.roomId,
            slot_code=payload.slotCode,
        )
        if existing is not None:
            if existing.reason == payload.reason.strip():
                return self._block_response(existing)
            raise DomainHTTPException(
                code='birthday_slot_already_blocked',
                message='The selected birthday slot is already blocked.',
                status_code=409,
            )
        block = BirthdaySlotBlock(
            branch_id=branch_id,
            booking_date=payload.bookingDate,
            room_id=payload.roomId,
            slot_code=payload.slotCode,
            reason=payload.reason.strip(),
            blocked_by_admin_id=access.admin_user.id,
        )
        self.blocks.add(block)
        try:
            self.session.commit()
        except IntegrityError as exc:
            self.session.rollback()
            existing = self.blocks.get_for_slot(
                branch_id=branch_id,
                booking_date=payload.bookingDate,
                room_id=payload.roomId,
                slot_code=payload.slotCode,
            )
            if existing is not None and existing.reason == payload.reason.strip():
                return self._block_response(existing)
            raise DomainHTTPException(
                code='birthday_slot_already_blocked',
                message='The selected birthday slot is already blocked.',
                status_code=409,
            ) from exc
        self.session.refresh(block)
        return self._block_response(block)

    def unblock_slot(self, block_id: str, *, access: AdminLeadAccess) -> None:
        self._require_role(access, BLOCK_ROLES)
        block = self.blocks.get_by_id(block_id)
        if block is None:
            raise NotFoundException(code='birthday_slot_block_not_found', message='Birthday slot block was not found.')
        self._require_branch(access, block.branch_id)
        self._lock_active_branch(block.branch_id)
        block = self.blocks.get_by_id(block_id, for_update=True)
        if block is None:
            return
        self.blocks.delete(block)
        self.session.commit()

    def availability(
        self,
        *,
        branch_id: str,
        booking_date: date,
        access: AdminLeadAccess,
    ) -> BirthdaySlotAvailabilityResponse:
        self._require_role(access, BOOKING_ROLES)
        resolved_branch_id = self._require_branch(access, branch_id)
        bookings = {
            (item.room_id, item.slot_code): item
            for item in self.bookings.list_for_date(branch_id=resolved_branch_id, booking_date=booking_date)
        }
        blocks = {
            (item.room_id, item.slot_code): item
            for item in self.blocks.list_for_date(branch_id=resolved_branch_id, booking_date=booking_date)
        }
        items = []
        for room_id in ROOM_IDS:
            for slot_code in SLOT_CODES:
                booking = bookings.get((room_id, slot_code))
                block = blocks.get((room_id, slot_code))
                items.append(
                    BirthdaySlotAvailabilityItem(
                        bookingDate=booking_date,
                        roomId=room_id,
                        slotCode=slot_code,
                        bookingId=booking.id if booking else None,
                        blockId=block.id if block else None,
                        available=booking is None and block is None,
                    )
                )
        return BirthdaySlotAvailabilityResponse(
            branchId=resolved_branch_id,
            bookingDate=booking_date,
            items=items,
        )

    @staticmethod
    def _booking_matches(booking: BirthdayBooking, payload: BirthdayBookingConfirmRequest) -> bool:
        return (
            booking.booking_date == payload.bookingDate
            and booking.room_id == payload.roomId
            and booking.slot_code == payload.slotCode
        )

    @staticmethod
    def _booking_response(booking: BirthdayBooking) -> BirthdayBookingResponse:
        return BirthdayBookingResponse(
            id=booking.id,
            requestId=booking.birthday_request_id,
            branchId=booking.branch_id,
            bookingDate=booking.booking_date,
            roomId=booking.room_id,
            slotCode=booking.slot_code,
            createdAt=booking.created_at,
        )

    @staticmethod
    def _block_response(block: BirthdaySlotBlock) -> BirthdaySlotBlockResponse:
        return BirthdaySlotBlockResponse(
            id=block.id,
            branchId=block.branch_id,
            bookingDate=block.booking_date,
            roomId=block.room_id,
            slotCode=block.slot_code,
            reason=block.reason,
            createdAt=block.created_at,
        )

    @staticmethod
    def _require_role(access: AdminLeadAccess, allowed_roles: tuple[str, ...]) -> None:
        if access.admin_user.role not in allowed_roles:
            raise DomainHTTPException(
                code='authorization_required',
                message='Administrator authorization is required.',
                status_code=403,
            )

    @staticmethod
    def _require_branch(access: AdminLeadAccess, branch_id: str) -> str:
        return access.resolve_requested_branch(branch_id) or branch_id

    def _lock_active_branch(self, branch_id: str) -> Branch:
        branch = self.session.scalar(
            select(Branch).where(Branch.id == branch_id).with_for_update()
        )
        if branch is None:
            raise NotFoundException(code='branch_not_found', message='Branch was not found.')
        if not branch.is_active:
            raise DomainHTTPException(
                code='branch_inactive',
                message='The selected branch is inactive.',
                status_code=409,
            )
        return branch
