from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field, model_validator


class LinkClerkIdentityRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    # Clerk session from a NEW Google/Apple sign-in done for this request.
    clerk_session_token: str = Field(alias='clerkSessionToken', min_length=1)


class UnlinkRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    clerk_session_token: str | None = Field(default=None, alias='clerkSessionToken', min_length=1)
    phone_verification_id: str | None = Field(default=None, alias='phoneVerificationId', min_length=1, max_length=64)
    phone_code: str | None = Field(default=None, alias='phoneCode', pattern=r'^\d{6}$')

    @model_validator(mode='after')
    def _one_proof(self) -> 'UnlinkRequest':
        phone = self.phone_verification_id is not None or self.phone_code is not None
        if phone and (self.phone_verification_id is None or self.phone_code is None):
            raise ValueError('phoneVerificationId and phoneCode go together')
        if phone == (self.clerk_session_token is not None):
            raise ValueError('provide either clerkSessionToken or a phone verification')
        return self


class SignInIdentityOut(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    id: str
    method: str  # google | apple | email | unknown
    created_at: datetime | None = Field(default=None, serialization_alias='createdAt')


class SignInMethodsResponse(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    identities: list[SignInIdentityOut]
    phone: str | None = None
    phone_sign_in: bool = Field(serialization_alias='phoneSignIn')


class ChangePhoneRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)
    phone: str = Field(min_length=8, max_length=24)
    # From POST /mobile/auth/phone/link/request sent to the NEW number.
    verification_id: str = Field(alias='verificationId', min_length=1, max_length=64)
    code: str = Field(pattern=r'^\d{6}$')
    # Fresh Google/Apple sign-in of this account.
    clerk_session_token: str = Field(alias='clerkSessionToken', min_length=1)
