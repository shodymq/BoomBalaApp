from sqlalchemy import func, select
from sqlalchemy.orm import Session

from ...db.models.birthday_booking_room import BirthdayBookingRoom
from ...db.models.birthday_booking_slot import BirthdayBookingSlot
from ...db.models.birthday_package import BirthdayPackage
from ...db.models.birthday_payment_fact import BirthdayPaymentFact
from ...db.models.birthday_request import BirthdayRequest
from ...db.models.birthday_slot_reservation import BirthdaySlotReservation
from ...db.models.branch import Branch
from .schemas import (
    MobileBookingBranch,
    MobileBookingItem,
    MobileBookingListResponse,
    MobileBookingPackage,
    MobileBookingRoom,
    MobileBookingSlot,
)


class MobileBookingService:
    def __init__(self, session: Session) -> None:
        self.session = session

    def list_for_mobile_user(self, mobile_user_id: str) -> MobileBookingListResponse:
        rows = self.session.execute(
            select(
                BirthdaySlotReservation,
                Branch,
                BirthdayBookingRoom,
                BirthdayBookingSlot,
                BirthdayPackage,
                BirthdayRequest,
                func.coalesce(func.sum(BirthdayPaymentFact.amount_kzt), 0),
            )
            .join(BirthdayRequest, BirthdayRequest.id == BirthdaySlotReservation.birthday_request_id)
            .join(Branch, Branch.id == BirthdaySlotReservation.branch_id)
            .join(BirthdayBookingRoom, BirthdayBookingRoom.id == BirthdaySlotReservation.room_id)
            .join(BirthdayBookingSlot, BirthdayBookingSlot.id == BirthdaySlotReservation.slot_id)
            .outerjoin(BirthdayPackage, BirthdayPackage.id == BirthdaySlotReservation.package_id)
            .outerjoin(
                BirthdayPaymentFact,
                BirthdayPaymentFact.birthday_request_id == BirthdayRequest.id,
            )
            .where(
                BirthdayRequest.mobile_user_id == mobile_user_id,
                BirthdaySlotReservation.kind == 'booking',
            )
            .group_by(
                BirthdaySlotReservation.id,
                Branch.id,
                BirthdayBookingRoom.id,
                BirthdayBookingSlot.id,
                BirthdayPackage.id,
                BirthdayRequest.id,
            )
            .order_by(BirthdaySlotReservation.booking_date.desc(), BirthdaySlotReservation.created_at.desc())
        ).all()

        items = [self._serialize(row) for row in rows]
        return MobileBookingListResponse(items=items, total=len(items))

    @staticmethod
    def _serialize(row: tuple[object, ...]) -> MobileBookingItem:
        reservation, branch, room, slot, package, request, deposit = row
        assert isinstance(reservation, BirthdaySlotReservation)
        assert isinstance(branch, Branch)
        assert isinstance(room, BirthdayBookingRoom)
        assert isinstance(slot, BirthdayBookingSlot)
        assert isinstance(request, BirthdayRequest)
        deposit_amount = int(deposit or 0)
        return MobileBookingItem(
            bookingId=reservation.id,
            status='cancelled' if reservation.released_at is not None else 'confirmed',
            branch=MobileBookingBranch(id=branch.id, name=branch.name),
            bookingDate=reservation.booking_date,
            slot=MobileBookingSlot(
                id=slot.id,
                code=slot.code,
                startsAt=slot.starts_at,
                endsAt=slot.ends_at,
            ),
            room=MobileBookingRoom(id=room.id, name=room.name) if room else None,
            package=(MobileBookingPackage(id=package.id, name=package.name) if package else None),
            agreedPriceKzt=reservation.price_kzt or 0,
            confirmedDepositAmountKzt=deposit_amount,
            balanceDueKzt=max((reservation.price_kzt or 0) - deposit_amount, 0),
            updatedAt=reservation.released_at or request.updated_at or reservation.created_at,
        )
