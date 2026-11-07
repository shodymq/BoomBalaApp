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
    # Free-time block (four hours from startTime) or a catalog slot. Exactly one of them.
    startTime: str | None = Field(default=None, min_length=5, max_length=5, pattern=r'^\d{2}:\d{2}$')
    slotId: str | None = Field(default=None, min_length=1, max_length=32)
    reason: str = Field(min_length=1, max_length=300)
    idempotencyKey: str = Field(min_length=8, max_length=128)

    @model_validator(mode='after')
    def _exactly_one_timing(self) -> 'BirthdaySlotBlockRequest':
        if (self.startTime is None) == (self.slotId is None):
            raise ValueError('Provide exactly one of startTime or slotId.')
        return self


class BirthdayStaffRequestCreate(BaseModel):
    """A request entered by staff. Consent is not recorded here: a staff member cannot attest a client's consent."""

    branchId: str = Field(min_length=1, max_length=32)
    packageId: str = Field(min_length=1, max_length=32)
    customerName: str = Field(min_length=1, max_length=120)
    phone: str = Field(min_length=7, max_length=20, pattern=r'^\+?[0-9 ()-]{7,20}$')
    childName: str | None = Field(default=None, max_length=120)
    childAge: int | None = Field(default=None, ge=0, le=18)
    guestCount: int | None = Field(default=None, ge=0, le=500)
    requestedDate: date | None = None
    notes: str | None = Field(default=None, max_length=300)
    idempotencyKey: str = Field(min_length=8, max_length=128)


class BirthdayStaffRequestResponse(BaseModel):
    id: str
    status: str
    branchId: str
    packageId: str | None = None
    requestedDate: date | None = None
    guestCount: int | None = None
    source: str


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
    occupiedEndsAt: datetime
    slotId: str | None = None
    packageName: str | None = None
    priceKzt: int | None = None
    priceSource: str | None = None
    paidKzt: int = 0
    paymentStatus: Literal['unpaid', 'prepaid', 'unreconciled'] = 'unpaid'
    note: str | None = None
    requestId: str | None = None
    # Personal data: only for roles that work with clients (super_admin, sales_manager).
    customerName: str | None = None
    customerPhone: str | None = None
    createdByAdminId: str | None = None
    createdByName: str | None = None


class BirthdayTimelineResponse(BaseModel):
    branchId: str
    date: date
    timezone: Literal['Asia/Almaty'] = 'Asia/Almaty'
    bufferMinutes: int
    bufferStatus: Literal['test_only', 'approval_required', 'production_approved']
    rooms: list[BirthdayTimelineRoom]
    reservations: list[BirthdayTimelineReservation]


class BirthdayBookingCatalogBranch(BaseModel):
    id: str
    slug: str
    name: str
    city: str
    workingHours: str
    bufferMinutes: int
    bufferStatus: Literal['test_only', 'approval_required', 'production_approved']


class BirthdayBookingCatalogRoom(BaseModel):
    id: str
    branchId: str
    name: str


class BirthdayBookingCatalogPackage(BaseModel):
    id: str
    branchId: str
    name: str
    priceFrom: int
    priceLabel: str
    guestCapacityLabel: str


class BirthdayBookingCatalogResponse(BaseModel):
    branches: list[BirthdayBookingCatalogBranch]
    rooms: list[BirthdayBookingCatalogRoom]
    packages: list[BirthdayBookingCatalogPackage]


class BirthdayAuditEvent(BaseModel):
    id: str
    action: str
    entityType: Literal['booking', 'payment', 'refund', 'lead']
    entityId: str
    requestId: str | None = None
    reservationId: str | None = None
    branchId: str
    actorId: str
    actorName: str
    createdAt: datetime
    before: dict[str, object] | None = None
    after: dict[str, object] | None = None

