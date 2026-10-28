from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field, model_validator


class BirthdayBookingConfirmRequest(BaseModel):
    requestId: str = Field(min_length=1, max_length=32)
    bookingDate: date
    roomId: str = Field(min_length=1, max_length=32)
    # Free-time booking: a start "HH:MM" on a 15-minute step; the window is four hours.
    startTime: str | None = Field(default=None, min_length=5, max_length=5, pattern=r'^\d{2}:\d{2}$')
    # Catalog slot: kept for existing callers. Exactly one of startTime or slotId is required.
    slotId: str | None = Field(default=None, min_length=1, max_length=32)
    packageId: str = Field(min_length=1, max_length=32)
    # price_from is a catalog "from" value and is never a confirmed total.
    agreedPriceKzt: int = Field(gt=0, le=10_000_000)
    idempotencyKey: str = Field(min_length=8, max_length=128)
    note: str | None = Field(default=None, max_length=300)

    @model_validator(mode='after')
    def _exactly_one_timing(self) -> 'BirthdayBookingConfirmRequest':
        if (self.startTime is None) == (self.slotId is None):
            raise ValueError('Provide exactly one of startTime or slotId.')
        return self


class BirthdaySlotBlockRequest(BaseModel):
    branchId: str = Field(min_length=1, max_length=32)
    bookingDate: date
    roomId: str = Field(min_length=1, max_length=32)
    slotId: str = Field(min_length=1, max_length=32)
    reason: str = Field(min_length=1, max_length=300)
    idempotencyKey: str = Field(min_length=8, max_length=128)


class BirthdayReservationReleaseRequest(BaseModel):
    idempotencyKey: str = Field(min_length=8, max_length=128)
    reason: str | None = Field(default=None, max_length=300)


class BirthdayReservationResponse(BaseModel):
    id: str
    kind: Literal['booking', 'block']
    status: Literal['confirmed', 'blocked', 'released']
    requestId: str | None = None
    branchId: str
    bookingDate: date
    roomId: str
    slotId: str | None = None
    startsAt: datetime | None = None
    endsAt: datetime | None = None
    packageId: str | None = None
    priceKzt: int | None = None
    priceSource: Literal['date', 'weekday', 'base', 'manager_agreed'] | None = None
    note: str | None = None
    releasedAt: datetime | None = None


class BirthdayReservationRescheduleRequest(BaseModel):
    """Move an active reservation. Unset bookingDate or roomId keeps the current value; the window is four hours."""

    idempotencyKey: str = Field(min_length=8, max_length=128)
    startTime: str = Field(min_length=5, max_length=5, pattern=r'^\d{2}:\d{2}$')
    bookingDate: date | None = None
    roomId: str | None = Field(default=None, min_length=1, max_length=32)


class BirthdayTimelineRoom(BaseModel):
    id: str
    name: str


class BirthdayTimelineReservation(BaseModel):
    id: str
    kind: Literal['booking', 'block']
    status: Literal['confirmed', 'blocked', 'released']
    roomId: str
    startsAt: datetime
    endsAt: datetime
    slotId: str | None = None
    packageName: str | None = None
    priceKzt: int | None = None
    priceSource: str | None = None
    paidKzt: int = 0
    note: str | None = None
    requestId: str | None = None
    # Personal data: only for roles that work with clients (super_admin, sales_manager).
    customerName: str | None = None
    customerPhone: str | None = None
    createdByAdminId: str | None = None


class BirthdayTimelineResponse(BaseModel):
    branchId: str
    date: date
    timezone: Literal['Asia/Almaty'] = 'Asia/Almaty'
    rooms: list[BirthdayTimelineRoom]
    reservations: list[BirthdayTimelineReservation]

