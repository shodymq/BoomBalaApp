from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field


class BirthdayBookingConfirmRequest(BaseModel):
    requestId: str = Field(min_length=1, max_length=32)
    bookingDate: date
    roomId: str = Field(min_length=1, max_length=32)
    slotId: str = Field(min_length=1, max_length=32)
    packageId: str = Field(min_length=1, max_length=32)
    # price_from is a catalog "from" value and is never a confirmed total.
    agreedPriceKzt: int = Field(gt=0, le=10_000_000)
    idempotencyKey: str = Field(min_length=8, max_length=128)
    note: str | None = Field(default=None, max_length=300)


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
    slotId: str
    packageId: str | None = None
    priceKzt: int | None = None
    priceSource: Literal['date', 'weekday', 'base', 'manager_agreed'] | None = None
    note: str | None = None
    releasedAt: datetime | None = None
