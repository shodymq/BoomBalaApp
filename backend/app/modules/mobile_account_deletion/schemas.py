from typing import Literal

import re

from pydantic import BaseModel, ConfigDict, Field, SecretStr, field_validator, model_validator


class AccountDeletionRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    # Clerk session token minted by a NEW sign-in performed for this request.
    # The server requires Clerk's `fva` claim to show the first factor was
    # verified within the last few minutes (not just a fresh token `iat`).
    clerk_session_token: str | None = Field(default=None, alias='clerkSessionToken', min_length=1)
    # Alternative for phone-verified accounts: a fresh code issued by
    # POST /mobile/auth/phone/reauth/request to the account's own number.
    phone_verification_id: str | None = Field(default=None, alias='phoneVerificationId', min_length=1, max_length=64)
    phone_code: str | None = Field(default=None, alias='phoneCode', pattern=r'^\d{6}$')
    password_reauth_proof: SecretStr | None = Field(default=None, alias='passwordReauthProof', min_length=1, max_length=128)
    confirmation: str = Field(min_length=1)
    # Apple users only: the one-time authorization code from the same fresh
    # Sign in with Apple. Exchanged at Apple and revoked server-side, because
    # Clerk holds no Apple token for native ID-token sign-ins.
    apple_authorization_code: str | None = Field(
        default=None, alias='appleAuthorizationCode', min_length=1, max_length=2048
    )

    @model_validator(mode='after')
    def _exactly_one_proof(self) -> 'AccountDeletionRequest':
        phone = (self.phone_verification_id is not None) or (self.phone_code is not None)
        if phone and (self.phone_verification_id is None or self.phone_code is None):
            raise ValueError('phoneVerificationId and phoneCode go together')
        password = self.password_reauth_proof is not None
        if sum((phone, self.clerk_session_token is not None, password)) != 1:
            raise ValueError('provide one reauthentication method')
        if password and self.apple_authorization_code is not None:
            raise ValueError('Apple authorization requires its existing reauthentication flow')
        return self


class AccountDeletionResponse(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    # 'deleted': personal data erased now. 'scheduled': obligations (valid
    # ticket/pass, open payment, ...) remain; the account stays usable for
    # them, takes no new ones and is erased automatically when they are gone.
    status: Literal['deleted', 'scheduled']
    identity_deletion: Literal['completed', 'pending', 'not_applicable'] = Field(alias='identityDeletion')
    apple_revocation: Literal['not_applicable', 'revoked', 'not_confirmed'] = Field(alias='appleRevocation')
    blockers: list[str] = []


_EMAIL = re.compile(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')


def normalize_contact(value: str) -> str:
    """Canonical e-mail (lower case) or phone (+7XXXXXXXXXX). Raises ValueError."""
    v = ''.join(ch for ch in value.strip() if ch.isprintable())
    if '@' in v:
        if not _EMAIL.match(v):
            raise ValueError('invalid e-mail')
        return v.lower()
    digits = re.sub(r'\D', '', v)
    if len(digits) == 11 and digits[0] in '78':
        return '+7' + digits[1:]
    if len(digits) == 10:
        return '+7' + digits
    if 8 <= len(digits) <= 15 and v.startswith('+'):
        return '+' + digits
    raise ValueError('invalid phone')


class PublicDeletionRequest(BaseModel):
    contact: str = Field(min_length=3, max_length=255)
    note: str | None = Field(default=None, max_length=1000)

    @field_validator('contact')
    @classmethod
    def _contact(cls, v: str) -> str:
        return normalize_contact(v)

    @field_validator('note')
    @classmethod
    def _note(cls, v: str | None) -> str | None:
        if v is None:
            return None
        return ''.join(ch for ch in v if ch.isprintable() or ch == '\n').strip() or None


class PublicDeletionReceipt(BaseModel):
    # Identical for every input: the endpoint never reveals whether an
    # account exists.
    received: bool = True
    reference: str
