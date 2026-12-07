"""Serialises new personal data / obligations against account deletion.

Every flush that inserts a row owned by a mobile user first takes the user's
row lock (SELECT ... FOR UPDATE) and re-reads its deletion state. Account
deletion holds the same lock from its blocker check to its commit, so a
concurrent creator either commits before the check (and is then seen by it)
or waits and is refused afterwards. No creator can slip a row past an erasure.

Inserts are guarded as above. Updates of the account row itself are guarded
too: once the account is erased (deleted_at set IN THE DATABASE, not in a stale
in-memory copy) nothing may write personal data or re-activate it, so a profile
PATCH / avatar upload that authenticated before the erasure cannot bring the
data back. Clearing values (None) stays allowed: erasure and the avatar/Clerk
retries do exactly that. Updates of other rows (e.g. a payment callback
completing an already-open payment) are never blocked here.
"""

from __future__ import annotations

from sqlalchemy import event, inspect, select
from sqlalchemy.orm import Session

from ..core.exceptions.http import DomainHTTPException
from .models.birthday_request import BirthdayRequest
from .models.contact_lead import ContactLead
from .models.mobile_child import MobileChild
from .models.mobile_notification_device import MobileNotificationDevice
from .models.mobile_payment import MobilePayment
from .models.mobile_session import MobileSession
from .models.mobile_user import MobileUser

# model -> (owner attribute, blocked while deletion is merely scheduled?)
_GUARDED: dict[type, tuple[str, bool]] = {
    MobilePayment: ('mobile_user_id', True),
    MobileChild: ('user_id', True),
    MobileNotificationDevice: ('mobile_user_id', True),
    ContactLead: ('mobile_user_id', True),
    BirthdayRequest: ('mobile_user_id', True),
    # A scheduled account may still sign in to show its ticket.
    MobileSession: ('mobile_user_id', False),
}


# Columns of the account row that carry personal data or its liveness.
_USER_PII_COLUMNS = (
    'phone',
    'phone_verified_at',
    'email',
    'first_name',
    'last_name',
    'avatar_url',
    'clerk_user_id',
    'password_hash',
    'child_birth_date',
    'privacy_consent_at',
    'privacy_consent_version',
    'onboarding_completed_at',
)


def _writes_personal_data(user: MobileUser) -> bool:
    state = inspect(user)
    for name in _USER_PII_COLUMNS:
        hist = state.attrs[name].history
        if hist.has_changes() and any(v is not None for v in hist.added):
            return True
    hist = state.attrs['is_active'].history
    return bool(hist.has_changes() and any(v is True for v in hist.added))


def _check_user_updates(session: Session) -> None:
    """Refuse to write personal data onto an account erased by someone else."""
    candidates = [
        obj.id
        for obj in session.dirty
        if isinstance(obj, MobileUser) and obj.id and _writes_personal_data(obj)
    ]
    if not candidates:
        return
    with session.no_autoflush:
        for uid in candidates:
            deleted_at = session.execute(
                select(MobileUser.deleted_at).where(MobileUser.id == uid).with_for_update()
            ).scalar_one_or_none()
            if deleted_at is not None:
                raise DomainHTTPException(
                    code='account_unavailable',
                    message='This account is no longer available.',
                    status_code=409,
                )


def _check_new_rows(session: Session, flush_context, instances) -> None:  # noqa: ANN001
    _check_user_updates(session)
    wanted: dict[str, bool] = {}
    for obj in session.new:
        spec = _GUARDED.get(type(obj))
        if spec is None:
            continue
        owner = getattr(obj, spec[0], None)
        if owner:
            wanted[owner] = wanted.get(owner, False) or spec[1]
    if not wanted:
        return
    # A login session is never created for a deactivated account (defense in
    # depth behind each sign-in path's own check).
    session_owners = {getattr(o, 'mobile_user_id', None) for o in session.new if isinstance(o, MobileSession)}
    with session.no_autoflush:
        for owner, blocks_when_scheduled in wanted.items():
            row = session.execute(
                select(MobileUser.is_active, MobileUser.deleted_at, MobileUser.deletion_requested_at)
                .where(MobileUser.id == owner)
                .with_for_update()
            ).first()
            if row is None:
                continue  # let the foreign key report a missing owner
            active, deleted_at, requested_at = row
            if deleted_at is not None or (not active and owner in session_owners):
                raise DomainHTTPException(
                    code='account_unavailable',
                    message='This account is no longer available.',
                    status_code=409,
                )
            if requested_at is not None and blocks_when_scheduled:
                raise DomainHTTPException(
                    code='account_deletion_pending',
                    message='Account deletion is in progress; new requests are not accepted.',
                    status_code=409,
                )


def register() -> None:
    if not event.contains(Session, 'before_flush', _check_new_rows):
        event.listen(Session, 'before_flush', _check_new_rows)


register()
