from typing import Literal

from pydantic import BaseModel, ConfigDict, Field

from ...core.security.passwords import V2_PASSWORD_MAX_LENGTH, V2_PASSWORD_MIN_LENGTH


class _Camel(BaseModel):
    model_config = ConfigDict(populate_by_name=True)


class PasswordPolicyV2(_Camel):
    min_length: int = Field(default=V2_PASSWORD_MIN_LENGTH, alias='minLength')
    max_length: int = Field(default=V2_PASSWORD_MAX_LENGTH, alias='maxLength')
    normalization: Literal['NFKC'] = 'NFKC'
    composition_rules: Literal[False] = Field(default=False, alias='compositionRules')


class DormantPhoneV2Config(_Camel):
    registration_enabled: Literal[False] = Field(default=False, alias='registrationEnabled')
    login_enabled: Literal[False] = Field(default=False, alias='loginEnabled')
    resume_enabled: Literal[False] = Field(default=False, alias='resumeEnabled')
    recovery_enabled: Literal[False] = Field(default=False, alias='recoveryEnabled')
    verification_enabled: Literal[False] = Field(default=False, alias='verificationEnabled')
    password_reauth_enabled: Literal[False] = Field(default=False, alias='passwordReauthEnabled')
    otp_transports: list[str] = Field(default_factory=list, alias='otpTransports')
    password_policy: PasswordPolicyV2 = Field(default_factory=PasswordPolicyV2, alias='passwordPolicy')


class PhoneAuthConfigResponse(_Camel):
    enabled: bool
    # False: phone sign-in only opens existing verified-phone accounts.
    registration_enabled: bool = Field(default=False, alias='registrationEnabled')
    locales: list[str] = ['ru', 'kk']
    phone_v2: DormantPhoneV2Config = Field(default_factory=DormantPhoneV2Config, alias='phoneV2')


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
