from pydantic import BaseModel, Field


class ErrorDetail(BaseModel):
    field: str | None = None
    message: str


class ErrorBody(BaseModel):
    code: str
    message: str
    details: list[ErrorDetail] = Field(default_factory=list)
    retryAfterSeconds: int | None = Field(default=None, ge=1)


class ErrorResponse(BaseModel):
    error: ErrorBody
