"""Serialises new personal data / obligations against account deletion.

Every flush that inserts a row owned by a mobile user first takes the user's
row lock (SELECT ... FOR UPDATE) and re-reads its deletion state. Account
deletion holds the same lock from its blocker check to its commit, so a
concurrent creator either commits before the check (and is then seen by it)
or waits and is refused afterwards. No creator can slip a row past an erasure.

Applies to inserts only; updates of existing rows (e.g. a payment callback
completing an already-open payment) are never blocked here.
"""

from __future__ import annotations

from sqlalchemy import event, select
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


def _check_new_rows(session: Session, flush_context, instances) -> None:  # noqa: ANN001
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
    with session.no_autoflush:
        for owner, blocks_when_scheduled in wanted.items():
            row = session.execute(
                select(MobileUser.is_active, MobileUser.deleted_at, MobileUser.deletion_requested_at)
                .where(MobileUser.id == owner)
                .with_for_update()
            ).first()
            if row is None:
                continue  # let the foreign key report a missing owner
            _active, deleted_at, requested_at = row
            if deleted_at is not None:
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
