from typing import Literal

from pydantic import BaseModel, ConfigDict, Field


class AccountDeletionRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    # Fresh Clerk session token minted by a NEW sign-in performed for this
    # request (re-confirmation of identity).
    clerk_session_token: str = Field(alias='clerkSessionToken', min_length=1)
    confirmation: str = Field(min_length=1)


class AccountDeletionResponse(BaseModel):
    status: Literal['deleted']
    identity_deletion: Literal['completed', 'pending'] = Field(alias='identityDeletion')

    model_config = ConfigDict(populate_by_name=True)
