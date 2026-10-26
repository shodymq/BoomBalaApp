from datetime import date as Date
from typing import Literal

from pydantic import BaseModel, Field


AvailabilityStatus = Literal['free', 'busy']
PriceSource = Literal['date', 'weekday', 'base']


class PublicAvailabilityRoom(BaseModel):
    id: str
    name: str


class PublicAvailabilitySlot(BaseModel):
    id: str
    code: str
    startsAt: str
    endsAt: str


class PublicAvailabilityCell(BaseModel):
    date: Date
    roomId: str
    slotId: str
    status: AvailabilityStatus


class PublicAvailabilityPackage(BaseModel):
    id: str
    name: str
    priceKzt: int | None = Field(default=None, ge=1)
    priceSource: PriceSource | None = None


class PublicAvailabilityResponse(BaseModel):
    branchId: str
    date: Date | None = None
    month: str | None = None
    rooms: list[PublicAvailabilityRoom]
    slots: list[PublicAvailabilitySlot]
    availability: list[PublicAvailabilityCell]
    packages: list[PublicAvailabilityPackage]
