from datetime import date, datetime, time, timezone

from pydantic import BaseModel, ConfigDict, field_serializer


class MobileBookingBranch(BaseModel):
    id: str
    name: str


class MobileBookingRoom(BaseModel):
    id: str
    name: str


class MobileBookingSlot(BaseModel):
    id: str
    code: str
    startsAt: time
    endsAt: time


class MobileBookingPackage(BaseModel):
    id: str
    name: str


class MobileBookingItem(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    bookingId: str
    status: str
    branch: MobileBookingBranch
    bookingDate: date
    slot: MobileBookingSlot
    room: MobileBookingRoom | None = None
    package: MobileBookingPackage | None = None
    agreedPriceKzt: int
    confirmedDepositAmountKzt: int
    balanceDueKzt: int
    updatedAt: datetime

    @field_serializer('updatedAt')
    def serialize_updated_at(self, value: datetime) -> str:
        normalized = value if value.tzinfo is not None else value.replace(tzinfo=timezone.utc)
        return normalized.astimezone(timezone.utc).isoformat().replace('+00:00', 'Z')


class MobileBookingListResponse(BaseModel):
    items: list[MobileBookingItem]
    total: int
