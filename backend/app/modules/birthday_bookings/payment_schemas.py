from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field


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
