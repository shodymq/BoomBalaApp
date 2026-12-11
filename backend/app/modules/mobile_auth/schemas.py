from datetime import datetime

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


class MobileAuthCapabilitiesV2(BaseModel):
    verifyPhone: bool = False
    changePhone: bool = False
    changePassword: bool = False
    passwordRecovery: bool = False
    submitBirthdayLead: bool = False
    deleteWithPassword: bool = False
    purchaseTickets: bool = False
    purchasePasses: bool = False
    spendLoyalty: bool = False


class MobileAuthStateV2(BaseModel):
    phoneStatus: str
    hasPassword: bool = True
    capabilities: MobileAuthCapabilitiesV2 = Field(default_factory=MobileAuthCapabilitiesV2)
    phoneVerificationDeadlineAt: datetime | None = None


class MobileCurrentUserExtendedResponse(MobileCurrentUserResponse):
    authState: MobileAuthStateV2 | None = None


class MobileAuthResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = 'bearer'
    expires_in_seconds: int
    refresh_expires_in_seconds: int
    user: MobileCurrentUserResponse
    authState: MobileAuthStateV2 | None = None
