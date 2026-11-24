from typing import Literal

from pydantic import BaseModel, ConfigDict, Field


class AccountDeletionRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    # Clerk session token minted by a NEW sign-in performed for this request.
    # The server requires Clerk's `fva` claim to show the first factor was
    # verified within the last few minutes (not just a fresh token `iat`).
    clerk_session_token: str = Field(alias='clerkSessionToken', min_length=1)
    confirmation: str = Field(min_length=1)


class AccountDeletionResponse(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    # 'deleted': personal data erased now. 'scheduled': obligations (valid
    # ticket/pass, open payment, ...) remain; the account stays usable for
    # them, takes no new ones and is erased automatically when they are gone.
    status: Literal['deleted', 'scheduled']
    identity_deletion: Literal['completed', 'pending', 'not_applicable'] = Field(alias='identityDeletion')
    apple_revocation: Literal['not_applicable', 'revoked', 'not_confirmed'] = Field(alias='appleRevocation')
    blockers: list[str] = []


class PublicDeletionRequest(BaseModel):
    contact: str = Field(min_length=3, max_length=255)
    note: str | None = Field(default=None, max_length=1000)


class PublicDeletionReceipt(BaseModel):
    # Identical for every input: the endpoint never reveals whether an
    # account exists.
    received: bool = True
    reference: str
