"""Read-only Profile A Security Center views for the isolated runtime."""
from datetime import UTC, datetime
from re import fullmatch

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel
from sqlalchemy import func, select

from ...core.exceptions.http import DomainHTTPException
from ...db.models import MobilePhoneCredential, MobileRecoveryCode, MobileSession, MobileUser, MobileUserIdentity
from ..mobile_auth.dependencies import get_mobile_access_token, get_mobile_auth_service
from ..mobile_auth.service import MobileAuthService
from ..mobile_sign_in_methods.schemas import SignInIdentityOut, SignInMethodsResponse
from .profile_a_router import ProfileARuntime, get_profile_a_runtime

router = APIRouter()


class RecoveryCodeStatus(BaseModel):
    remainingCount: int
    issuedAt: datetime | None


class AccountSecurityView(BaseModel):
    hasPassword: bool
    signInMethods: SignInMethodsResponse
    recoveryCodes: RecoveryCodeStatus


class ActiveSessionView(BaseModel):
    sessionId: str
    current: bool
    createdAt: datetime
    lastUsedAt: datetime | None
    expiresAt: datetime


class ActiveSessionsResponse(BaseModel):
    items: list[ActiveSessionView]


def _context(response: Response, service: MobileAuthService, access_token: str):
    response.headers['Cache-Control'] = 'no-store'
    if not service.settings.is_test:
        get_profile_a_runtime()
    return service.authenticate_access_context(access_token)


@router.get('/me/security', response_model=AccountSecurityView)
def account_security(
    response: Response,
    runtime: ProfileARuntime = Depends(get_profile_a_runtime),
    service: MobileAuthService = Depends(get_mobile_auth_service),
    access_token: str = Depends(get_mobile_access_token),
) -> AccountSecurityView:
    user, _ = _context(response, service, access_token)
    db = service.user_repository.db
    credential = db.get(MobilePhoneCredential, user.id)
    remaining, issued = 0, None
    live = bool(credential and credential.state in {'unverified', 'detached', 'verified'}
                and credential.revoked_at is None)
    if live and credential is not None:
        remaining, issued = db.execute(
            select(func.count(MobileRecoveryCode.digest).filter(MobileRecoveryCode.consumed_at.is_(None)),
                   func.max(MobileRecoveryCode.issued_at)).where(
                MobileRecoveryCode.user_id == user.id, MobileRecoveryCode.generation == credential.generation,
            )
        ).one()
    # Existing identity DTO with only display fields; never expose Clerk subjects,
    # credential digests, local handles, or recovery code material.
    identities = db.scalars(select(MobileUserIdentity).where(
        MobileUserIdentity.mobile_user_id == user.id, MobileUserIdentity.provider == 'clerk',
    ).order_by(MobileUserIdentity.created_at, MobileUserIdentity.id)).all()
    methods = SignInMethodsResponse(
        identities=[SignInIdentityOut(id=row.id, method=row.method, created_at=row.created_at) for row in identities],
        phone=user.phone if user.phone_verified_at is not None else None,
        # Opt-in OTP phone sign-in is not enabled by displaying this view.
        phone_sign_in=False,
    )
    return AccountSecurityView(hasPassword=live, signInMethods=methods,
                               recoveryCodes=RecoveryCodeStatus(remainingCount=remaining, issuedAt=issued))


@router.get('/me/sessions', response_model=ActiveSessionsResponse)
def active_sessions(
    response: Response,
    runtime: ProfileARuntime = Depends(get_profile_a_runtime),
    service: MobileAuthService = Depends(get_mobile_auth_service),
    access_token: str = Depends(get_mobile_access_token),
) -> ActiveSessionsResponse:
    user, current = _context(response, service, access_token)
    db = service.user_repository.db
    rows = db.scalars(select(MobileSession).where(
        MobileSession.mobile_user_id == user.id,
        MobileSession.revoked_at.is_(None),
        MobileSession.expires_at > datetime.now(UTC),
    ).order_by(MobileSession.created_at.desc(), MobileSession.id.desc())).all()
    items = []
    for row in rows:
        try:
            service._ensure_v2_session_current(user, row)
        except DomainHTTPException as exc:
            if exc.status_code != 401:
                raise
            continue
        items.append(ActiveSessionView(sessionId=row.id, current=row.id == current.id,
                                       createdAt=row.created_at, lastUsedAt=row.last_used_at,
                                       expiresAt=row.expires_at))
    return ActiveSessionsResponse(items=items)

@router.delete('/me/sessions/{session_id}', status_code=204)
def revoke_session(
    session_id: str, response: Response,
    runtime: ProfileARuntime = Depends(get_profile_a_runtime),
    service: MobileAuthService = Depends(get_mobile_auth_service),
    access_token: str = Depends(get_mobile_access_token),
) -> Response:
    user, _ = _context(response, service, access_token)
    not_found = DomainHTTPException(code='session_not_found', status_code=404, message='Session not found.')
    if fullmatch(r'[0-9a-f]{32}', session_id) is None:
        raise not_found
    db = service.user_repository.db
    try:
        # The same account lock serialises V2 proof, erasure and credential
        # mutations; repeat caller authentication after acquiring it.
        db.scalar(select(MobileUser).where(MobileUser.id == user.id)
                  .execution_options(populate_existing=True).with_for_update())
        user, _ = service.authenticate_access_context(access_token)
        target = db.scalar(select(MobileSession).where(
            MobileSession.id == session_id, MobileSession.mobile_user_id == user.id,
        ).execution_options(populate_existing=True).with_for_update())
        if target is None:
            raise not_found
        if target.revoked_at is None and target.expires_at > datetime.now(UTC):
            service.revoke_v2_session_authority(target)
            target.revoked_at = datetime.now(UTC)
        db.commit()
    except Exception:
        db.rollback()
        raise
    return Response(status_code=204, headers={'Cache-Control': 'no-store'})
