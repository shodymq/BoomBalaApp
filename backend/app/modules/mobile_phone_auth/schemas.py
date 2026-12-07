from typing import Literal

from pydantic import BaseModel, ConfigDict, Field


class _Camel(BaseModel):
    model_config = ConfigDict(populate_by_name=True)


class PhoneAuthConfigResponse(_Camel):
    enabled: bool
    # False: phone sign-in only opens existing verified-phone accounts.
    registration_enabled: bool = Field(default=False, alias='registrationEnabled')
    locales: list[str] = ['ru', 'kk']


class PhoneOtpRequest(_Camel):
    phone: str = Field(min_length=8, max_length=24)
    locale: Literal['ru', 'kk'] = 'ru'


class PhoneOtpReauthRequest(_Camel):
    locale: Literal['ru', 'kk'] = 'ru'


class PhoneOtpRequestResponse(_Camel):
    verification_id: str = Field(alias='verificationId')
    expires_in_seconds: int = Field(alias='expiresInSeconds')
    resend_after_seconds: int = Field(alias='resendAfterSeconds')


class PhoneOtpVerifyRequest(_Camel):
    phone: str = Field(min_length=8, max_length=24)
    verification_id: str = Field(alias='verificationId', min_length=1, max_length=64)
    code: str = Field(min_length=6, max_length=6, pattern=r'^\d{6}$')


class PhoneLinkResponse(_Camel):
    phone: str
    verified: bool = True
