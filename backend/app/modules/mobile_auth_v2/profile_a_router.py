"""Unauthenticated Profile A contract endpoints, disabled without a test runtime."""
from dataclasses import dataclass
from typing import Literal, Protocol

from fastapi import APIRouter, Depends, Request, Response
from sqlalchemy import select
from pydantic import BaseModel, ConfigDict, Field, SecretStr

from ...core.exceptions.http import DomainHTTPException
from ...core.network.client_ip import client_ip
from ...db.models import MobilePhoneCredential, MobileUser
from ..mobile_auth.dependencies import get_mobile_access_token, get_mobile_auth_service
from ..mobile_auth.schemas import MobileAuthResponse
from ..mobile_auth.service import MobileAuthService
from .foundation import TrustedCredentialState, credential_may_authenticate
from .password_change import PasswordChangeCheckpoint, stage_and_commit_password_change
from .profile_a_credentials import PASSWORD_PROOF_TTL_SECONDS, ProfileACredentials
from .profile_a_lease import VerifiedCohortTransition

router = APIRouter()
reauth_router = APIRouter()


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


def get_password_change_checkpoint() -> PasswordChangeCheckpoint:
    raise DomainHTTPException(code='feature_unavailable', status_code=404,
                              message='This method of signing in is unavailable.')


class PasswordRequest(BaseModel):
    model_config = ConfigDict(hide_input_in_errors=True, extra='forbid')
    password: SecretStr = Field(min_length=1, max_length=1024)


class LookupRequest(PasswordRequest):
    phone: str = Field(min_length=10, max_length=24)


class RegistrationRequest(LookupRequest):
    consent_version: str = Field(alias='consentVersion', min_length=1, max_length=64)


class ResumeRequest(PasswordRequest):
    account_key: SecretStr = Field(alias='recoveryHandle', min_length=1, max_length=40)


class ProfileARegistrationResponse(MobileAuthResponse):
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
    return ProfileARegistrationResponse(**session.model_dump(), recoveryHandle=key)


@router.post('/login', response_model=MobileAuthResponse, response_model_exclude_none=True)
def login(payload: LookupRequest, request: Request, response: Response,
          runtime: ProfileARuntime = Depends(get_profile_a_runtime),
          service: MobileAuthService = Depends(get_mobile_auth_service)) -> MobileAuthResponse:
    client = _context(request, response, runtime, service)
    cohort = runtime.checkpoint.cohort()
    return service.open_isolated_profile_a_session(lambda db: runtime.credentials.authenticate_lookup(
        db, number=payload.phone, password=payload.password.get_secret_value(), client_fingerprint=client,
        transition=cohort, trusted_lookup=runtime.checkpoint.lookup,
    ), cohort=cohort)


@router.post('/resume', response_model=MobileAuthResponse, response_model_exclude_none=True)
def resume(payload: ResumeRequest, request: Request, response: Response,
           runtime: ProfileARuntime = Depends(get_profile_a_runtime),
           service: MobileAuthService = Depends(get_mobile_auth_service)) -> MobileAuthResponse:
    client = _context(request, response, runtime, service)
    cohort = runtime.checkpoint.cohort()
    return service.open_isolated_profile_a_session(lambda db: runtime.credentials.resume(
        db, account_key=payload.account_key.get_secret_value(), password=payload.password.get_secret_value(),
        client_fingerprint=client, trusted_lookup=runtime.checkpoint.lookup,
    ), cohort=cohort)

class PasswordReauthRequest(PasswordRequest):
    purpose: Literal['password_change', 'handle_rotate', 'account_deletion']


class PasswordReauthResponse(BaseModel):
    reauthProof: str
    expiresInSeconds: int


@reauth_router.post('/reauth/password', response_model=PasswordReauthResponse)
def password_reauth(
    payload: PasswordReauthRequest, request: Request, response: Response,
    runtime: ProfileARuntime = Depends(get_profile_a_runtime),
    service: MobileAuthService = Depends(get_mobile_auth_service),
    access_token: str = Depends(get_mobile_access_token),
) -> PasswordReauthResponse:
    response.headers['Cache-Control'] = 'no-store'
    if not service.settings.is_test:
        get_profile_a_runtime()
    db = service.user_repository.db
    user, session = service.authenticate_access_context(access_token)
    identity = (user.id, session.id)

    def is_current() -> bool:
        current_user, current_session = service.authenticate_access_context(access_token)
        return (current_user.id, current_session.id) == identity

    try:
        proof = runtime.credentials.stage_password_proof(
            db, user_id=identity[0], session_id=identity[1], purpose=payload.purpose,
            password=payload.password.get_secret_value(),
            client_fingerprint=runtime.credentials.client_fingerprint(client_ip(request, service.settings)),
            trusted_lookup=runtime.checkpoint.lookup, session_is_current=is_current,
        )
        db.commit()
    except Exception:
        db.rollback()
        raise
    return PasswordReauthResponse(reauthProof=proof, expiresInSeconds=PASSWORD_PROOF_TTL_SECONDS)


class PasswordChangeRequest(BaseModel):
    model_config = ConfigDict(hide_input_in_errors=True, extra='forbid')
    reauth_proof: SecretStr = Field(alias='reauthProof', min_length=1, max_length=128)
    new_password: SecretStr = Field(alias='newPassword', min_length=1, max_length=1024)


class PasswordChangeResponse(BaseModel):
    session: MobileAuthResponse


@router.post('/change', response_model=PasswordChangeResponse, response_model_exclude_none=True)
def password_change(
    payload: PasswordChangeRequest, request: Request, response: Response,
    runtime: ProfileARuntime = Depends(get_profile_a_runtime),
    checkpoint: PasswordChangeCheckpoint = Depends(get_password_change_checkpoint),
    service: MobileAuthService = Depends(get_mobile_auth_service),
    access_token: str = Depends(get_mobile_access_token),
) -> PasswordChangeResponse:
    response.headers['Cache-Control'] = 'no-store'
    if not service.settings.is_test:
        get_profile_a_runtime()
    user, current = service.authenticate_access_context(access_token)
    uid, sid, generation = user.id, current.id, current.v2_credential_generation
    if generation is None:
        get_password_change_checkpoint()
    db = service.user_repository.db

    hashed = runtime.credentials.hash_replacement_password(
        user_id=uid, password=payload.new_password.get_secret_value(),
        client_fingerprint=runtime.credentials.client_fingerprint(client_ip(request, service.settings)),
    )
    updated_generation = stage_and_commit_password_change(
        db, user_id=uid, session_id=sid, generation=generation,
        proof_digest=runtime.credentials.proof_digest(payload.reauth_proof.get_secret_value()),
        password_hash=hashed, handle_key_version=runtime.credentials.handle_key_version,
        checkpoint=checkpoint,
    )

    def authorize_replacement(session):
        # A later mutation may already have revoked this generation. Never
        # mint a replacement pair for a generation we did not establish.
        user = session.scalar(select(MobileUser).where(MobileUser.id == uid).with_for_update())
        credential = session.get(MobilePhoneCredential, uid, populate_existing=True)
        if (user is None or credential is None or credential.generation != updated_generation
                or not credential_may_authenticate(credential, checkpoint.lookup)):
            raise service.authentication_required_exception()
        return user

    return PasswordChangeResponse(session=service.open_isolated_profile_a_session(
        authorize_replacement, cohort=runtime.checkpoint.cohort(),
    ))
