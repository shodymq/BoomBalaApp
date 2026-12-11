"""Unauthenticated Profile A contract endpoints, disabled without a test runtime."""
from dataclasses import dataclass
from typing import Protocol

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, ConfigDict, Field, SecretStr

from ...core.exceptions.http import DomainHTTPException
from ...core.network.client_ip import client_ip
from ...db.models import MobileUser
from ..mobile_auth.dependencies import get_mobile_auth_service
from ..mobile_auth.schemas import MobileAuthResponse
from ..mobile_auth.service import MobileAuthService
from .foundation import TrustedCredentialState
from .profile_a_credentials import ProfileACredentials
from .profile_a_lease import VerifiedCohortTransition

router = APIRouter()


class CredentialCheckpoint(Protocol):
    def enroll(self, user_id: str, generation: int) -> bool: ...
    def lookup(self, user_id: str) -> TrustedCredentialState | None: ...
    def cohort(self) -> VerifiedCohortTransition | None: ...


@dataclass(frozen=True)
class ProfileARuntime:
    credentials: ProfileACredentials
    checkpoint: CredentialCheckpoint


def get_profile_a_runtime() -> ProfileARuntime:
    # The application never installs a production (or staging) override in
    # this candidate. Absent trusted infrastructure is not an enablement path.
    raise DomainHTTPException(code='feature_unavailable', status_code=404,
                              message='This method of signing in is unavailable.')


class PasswordRequest(BaseModel):
    model_config = ConfigDict(hide_input_in_errors=True, extra='forbid')
    password: SecretStr = Field(min_length=1, max_length=1024)


class LookupRequest(PasswordRequest):
    phone: str = Field(min_length=12, max_length=12)


class RegistrationRequest(LookupRequest):
    consent_version: str = Field(alias='consentVersion', min_length=1, max_length=64)


class ResumeRequest(PasswordRequest):
    account_key: SecretStr = Field(alias='recoveryHandle', min_length=1, max_length=40)


class LimitedCapabilities(BaseModel):
    verifyPhone: bool = False
    changePhone: bool = False
    changePassword: bool = False
    passwordRecovery: bool = False
    submitBirthdayLead: bool = False
    deleteWithPassword: bool = False
    purchaseTickets: bool = False
    purchasePasses: bool = False
    spendLoyalty: bool = False


class LimitedAuthState(BaseModel):
    phoneStatus: str
    hasPassword: bool = True
    capabilities: LimitedCapabilities = Field(default_factory=LimitedCapabilities)


class ProfileAResponse(MobileAuthResponse):
    authState: LimitedAuthState


class ProfileARegistrationResponse(ProfileAResponse):
    recoveryHandle: str


def _context(request: Request, response: Response, runtime: ProfileARuntime, service: MobileAuthService):
    response.headers['Cache-Control'] = 'no-store'
    # Overrides are only for isolated FastAPI tests. No use as an alternate
    # sign-in route on real staging/production tenants.
    if not service.settings.is_test:
        get_profile_a_runtime()
    if request.headers.get('authorization') is not None:
        raise DomainHTTPException(code='invalid_credentials', status_code=401,
                                  message='Unable to complete authentication.')
    return runtime.credentials.client_fingerprint(client_ip(request, service.settings))


@router.post('/register', response_model=ProfileARegistrationResponse, status_code=201)
def register(payload: RegistrationRequest, request: Request, response: Response,
             runtime: ProfileARuntime = Depends(get_profile_a_runtime),
             service: MobileAuthService = Depends(get_mobile_auth_service)) -> ProfileARegistrationResponse:
    client = _context(request, response, runtime, service)
    key: str | None = None

    def enroll(db):
        nonlocal key
        registration = runtime.credentials.register(
            db, number=payload.phone, password=payload.password.get_secret_value(),
            consent_version=payload.consent_version, client_fingerprint=client,
            transition=runtime.checkpoint.cohort(),
        )
        if not runtime.checkpoint.enroll(registration.user_id, 1):
            raise DomainHTTPException(code='auth_temporarily_unavailable', status_code=503,
                                      message='Sign in is temporarily unavailable.')
        key = registration.account_key
        return db.get(MobileUser, registration.user_id)

    session = service.open_isolated_profile_a_session(enroll)
    return ProfileARegistrationResponse(**session.model_dump(), recoveryHandle=key,
                                        authState=LimitedAuthState(phoneStatus='unverified'))


@router.post('/login', response_model=ProfileAResponse)
def login(payload: LookupRequest, request: Request, response: Response,
          runtime: ProfileARuntime = Depends(get_profile_a_runtime),
          service: MobileAuthService = Depends(get_mobile_auth_service)) -> ProfileAResponse:
    client = _context(request, response, runtime, service)
    session = service.open_isolated_profile_a_session(lambda db: runtime.credentials.authenticate_lookup(
        db, number=payload.phone, password=payload.password.get_secret_value(), client_fingerprint=client,
        transition=runtime.checkpoint.cohort(), trusted_lookup=runtime.checkpoint.lookup,
    ))
    return ProfileAResponse(**session.model_dump(), authState=LimitedAuthState(phoneStatus='unverified'))


@router.post('/resume', response_model=ProfileAResponse)
def resume(payload: ResumeRequest, request: Request, response: Response,
           runtime: ProfileARuntime = Depends(get_profile_a_runtime),
           service: MobileAuthService = Depends(get_mobile_auth_service)) -> ProfileAResponse:
    client = _context(request, response, runtime, service)
    state = 'absent'

    def authorize(db):
        nonlocal state
        from ...db.models import MobilePhoneCredential

        user = runtime.credentials.resume(
            db, account_key=payload.account_key.get_secret_value(), password=payload.password.get_secret_value(),
            client_fingerprint=client, trusted_lookup=runtime.checkpoint.lookup,
        )
        credential = db.get(MobilePhoneCredential, user.id)
        state = 'unverified' if credential.state == 'unverified' else 'absent'
        return user

    session = service.open_isolated_profile_a_session(authorize)
    return ProfileAResponse(**session.model_dump(), authState=LimitedAuthState(phoneStatus=state))
