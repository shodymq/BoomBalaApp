from __future__ import annotations

import logging
from dataclasses import dataclass
from datetime import UTC, date, datetime

from sqlalchemy import delete, func, select, update
from sqlalchemy.orm import Session

from ...core.exceptions.http import DomainHTTPException
from ...db.models.birthday_request import BirthdayRequest
from ...db.models.contact_lead import ContactLead
from ...db.models.customer_pass import CustomerPass
from ...db.models.issued_ticket import IssuedTicket
from ...db.models.mobile_child import MobileChild
from ...db.models.mobile_notification_device import MobileNotificationDevice
from ...db.models.mobile_otp_challenge import MobileOtpChallenge
from ...db.models.mobile_payment import MobilePayment
from ...db.models.mobile_session import MobileSession
from ...db.models.mobile_user import MobileUser
from ...db.models.visit import Visit
from ..mobile_auth.clerk_verifier import (
    ClerkSessionVerifier,
    ClerkTokenVerificationError,
)
from ..mobile_profile.service import MobileProfileService
from .clerk_deleter import ClerkIdentityDeleter

logger = logging.getLogger(__name__)

CONFIRMATION_WORD = 'DELETE'
REAUTH_MAX_TOKEN_AGE_SECONDS = 300
REDACTED = '[deleted]'

# Statuses that mean the customer still holds, or is owed, something.
_OPEN_PAYMENT_STATUSES = ('created', 'pending')
_FUTURE_BIRTHDAY_STATUSES = ('booked', 'paid', 'confirmed')


@dataclass(frozen=True)
class DeletionOutcome:
    identity_deletion: str  # 'completed' | 'pending'


