from datetime import date

from sqlalchemy import select

from ..models.birthday_booking import BirthdayBooking, BirthdaySlotBlock
from .base import Repository


class BirthdayBookingRepository(Repository):
    def get_by_id(self, booking_id: str, *, for_update: bool = False) -> BirthdayBooking | None:
        statement = select(BirthdayBooking).where(BirthdayBooking.id == booking_id)
        if for_update:
            statement = statement.with_for_update()
        return self.db.scalar(statement)

    def get_for_request(self, request_id: str, *, for_update: bool = False) -> BirthdayBooking | None:
        statement = select(BirthdayBooking).where(BirthdayBooking.birthday_request_id == request_id)
        if for_update:
            statement = statement.with_for_update()
        return self.db.scalar(statement)

    def get_for_slot(
        self,
        *,
        branch_id: str,
        booking_date: date,
        room_id: int,
        slot_code: str,
        for_update: bool = False,
    ) -> BirthdayBooking | None:
        statement = select(BirthdayBooking).where(
            BirthdayBooking.branch_id == branch_id,
            BirthdayBooking.booking_date == booking_date,
            BirthdayBooking.room_id == room_id,
            BirthdayBooking.slot_code == slot_code,
        )
        if for_update:
            statement = statement.with_for_update()
        return self.db.scalar(statement)

    def list_for_date(self, *, branch_id: str, booking_date: date) -> list[BirthdayBooking]:
        statement = (
            select(BirthdayBooking)
            .where(
                BirthdayBooking.branch_id == branch_id,
                BirthdayBooking.booking_date == booking_date,
            )
            .order_by(BirthdayBooking.room_id, BirthdayBooking.slot_code)
        )
        return list(self.db.scalars(statement).all())

    def add(self, booking: BirthdayBooking) -> BirthdayBooking:
        self.db.add(booking)
        return booking

    def delete(self, booking: BirthdayBooking) -> None:
        self.db.delete(booking)


class BirthdaySlotBlockRepository(Repository):
    def get_by_id(self, block_id: str, *, for_update: bool = False) -> BirthdaySlotBlock | None:
        statement = select(BirthdaySlotBlock).where(BirthdaySlotBlock.id == block_id)
        if for_update:
            statement = statement.with_for_update()
        return self.db.scalar(statement)

    def get_for_slot(
        self,
        *,
        branch_id: str,
        booking_date: date,
        room_id: int,
        slot_code: str,
        for_update: bool = False,
    ) -> BirthdaySlotBlock | None:
        statement = select(BirthdaySlotBlock).where(
            BirthdaySlotBlock.branch_id == branch_id,
            BirthdaySlotBlock.booking_date == booking_date,
            BirthdaySlotBlock.room_id == room_id,
            BirthdaySlotBlock.slot_code == slot_code,
        )
        if for_update:
            statement = statement.with_for_update()
        return self.db.scalar(statement)

    def list_for_date(self, *, branch_id: str, booking_date: date) -> list[BirthdaySlotBlock]:
        statement = (
            select(BirthdaySlotBlock)
            .where(
                BirthdaySlotBlock.branch_id == branch_id,
                BirthdaySlotBlock.booking_date == booking_date,
            )
            .order_by(BirthdaySlotBlock.room_id, BirthdaySlotBlock.slot_code)
        )
        return list(self.db.scalars(statement).all())

    def add(self, block: BirthdaySlotBlock) -> BirthdaySlotBlock:
        self.db.add(block)
        return block

    def delete(self, block: BirthdaySlotBlock) -> None:
        self.db.delete(block)
