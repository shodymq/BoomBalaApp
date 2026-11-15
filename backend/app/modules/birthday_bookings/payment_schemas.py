from datetime import datetime, timezone
from typing import Literal

from pydantic import BaseModel, Field, field_serializer


ManualPaymentMethod = Literal['cash', 'card_terminal', 'bank_transfer', 'other_manual']

# The first production booking release uses one fixed, manager-confirmed prepayment.
# Historical payment facts remain readable and valid; this constant applies only to
# newly recorded birthday prepayments.
BIRTHDAY_PREPAYMENT_KZT = 10_000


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
