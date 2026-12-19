from datetime import datetime, timezone
from typing import Literal

from pydantic import BaseModel, Field, field_serializer, field_validator, model_validator


ManualPaymentMethod = Literal['cash', 'card_terminal', 'bank_transfer', 'other_manual']
BirthdayPaymentKind = Literal['initial_deposit', 'additional']

# The first production booking release uses one fixed, manager-confirmed prepayment.
# Historical payment facts remain readable and valid; this constant applies only to
# newly recorded birthday prepayments.
BIRTHDAY_PREPAYMENT_KZT = 10_000


class BirthdayManualPaymentRequest(BaseModel):
    amountKzt: int = Field(gt=0, le=10_000_000)
    paymentKind: BirthdayPaymentKind
    method: ManualPaymentMethod
    receivedAt: datetime | None = None
    idempotencyKey: str = Field(min_length=8, max_length=128)
    note: str | None = Field(default=None, max_length=300)

    @field_validator('receivedAt')
    @classmethod
    def received_at_is_not_in_the_future(cls, value: datetime | None) -> datetime | None:
        if value is None:
            return value
        normalized = value if value.tzinfo is not None else value.replace(tzinfo=timezone.utc)
        if normalized.astimezone(timezone.utc) > datetime.now(timezone.utc):
            raise ValueError('A payment receipt time cannot be in the future.')
        return value

    @model_validator(mode='after')
    def initial_deposit_is_fixed(self) -> 'BirthdayManualPaymentRequest':
        if self.paymentKind == 'initial_deposit' and self.amountKzt != 10000:
            raise ValueError('An initial deposit must be exactly 10,000 KZT.')
        return self


class BirthdayManualPaymentResponse(BaseModel):
    id: str
    requestId: str
    amountKzt: int
    paymentKind: BirthdayPaymentKind | None = None
    method: ManualPaymentMethod
    receivedAt: datetime
    recordedByAdminId: str
    source: Literal['manager_manual']
    idempotencyKey: str
    createdAt: datetime

    @field_serializer('receivedAt', 'createdAt')
    def serialize_datetime(self, value: datetime) -> str:
        normalized = value if value.tzinfo is not None else value.replace(tzinfo=timezone.utc)
        return normalized.astimezone(timezone.utc).isoformat().replace('+00:00', 'Z')


class BirthdayManualPaymentFactResponse(BaseModel):
    id: str
    amountKzt: int
    paymentKind: BirthdayPaymentKind | None = None
    method: ManualPaymentMethod
    receivedAt: datetime
    recordedByAdminId: str
    recordedByAdminName: str
    note: str | None = None
    source: Literal['manager_manual']
    createdAt: datetime

    @field_serializer('receivedAt', 'createdAt')
    def serialize_datetime(self, value: datetime) -> str:
        normalized = value if value.tzinfo is not None else value.replace(tzinfo=timezone.utc)
        return normalized.astimezone(timezone.utc).isoformat().replace('+00:00', 'Z')


class BirthdayManualRefundRequest(BaseModel):
    model_config = {'extra': 'forbid'}

    amountKzt: int = Field(gt=0, le=10_000_000)
    paymentFactId: str = Field(min_length=1, max_length=32)
    method: ManualPaymentMethod
    refundedAt: datetime | None = None
    idempotencyKey: str = Field(min_length=8, max_length=128)
    reason: str = Field(min_length=1, max_length=300)

    @field_validator('refundedAt')
    @classmethod
    def refunded_at_is_not_in_the_future(cls, value: datetime | None) -> datetime | None:
        if value is None:
            return value
        normalized = value if value.tzinfo is not None else value.replace(tzinfo=timezone.utc)
        if normalized.astimezone(timezone.utc) > datetime.now(timezone.utc):
            raise ValueError('A refund time cannot be in the future.')
        return value

    @field_validator('reason', mode='before')
    @classmethod
    def trim_reason(cls, value):
        return value.strip() if isinstance(value, str) else value


class BirthdayManualRefundResponse(BaseModel):
    id: str
    requestId: str
    paymentFactId: str | None = None
    amountKzt: int
    method: ManualPaymentMethod
    refundedAt: datetime
    recordedByAdminId: str
    reason: str
    source: Literal['manager_manual']
    idempotencyKey: str
    createdAt: datetime

    @field_serializer('refundedAt', 'createdAt')
    def serialize_datetime(self, value: datetime) -> str:
        normalized = value if value.tzinfo is not None else value.replace(tzinfo=timezone.utc)
        return normalized.astimezone(timezone.utc).isoformat().replace('+00:00', 'Z')
