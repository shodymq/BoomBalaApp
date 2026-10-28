from datetime import date, datetime, timedelta
import re
from typing import Sequence

from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session
from zoneinfo import ZoneInfo

from ...core.exceptions.http import DomainHTTPException, NotFoundException
from ...db.models.birthday_booking_room import BirthdayBookingRoom
from ...db.models.birthday_booking_slot import BirthdayBookingSlot
from ...db.models.birthday_package import BirthdayPackage
from ...db.models.birthday_slot_reservation import BirthdaySlotReservation
from ..birthday_bookings.intervals import BUSINESS_TZ, window_from_slot
from ...db.models.branch import Branch
from .schemas import (
    PublicAvailabilityCell,
    PublicAvailabilityPackage,
    PublicAvailabilityResponse,
    PublicAvailabilityRoom,
    PublicAvailabilitySlot,
)

MONTH_PATTERN = re.compile(r'^\d{4}-(0[1-9]|1[0-2])$')
ALMATY = ZoneInfo('Asia/Almaty')


class PublicAvailabilityService:
    def __init__(self, session: Session) -> None:
        self.session = session

    def get(
        self,
        *,
        branch_id: str,
        requested_date: date | None,
        requested_month: str | None,
        room_ids: Sequence[str],
        slot_ids: Sequence[str],
        package_ids: Sequence[str],
    ) -> PublicAvailabilityResponse:
        start, end = self._resolve_range(requested_date, requested_month)
        try:
            branch = self.session.scalar(
                select(Branch).where(Branch.id == branch_id, Branch.is_active.is_(True))
            )
            if branch is None:
                raise NotFoundException(
                    code='branch_not_found',
                    message='Branch was not found.',
                )

            rooms_query = (
                select(BirthdayBookingRoom)
                .where(
                    BirthdayBookingRoom.branch_id == branch_id,
                    BirthdayBookingRoom.is_active.is_(True),
                )
                .order_by(BirthdayBookingRoom.display_order, BirthdayBookingRoom.id)
            )
            if room_ids:
                rooms_query = rooms_query.where(BirthdayBookingRoom.id.in_(room_ids))
            rooms = list(self.session.scalars(rooms_query).all())

            slots_query = (
                select(BirthdayBookingSlot)
                .where(BirthdayBookingSlot.is_active.is_(True))
                .order_by(BirthdayBookingSlot.starts_at, BirthdayBookingSlot.id)
            )
            if slot_ids:
                slots_query = slots_query.where(BirthdayBookingSlot.id.in_(slot_ids))
            slots = list(self.session.scalars(slots_query).all())

            if not rooms or not slots:
                raise DomainHTTPException(
                    code='availability_unavailable',
                    message='Availability is not configured for this branch.',
                    status_code=503,
                )

            # Free-time bookings have no slot id: occupancy is their interval. A margin of one day on each side keeps
            # overnight catalog slots that start on the previous day.
            reservations_query = select(BirthdaySlotReservation).where(
                BirthdaySlotReservation.branch_id == branch_id,
                BirthdaySlotReservation.booking_date >= start - timedelta(days=1),
                BirthdaySlotReservation.booking_date < end + timedelta(days=1),
                BirthdaySlotReservation.released_at.is_(None),
                BirthdaySlotReservation.room_id.in_([room.id for room in rooms]),
            )
            reservations = self.session.scalars(reservations_query).all()

            packages_query = (
                select(BirthdayPackage)
                .where(
                    BirthdayPackage.branch_id == branch_id,
                    BirthdayPackage.is_active.is_(True),
                )
                .order_by(BirthdayPackage.display_order, BirthdayPackage.id)
            )
            if package_ids:
                packages_query = packages_query.where(BirthdayPackage.id.in_(package_ids))
            packages = self.session.scalars(packages_query).all()
        except (DomainHTTPException, NotFoundException):
            raise
        except SQLAlchemyError as exc:
            raise DomainHTTPException(
                code='availability_unavailable',
                message='Availability is temporarily unavailable.',
                status_code=503,
            ) from exc

        days = [start + timedelta(days=offset) for offset in range((end - start).days)]
        occupied: set[tuple[date, str, str]] = set()
        for item in reservations:
            # SQLite returns naive datetimes; the business clock is Asia/Almaty. PostgreSQL returns aware values.
            item_start = item.starts_at if item.starts_at.tzinfo else item.starts_at.replace(tzinfo=BUSINESS_TZ)
            item_end = item.ends_at if item.ends_at.tzinfo else item.ends_at.replace(tzinfo=BUSINESS_TZ)
            # A reservation blocks every catalog cell whose window overlaps its interval: a cell is busy whenever it
            # shares any time with a booking, not only when the slot ids match.
            for day in (item.booking_date - timedelta(days=1), item.booking_date, item.booking_date + timedelta(days=1)):
                for slot in slots:
                    cell_start, cell_end = window_from_slot(day, slot.starts_at, slot.ends_at)
                    if cell_start < item_end and item_start < cell_end:
                        occupied.add((day, item.room_id, slot.id))
        availability = [
            PublicAvailabilityCell(
                date=day,
                roomId=room.id,
                slotId=slot.id,
                status='busy' if (day, room.id, slot.id) in occupied else 'free',
            )
            for day in days
            for slot in slots
            for room in rooms
        ]
        return PublicAvailabilityResponse(
            branchId=branch_id,
            date=start if requested_date is not None else None,
            month=requested_month,
            rooms=[PublicAvailabilityRoom(id=room.id, name=room.name) for room in rooms],
            slots=[
                PublicAvailabilitySlot(
                    id=slot.id,
                    code=slot.code,
                    startsAt=self._format_time(slot.starts_at),
                    endsAt=self._format_time(slot.ends_at),
                )
                for slot in slots
            ],
            availability=availability,
            packages=[
                PublicAvailabilityPackage(
                    id=package.id,
                    name=package.name,
                    priceKzt=package.price_from if package.price_from > 0 else None,
                    priceSource='base' if package.price_from > 0 else None,
                )
                for package in packages
            ],
        )

    @staticmethod
    def _resolve_range(
        requested_date: date | None,
        requested_month: str | None,
    ) -> tuple[date, date]:
        if (requested_date is None) == (requested_month is None):
            raise DomainHTTPException(
                code='validation_error',
                message='Provide exactly one of date or month.',
                status_code=422,
            )
        today = datetime.now(ALMATY).date()
        if requested_date is not None:
            if requested_date < today:
                raise DomainHTTPException(
                    code='validation_error',
                    message='Date must be today or later.',
                    status_code=422,
                )
            return requested_date, requested_date + timedelta(days=1)
        if requested_month is None or not MONTH_PATTERN.fullmatch(requested_month):
            raise DomainHTTPException(
                code='validation_error',
                message='Month must use YYYY-MM format.',
                status_code=422,
            )
        year, month = (int(part) for part in requested_month.split('-'))
        start = date(year, month, 1)
        if start < date(today.year, today.month, 1):
            raise DomainHTTPException(
                code='validation_error',
                message='Month must be current or later.',
                status_code=422,
            )
        end = date(year + (month == 12), 1 if month == 12 else month + 1, 1)
        return start, end

    @staticmethod
    def _format_time(value: object) -> str:
        return value.strftime('%H:%M')