class AccountDeletionService:
    def __init__(
        self,
        *,
        session: Session,
        profile_service: MobileProfileService,
        verifier: ClerkSessionVerifier,
        clerk_deleter: ClerkIdentityDeleter,
    ) -> None:
        self._db = session
        self._profile = profile_service
        self._verifier = verifier
        self._clerk = clerk_deleter

    # ---- public API -------------------------------------------------------

    def delete_with_reauthentication(
        self,
        *,
        user: MobileUser,
        clerk_session_token: str,
        confirmation: str,
    ) -> DeletionOutcome:
        user = self._own(user)
        if confirmation.strip() != CONFIRMATION_WORD:
            raise DomainHTTPException(
                code='confirmation_required',
                message='Type DELETE to confirm account deletion.',
                status_code=422,
            )
        self._reauthenticate(user, clerk_session_token)
        reasons = self.blocking_reasons(user)
        if reasons:
            raise DomainHTTPException(
                code='account_deletion_blocked',
                message='The account has active obligations that must be resolved first.',
                status_code=409,
                details=[{'field': reason, 'message': None} for reason in reasons],
            )
        return self.erase(user)

    def erase(self, user: MobileUser) -> DeletionOutcome:
        """Erase personal data. Staff-processed requests call this directly
        after verifying identity out of band (scripts/delete_mobile_account.py).
        Idempotent."""
        user = self._own(user)
        clerk_user_id = user.clerk_user_id
        self._remove_avatar(user)
        self._erase_local(user)
        identity = 'completed'
        if clerk_user_id:
            if self._clerk.delete(clerk_user_id):
                user.clerk_user_id = None
                self._db.add(user)
                self._db.commit()
            else:
                # The id stays on the (inactive) row so sign-in with that
                # Clerk identity keeps being refused and a retry can finish.
                identity = 'pending'
        return DeletionOutcome(identity_deletion=identity)

    def finalize_pending_identities(self) -> int:
        """Retry Clerk deletion for erased accounts. Returns how many finished."""
        pending = self._db.scalars(
            select(MobileUser).where(
                MobileUser.deleted_at.is_not(None),
                MobileUser.clerk_user_id.is_not(None),
            )
        ).all()
        done = 0
        for user in pending:
            if self._clerk.delete(user.clerk_user_id):
                user.clerk_user_id = None
                self._db.add(user)
                self._db.commit()
                done += 1
        return done

    def _own(self, user: MobileUser) -> MobileUser:
        """The row as seen by this service's own session."""
        return self._db.get(MobileUser, user.id) or user

    # ---- checks -----------------------------------------------------------

    def blocking_reasons(self, user: MobileUser) -> list[str]:
        db = self._db
        reasons: list[str] = []

        issued = db.scalar(
            select(func.count())
            .select_from(IssuedTicket)
            .join(MobilePayment, MobilePayment.id == IssuedTicket.mobile_payment_id)
            .where(
                MobilePayment.mobile_user_id == user.id,
                IssuedTicket.status == 'issued',
                # An unused ticket for a past visit date is not an obligation.
                (IssuedTicket.visit_date.is_(None))
                | (IssuedTicket.visit_date >= date.today()),
            )
        )
        if issued:
            reasons.append('valid_ticket')

        if db.scalar(
            select(func.count())
            .select_from(CustomerPass)
            .where(CustomerPass.mobile_user_id == user.id, CustomerPass.status == 'active')
        ):
            reasons.append('active_pass')

        if db.scalar(
            select(func.count())
            .select_from(MobilePayment)
            .where(
                MobilePayment.mobile_user_id == user.id,
                MobilePayment.status.in_(_OPEN_PAYMENT_STATUSES),
            )
        ):
            reasons.append('payment_in_progress')

        if db.scalar(
            select(func.count())
            .select_from(Visit)
            .where(Visit.mobile_user_id == user.id, Visit.status == 'active')
        ):
            reasons.append('visit_in_progress')

        today = date.today()
        if db.scalar(
            select(func.count())
            .select_from(BirthdayRequest)
            .where(
                BirthdayRequest.mobile_user_id == user.id,
                BirthdayRequest.status.in_(_FUTURE_BIRTHDAY_STATUSES),
                (BirthdayRequest.requested_date.is_(None))
                | (BirthdayRequest.requested_date >= today),
            )
        ):
            reasons.append('confirmed_birthday')
        return reasons

    def _reauthenticate(self, user: MobileUser, clerk_session_token: str) -> None:
        if not user.clerk_user_id:
            raise DomainHTTPException(
                code='reauthentication_unavailable',
                message='This account cannot be re-verified in the app. Contact support.',
                status_code=409,
            )
        try:
            identity = self._verifier.verify(
                clerk_session_token,
                max_token_age_seconds=REAUTH_MAX_TOKEN_AGE_SECONDS,
            )
        except ClerkTokenVerificationError as exc:
            raise DomainHTTPException(
                code='reauthentication_failed',
                message='Identity confirmation failed. Sign in again and retry.',
                status_code=403,
            ) from exc
        if identity.clerk_user_id != user.clerk_user_id:
            raise DomainHTTPException(
                code='reauthentication_failed',
                message='Identity confirmation does not match this account.',
                status_code=403,
            )

    # ---- erasure ----------------------------------------------------------

    def _remove_avatar(self, user: MobileUser) -> None:
        if user.avatar_url:
            try:
                self._profile.delete_avatar(user)
            except Exception:  # storage trouble must not block erasure
                logger.warning('Avatar removal failed during account erasure')
                user.avatar_url = None

    def _erase_local(self, user: MobileUser) -> None:
        db = self._db
        now = datetime.now(UTC)
        uid = user.id

        # Sessions and push tokens: revoke / delete everything.
        db.execute(
            update(MobileSession)
            .where(MobileSession.mobile_user_id == uid, MobileSession.revoked_at.is_(None))
            .values(revoked_at=now)
        )
        db.execute(delete(MobileNotificationDevice).where(MobileNotificationDevice.mobile_user_id == uid))
        db.execute(delete(MobileOtpChallenge).where(MobileOtpChallenge.mobile_user_id == uid))

        # Children: delete when nothing restricts it, otherwise anonymise.
        for child in db.scalars(select(MobileChild).where(MobileChild.user_id == uid)).all():
            referenced = db.scalar(
                select(func.count()).select_from(Visit).where(Visit.child_id == child.id)
            ) or db.scalar(
                select(func.count()).select_from(CustomerPass).where(CustomerPass.child_id == child.id)
            )
            if referenced:
                child.name = REDACTED
                child.birth_date = date(1900, 1, 1)
                db.add(child)
            else:
                db.delete(child)

        # Birthday requests and contact leads: strip personal data, keep the
        # business and financial facts (amounts, statuses, dates).
        for lead in db.scalars(
            select(BirthdayRequest).where(BirthdayRequest.mobile_user_id == uid)
        ).all():
            lead.customer_name = REDACTED
            lead.phone = REDACTED
            lead.child_name = None
            lead.child_age = None
            lead.notes = None
            lead.admin_note = None
            lead.child_name_snapshot = None
            lead.child_birth_date_snapshot = None
            lead.source_referrer = None
            db.add(lead)
        for contact in db.scalars(
            select(ContactLead).where(ContactLead.mobile_user_id == uid)
        ).all():
            contact.customer_name = REDACTED
            contact.phone = REDACTED
            contact.email = None
            contact.message = None
            db.add(contact)

        # The account row itself: kept only as an inactive, anonymous anchor
        # for payments, visits, passes and the loyalty ledger.
        user.phone = None
        user.email = None
        user.first_name = None
        user.last_name = None
        user.avatar_url = None
        user.child_birth_date = None
        user.password_hash = None
        user.privacy_consent_at = None
        user.privacy_consent_version = None
        user.onboarding_completed_at = None
        user.is_active = False
        user.deleted_at = now
        db.add(user)
        db.commit()
