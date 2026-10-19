from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field


BirthdaySlotCode = Literal['10_14', '14_18', '18_22']
SLOT_CODES: tuple[str, ...] = ('10_14', '14_18', '18_22')
ROOM_IDS: tuple[int, ...] = (1, 2, 3, 4)


class BirthdayBookingConfirmRequest(BaseModel):
    requestId: str = Field(min_length=1, max_length=32)
    bookingDate: date
    roomId: int = Field(ge=1, le=4)
    slotCode: BirthdaySlotCode


class BirthdayBookingResponse(BaseModel):
    id: str
    requestId: str
    branchId: str
    bookingDate: date
    roomId: int
    slotCode: BirthdaySlotCode
    status: Literal['confirmed'] = 'confirmed'
    createdAt: datetime


class BirthdaySlotBlockRequest(BaseModel):
    branchId: str = Field(min_length=1, max_length=32)
    bookingDate: date
    roomId: int = Field(ge=1, le=4)
    slotCode: BirthdaySlotCode
    reason: str = Field(min_length=1, max_length=255)


class BirthdaySlotBlockResponse(BaseModel):
    id: str
    branchId: str
    bookingDate: date
    roomId: int
    slotCode: BirthdaySlotCode
    reason: str
    createdAt: datetime


class BirthdaySlotAvailabilityItem(BaseModel):
    bookingDate: date
    roomId: int
    slotCode: BirthdaySlotCode
    bookingId: str | None = None
    blockId: str | None = None
    available: bool


class BirthdaySlotAvailabilityResponse(BaseModel):
    branchId: str
    bookingDate: date
    items: list[BirthdaySlotAvailabilityItem]
