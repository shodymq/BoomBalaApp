from datetime import datetime, timezone
from typing import Literal

from pydantic import BaseModel, Field, field_serializer, field_validator


ManualPaymentMethod = Literal['cash', 'card_terminal', 'bank_transfer', 'other_manual']


class BirthdayManualPaymentRequest(BaseModel):
    amountKzt: int = Field(gt=0, le=10_000_000)
    method: ManualPaymentMethod
    receivedAt: datetime | None = None
    idempotencyKey: str = Field(min_length=8, max_length=128)
    note: str | None = Field(default=None, max_length=300)


class BirthdayManualPaymentResponse(BaseModel):
    id: str
    requestId: str
    amountKzt: int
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
    method: ManualPaymentMethod
    refundedAt: datetime | None = None
    idempotencyKey: str = Field(min_length=8, max_length=128)
    reason: str = Field(min_length=1, max_length=300)

    @field_validator('reason', mode='before')
    @classmethod
    def trim_reason(cls, value):
        return value.strip() if isinstance(value, str) else value


class BirthdayManualRefundResponse(BaseModel):
    id: str
    requestId: str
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
