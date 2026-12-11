"""Internal Profile A lookup policy; not a public registration or login route."""
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from enum import Enum

from sqlalchemy import select
from sqlalchemy.orm import Session

from ...db.models import MobilePhoneCredential, MobileUser

TRANSITION_GRACE = timedelta(days=30)


class LookupEligibility(str, Enum):
    ELIGIBLE = 'eligible'
    EXPIRED = 'expired'
    NOT_APPLICABLE = 'not_applicable'
    AUTHORITY_REQUIRED = 'authority_required'


@dataclass(frozen=True)
class VerifiedCohortTransition:
    """From the verified external checkpoint, never reconstructed from a DB snapshot.

    An explicit active checkpoint without an activation timestamp means OTP has
    not been approved for this cohort. A missing checkpoint is not that state.
    Origin, freshness and monotonic revision checks belong to the adapter.
    """
    activated_at: datetime | None

    def __post_init__(self):
        if self.activated_at is not None and self.activated_at.utcoffset() is None:
            raise ValueError('Profile A transition requires a timezone-aware instant')


def unverified_lookup_eligibility(
    credential: MobilePhoneCredential,
    *,
    now: datetime,
    transition: VerifiedCohortTransition | None,
) -> LookupEligibility:
    """Does not authorise a session, a reset, or phone ownership."""
    if now.utcoffset() is None:
        raise ValueError('Profile A lookup requires a timezone-aware instant')
    if credential.state != 'unverified' or not credential.lookup_digest or credential.revoked_at is not None:
        return LookupEligibility.NOT_APPLICABLE
    if credential.lookup_mode == 'timed':
        deadline = credential.lease_expires_at
        if deadline is None or deadline.utcoffset() is None:
            return LookupEligibility.AUTHORITY_REQUIRED
    elif credential.lookup_mode == 'no_otp_launch':
        if transition is None or credential.lease_expires_at is not None:
            return LookupEligibility.AUTHORITY_REQUIRED
        if transition.activated_at is None:
            return LookupEligibility.ELIGIBLE
        deadline = transition.activated_at + TRANSITION_GRACE
    else:
        return LookupEligibility.AUTHORITY_REQUIRED
    return LookupEligibility.ELIGIBLE if now < deadline else LookupEligibility.EXPIRED


def profile_a_verification_deadline(
    credential: MobilePhoneCredential, *, now: datetime, transition: VerifiedCohortTransition | None,
) -> datetime | None:
    if (credential.lookup_mode != 'no_otp_launch' or transition is None
            or transition.activated_at is None or now < transition.activated_at
            or unverified_lookup_eligibility(credential, now=now, transition=transition)
            is not LookupEligibility.ELIGIBLE):
        return None
    return (transition.activated_at + TRANSITION_GRACE).astimezone(UTC)


def detach_expired_lookup(
    db: Session,
    *,
    account_id: str,
    now: datetime,
    transition: VerifiedCohortTransition | None,
) -> bool:
    """Remove only the expired phone lookup; caller owns the DB transaction.

    The same account → credential row lock order must be used before issuing
    any session from a lookup. Password, account key, data and sessions are not
    removed; ownership/reclaim always uses its independent verified workflow.
    """
    user = db.scalar(select(MobileUser).where(MobileUser.id == account_id)
                     .execution_options(populate_existing=True).with_for_update())
    if user is None or not user.is_active or user.deleted_at is not None:
        return False
    credential = db.scalar(select(MobilePhoneCredential).where(MobilePhoneCredential.user_id == account_id)
                           .execution_options(populate_existing=True).with_for_update())
    if credential is None or unverified_lookup_eligibility(
        credential, now=now, transition=transition,
    ) is not LookupEligibility.EXPIRED:
        return False
    credential.state = 'detached'
    credential.lookup_mode = 'timed'
    credential.lookup_digest = None
    credential.lease_expires_at = None
    return True
