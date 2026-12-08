from pydantic import BaseModel, EmailStr, Field


class OTPRequest(BaseModel):
    phone: str = Field(min_length=8, max_length=20)


class OTPRequestResponse(BaseModel):
    verification_id: str
    expires_in_seconds: int
    resend_after_seconds: int


class OTPVerifyRequest(BaseModel):
    phone: str = Field(min_length=8, max_length=20)
    code: str = Field(min_length=6, max_length=6, pattern=r'^\d{6}$')
    verification_id: str = Field(min_length=1, max_length=64)


class DevLoginRequest(BaseModel):
    phone: str = Field(min_length=8, max_length=20)
    verification_id: str = Field(min_length=1, max_length=64)
    credential: str = Field(min_length=32, max_length=128)


class StageDeviceChallengeResponse(BaseModel):
    challenge_id: str
    message: str
    expires_in_seconds: int


class StageDeviceExchangeRequest(BaseModel):
    challenge_id: str = Field(pattern=r'^sdev_[0-9a-f]{32}$')
    message: str = Field(min_length=120, max_length=260, pattern=r'^[A-Za-z0-9_-]+$')
    signature: str = Field(min_length=10, max_length=96, pattern=r'^[A-Za-z0-9_-]+$')


class MobileEmailRegistrationRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=128)


class MobileEmailLoginRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=128)
    captcha_id: str | None = Field(default=None, min_length=1)
    captcha_answer: str | None = Field(default=None, min_length=1, max_length=16)


class MobileRefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=1)


class MobileClerkExchangeRequest(BaseModel):
    session_token: str = Field(min_length=1)


class MobileCurrentUserResponse(BaseModel):
    id: str
    phone: str | None = None
    email: EmailStr | None = None


class MobileAuthResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = 'bearer'
    expires_in_seconds: int
    refresh_expires_in_seconds: int
    user: MobileCurrentUserResponse
