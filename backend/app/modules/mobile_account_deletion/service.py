from __future__ import annotations

from collections.abc import Callable
import logging
from dataclasses import dataclass
from datetime import UTC, date, datetime, timedelta

from sqlalchemy import delete, func, or_, select, update
from sqlalchemy.orm import Session

from ...core.exceptions.http import DomainHTTPException
from ...db.models.birthday_booking_audit import BirthdayBookingAudit
from ...db.models.birthday_booking_command import BirthdayBookingCommand
from ...db.models.birthday_payment_fact import BirthdayPaymentFact
from ...db.models.birthday_request import BirthdayRequest
from ...db.models.birthday_slot_reservation import BirthdaySlotReservation
from ...db.models.contact_lead import ContactLead
from ...db.models.customer_pass import CustomerPass
from ...db.models.issued_ticket import IssuedTicket
from ...db.models.mobile_child import MobileChild
from ...db.models.mobile_notification_device import MobileNotificationDevice
from ...db.models.auth_throttle_state import AuthThrottleState
from ...db.models.mobile_otp_challenge import MobileOtpChallenge
from ...db.models.push_campaign_delivery import PushCampaignDelivery
from ...db.models.mobile_payment import MobilePayment
from ...db.models.mobile_phone_credential import MobilePasswordReauthProof, MobilePhoneCredential, MobileRecoveryCode
from ...db.models.mobile_session import MobileSession
from ...db.models.mobile_user import MobileUser
from ...db.models.mobile_user_identity import MobileUserIdentity
from ...db.models.visit import Visit
from ..mobile_auth.clerk_verifier import (
    ClerkSessionVerifier,
    ClerkTokenVerificationError,
)
from ..leads.outbox import enqueue_redaction, suppress_unsent_created
from ..mobile_auth_v2.foundation import consume_password_proof
from ..mobile_auth_v2.session_authority import V2AuthorityUnavailable
from ..mobile_profile.service import MobileProfileService
from .clerk_deleter import ClerkIdentityDeleter
from .journal import DeletionJournal

logger = logging.getLogger(__name__)

CONFIRMATION_WORD = 'DELETE'
REAUTH_MAX_TOKEN_AGE_SECONDS = 300
REAUTH_MAX_FACTOR_AGE_MINUTES = 5
REDACTED = '[deleted]'

# Statuses that mean the customer still holds, or is owed, something.
_OPEN_PAYMENT_STATUSES = ('created', 'pending')
_FUTURE_BIRTHDAY_STATUSES = ('booked', 'paid', 'confirmed')


@dataclass(frozen=True)
class DeletionOutcome:
    status: str  # 'deleted' | 'scheduled'
    identity_deletion: str = 'completed'  # 'completed' | 'pending' | 'not_applicable'
    apple_revocation: str = 'not_applicable'  # see IdentityDeletionResult
    blockers: tuple[str, ...] = ()


@dataclass(frozen=True)
class MaintenanceReport:
    erased_scheduled: int = 0
    identities_finalized: int = 0
    avatars_cleaned: int = 0
    escalated_user_ids: tuple[str, ...] = ()
    apple_unconfirmed_user_ids: tuple[str, ...] = ()


def aggregate_apple(results: list[str]) -> str:
    """One outcome for all identities: any unconfirmed grant wins."""
    if 'not_confirmed' in results:
        return 'not_confirmed'
    if 'revoked' in results:
        return 'revoked'
    return 'not_applicable'


class AccountDeletionService:
    def __init__(
        self,
        *,
        session: Session,
        profile_service: MobileProfileService,
        verifier: ClerkSessionVerifier,
        clerk_deleter: ClerkIdentityDeleter,
        escalation_days: int = 14,
        journal: DeletionJournal | None = None,
        phone_reauth=None,
    ) -> None:
        self._phone_reauth = phone_reauth  # (user, verification_id, code) -> None, raises on failure
        self._journal = journal or DeletionJournal(None, required=False)
        self._db = session
        self._profile = profile_service
        self._verifier = verifier
        self._clerk = clerk_deleter
        self._escalation_days = escalation_days

    @property
    def session(self) -> Session:
        return self._db

    # ---- public API -------------------------------------------------------

    def delete_with_reauthentication(
        self,
        *,
        user: MobileUser,
        clerk_session_token: str | None = None,
        confirmation: str,
        apple_authorization_code: str | None = None,
        phone_verification_id: str | None = None,
        phone_code: str | None = None,
    ) -> DeletionOutcome:
        user = self._own(user)
        if confirmation.strip() != CONFIRMATION_WORD:
            raise DomainHTTPException(
                code='confirmation_required',
                message='Type DELETE to confirm account deletion.',
                status_code=422,
            )
        reauth_subject = user.clerk_user_id
        if clerk_session_token is not None:
            # The Apple code comes from the same fresh sign-in, so H-01 binds
            # it to the identity that just re-authenticated.
            reauth_subject = self._reauthenticate(user, clerk_session_token)
        elif phone_verification_id and phone_code and self._phone_reauth is not None:
            self._phone_reauth(user, phone_verification_id, phone_code)
        else:
            raise DomainHTTPException(
                code='reauthentication_failed',
                message='Identity confirmation failed. Sign in again and retry.',
                status_code=403,
            )
        apple_unconfirmed = False
        if apple_authorization_code and user.apple_revoked_at is None:
            # The code expires in minutes, so revoke now, also for a deletion
            # that is only scheduled. Failure is reported, never blocking:
            # Apple's guidance is to complete the deletion anyway.
            result = self._clerk.revoke_with_authorization_code(
                apple_authorization_code, clerk_user_id=reauth_subject
            )
            if result == 'revoked':
                user.apple_revoked_at = datetime.now(UTC)
                self._db.add(user)
                self._db.commit()
            else:
                apple_unconfirmed = True
        return self.request_deletion(user, channel='app', apple_unconfirmed=apple_unconfirmed)


    def delete_with_password_proof(
        self, *, user: MobileUser, confirmation: str, session_id: str, proof_digest: str,
        session_is_current: Callable[[], bool], record_tombstone: Callable[[], bool],
    ) -> DeletionOutcome:
        """Run the existing erasure workflow after an isolated Profile A step-up."""
        if confirmation.strip() != CONFIRMATION_WORD:
            raise DomainHTTPException(code='confirmation_required',
                                      message='Type DELETE to confirm account deletion.', status_code=422)
        if not self._journal.required_and_configured:
            raise DomainHTTPException(code='deletion_journal_unavailable',
                                      message='Account deletion is temporarily unavailable.', status_code=503)
        try:
            locked = self._lock_by_id(user.id)
            if (locked is None or not locked.is_active or locked.deleted_at is not None
                    or not consume_password_proof(self._db, digest=proof_digest, account_id=user.id,
                                                  session_id=session_id, purpose='account_deletion')
                    or not session_is_current()):
                raise DomainHTTPException(code='invalid_or_expired_proof', status_code=401,
                                          message='Identity confirmation failed.')
            reasons = self.blocking_reasons(locked)
            if reasons:
                # Preserve access to existing obligations; the native deferred
                # deletion worker and journal own eventual terminal erasure.
                return self._schedule(locked, 'app', reasons)
            if locked.deletion_channel is None:
                locked.deletion_channel = 'app'
            # Terminal intent lives outside the application database. If the
            # DB commit is uncertain the external fence must stay in force.
            self._erase_local(locked, terminal_fence=record_tombstone)
            return self._finish(locked)
        except V2AuthorityUnavailable as exc:
            self._db.rollback()
            raise DomainHTTPException(code='auth_temporarily_unavailable', status_code=503,
                                      message='Account deletion is temporarily unavailable.',
                                      headers={'Retry-After': '1'}, retry_after_seconds=1) from exc
        except Exception:
            self._db.rollback()
            raise

    def request_deletion(
        self, user: MobileUser, *, channel: str, apple_unconfirmed: bool = False
    ) -> DeletionOutcome:
        """Erase now, or - while obligations (a valid ticket or pass, ...) are
        open - schedule the erasure so the account never blocks forever and the
        customer keeps what they paid for. Idempotent and safe to retry."""
        user = self._lock(user)
        if user.deleted_at is not None:
            return self._finish(user)
        if user.deletion_channel is None:
            user.deletion_channel = channel[:64]  # who asked, kept for audit
        reasons = self.blocking_reasons(user)
        if reasons:
            return self._schedule(user, channel, reasons, apple_unconfirmed=apple_unconfirmed)
        return self._erase_locked(user)

    def finalize_scheduled(self) -> int:
        """Erase scheduled accounts whose obligations are gone."""
        ids = self._db.scalars(
            select(MobileUser.id).where(
                MobileUser.deletion_requested_at.is_not(None), MobileUser.deleted_at.is_(None)
            )
        ).all()
        done = 0
        for uid in ids:
            user = self._lock_by_id(uid)
            if user is None or user.deleted_at is not None:
                self._db.rollback()
                continue
            if self.blocking_reasons(user):
                self._db.rollback()
                continue
            try:
                self._erase_locked(user)
                done += 1
            except Exception:
                self._db.rollback()
                logger.exception('Scheduled erasure failed for one account')
        return done

    def run_maintenance(self) -> MaintenanceReport:
        """Everything a periodic job must retry: scheduled erasures, Clerk
        identities, avatar files. Safe to run at any time, any number of times."""
        erased = self.finalize_scheduled()
        identities = 0
        avatars = 0
        apple_followup: list[str] = []
        todo = self._db.scalars(
            select(MobileUser.id).where(
                MobileUser.deleted_at.is_not(None),
                (MobileUser.clerk_user_id.is_not(None)) | (MobileUser.avatar_url.is_not(None))
                | MobileUser.id.in_(select(MobileUserIdentity.mobile_user_id)),
            )
        ).all()
        for uid in todo:
            try:
                user = self._lock_by_id(uid)
                if user is None:
                    self._db.rollback()
                    continue
                before = (user.clerk_user_id, user.avatar_url)
                outcome = self._finish(user)
                self._db.commit()  # always release the row lock
                identities += int(before[0] is not None and user.clerk_user_id is None)
                avatars += int(before[1] is not None and user.avatar_url is None)
                if outcome.apple_revocation == 'not_confirmed':
                    apple_followup.append(uid)
            except Exception:  # one bad account must not stop the run
                self._db.rollback()
                logger.exception('Account deletion maintenance failed for one account')
        cutoff = datetime.now(UTC) - timedelta(days=self._escalation_days)
        escalated = tuple(
            self._db.scalars(
                select(MobileUser.id).where(
                    MobileUser.deletion_requested_at.is_not(None),
                    MobileUser.deleted_at.is_(None),
                    MobileUser.deletion_requested_at < cutoff,
                )
            ).all()
        )
        return MaintenanceReport(erased, identities, avatars, escalated, tuple(apple_followup))

    # kept for callers of the previous name
    def finalize_pending_identities(self) -> int:
        return self.run_maintenance().identities_finalized

    # ---- locking ----------------------------------------------------------

    def _own(self, user: MobileUser) -> MobileUser:
        """The row as seen by this service's own session."""
        return self._db.get(MobileUser, user.id) or user

    def _lock_by_id(self, user_id: str) -> MobileUser | None:
        return self._db.execute(
            select(MobileUser)
            .where(MobileUser.id == user_id)
            .with_for_update()
            .execution_options(populate_existing=True)
        ).scalar_one_or_none()

    def _lock(self, user: MobileUser) -> MobileUser:
        """Take the user row lock that serialises this erasure against every
        concurrent creator (see db/account_guard.py) and a second deletion."""
        locked = self._lock_by_id(user.id)
        return locked if locked is not None else user

    # ---- states -----------------------------------------------------------

    def _schedule(
        self, user: MobileUser, channel: str, reasons: list[str], *, apple_unconfirmed: bool = False
    ) -> DeletionOutcome:
        if user.deletion_requested_at is None:
            user.deletion_requested_at = datetime.now(UTC)
            user.deletion_channel = channel[:64]
        # Data minimisation while the obligation runs its course: nothing that
        # is not needed to honour it is kept or used.
        self._db.execute(delete(MobileNotificationDevice).where(MobileNotificationDevice.mobile_user_id == user.id))
        self._delete_otp_and_throttle_traces(user)
        self._db.add(user)
        self._db.commit()
        self._remove_avatar(user)
        return DeletionOutcome(
            status='scheduled',
            identity_deletion='not_applicable',
            # H-03: a submitted Apple code that could not be revoked must be
            # reported as such, never as 'not_applicable'.
            apple_revocation=(
                'revoked'
                if user.apple_revoked_at is not None
                else 'not_confirmed' if apple_unconfirmed else 'not_applicable'
            ),
            blockers=tuple(reasons),
        )

    def _erase_locked(self, user: MobileUser) -> DeletionOutcome:
        """Erase. The caller holds the user row lock and has re-checked blockers."""
        self._erase_local(user)  # ONE transaction: all or nothing
        return self._finish(user)

    def _finish(self, user: MobileUser) -> DeletionOutcome:
        """Complete the external, retryable steps of an erased account:
        avatar file, then EVERY linked Clerk identity (with Apple revocation).

        Re-takes the user row lock (held across the external calls) so two
        concurrent deletions cannot both talk to Clerk.

        U-01: the Apple outcome aggregates all identities; one unconfirmed
        Apple grant makes the whole result 'not_confirmed'. A revocation done
        earlier with the deletion's authorization code is credited only to the
        account's single Apple identity, never to several."""
        user = self._lock(user)
        self._remove_avatar(user)
        rows = self._db.scalars(
            select(MobileUserIdentity).where(MobileUserIdentity.mobile_user_id == user.id)
        ).all()
        subjects: list[str] = []
        for subject in [user.clerk_user_id, *(r.subject for r in rows)]:
            if subject and subject not in subjects:
                subjects.append(subject)
        revoked_by_code = user.apple_revoked_at is not None
        apple_subjects = self._apple_subjects(subjects) if revoked_by_code else None
        identity = 'completed'
        results: list[str] = []
        for subject in subjects:
            if apple_subjects is not None:
                credited = apple_subjects == [subject]
            else:  # unknown: previous behaviour, primary only
                credited = revoked_by_code and subject == user.clerk_user_id
            if credited:
                result = self._clerk.delete(subject, apple_already_revoked=True)
            else:
                result = self._clerk.delete(subject)
            results.append(result.apple)
            if result.deleted:
                self._db.execute(delete(MobileUserIdentity).where(
                    MobileUserIdentity.mobile_user_id == user.id, MobileUserIdentity.subject == subject))
                if user.clerk_user_id == subject:
                    # The id stays on the (inactive) row until deleted, so
                    # sign-in with it keeps being refused and a retry finishes.
                    user.clerk_user_id = None
                    self._db.add(user)
            else:
                identity = 'pending'
        self._db.commit()
        return DeletionOutcome(status='deleted', identity_deletion=identity,
                               apple_revocation=aggregate_apple(results))

    def _apple_subjects(self, subjects: list[str]) -> list[str] | None:
        """Subjects Clerk reports as Apple identities; None when unknown."""
        is_apple = getattr(self._clerk, 'is_apple', None)
        if is_apple is None:
            return None
        found = []
        for subject in subjects:
            answer = is_apple(subject)
            if answer is None:
                return None
            if answer:
                found.append(subject)
        return found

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
            .where(
                CustomerPass.mobile_user_id == user.id,
                CustomerPass.status == 'active',
                # A lapsed pass is no longer an obligation.
                CustomerPass.expires_at > datetime.now(UTC),
            )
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

        # Paid, but the ticket/pass/bonus settlement has not completed yet: the
        # reconciliation job still has to deliver it to this very account.
        if db.scalar(
            select(func.count())
            .select_from(MobilePayment)
            .where(
                MobilePayment.mobile_user_id == user.id,
                MobilePayment.status == 'paid',
                (MobilePayment.ticket_issuance_required.is_(True))
                | (MobilePayment.pass_issuance_required.is_(True))
                | (MobilePayment.loyalty_settlement_required.is_(True)),
            )
        ):
            reasons.append('issuance_pending')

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

    def _reauthenticate(self, user: MobileUser, clerk_session_token: str) -> str:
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
                max_first_factor_age_minutes=REAUTH_MAX_FACTOR_AGE_MINUTES,
            )
        except ClerkTokenVerificationError as exc:
            raise DomainHTTPException(
                code='reauthentication_failed',
                message='Identity confirmation failed. Sign in again and retry.',
                status_code=403,
            ) from exc
        if identity.clerk_user_id != user.clerk_user_id and not self._linked(user, identity.clerk_user_id):
            raise DomainHTTPException(
                code='reauthentication_failed',
                message='Identity confirmation does not match this account.',
                status_code=403,
            )
        return identity.clerk_user_id

    def _linked(self, user: MobileUser, subject: str) -> bool:
        return self._db.scalar(
            select(func.count()).select_from(MobileUserIdentity).where(
                MobileUserIdentity.mobile_user_id == user.id,
                MobileUserIdentity.provider == 'clerk',
                MobileUserIdentity.subject == subject,
            )
        ) > 0

    # ---- erasure ----------------------------------------------------------

    def _delete_otp_and_throttle_traces(self, user: MobileUser) -> None:
        """OTP challenges (also those keyed only by phone) and failed-login
        throttle rows keyed by the account's e-mail/phone. Must run while the
        identifiers are still on the row."""
        db = self._db
        conds = [MobileOtpChallenge.mobile_user_id == user.id]
        if user.phone:
            conds.append(MobileOtpChallenge.phone == user.phone)
        db.execute(delete(MobileOtpChallenge).where(or_(*conds)))
        idents = [v for v in (user.email, user.phone) if v]
        if idents:
            tconds = [AuthThrottleState.identifier.in_(idents)]
            tconds += [AuthThrottleState.bucket_key.endswith(f'|{i}', autoescape=True) for i in idents]
            db.execute(delete(AuthThrottleState).where(or_(*tconds)))

    def _remove_avatar(self, user: MobileUser) -> None:
        if user.avatar_url:
            try:
                self._profile.delete_avatar(user)
            except Exception:
                # Storage trouble must not block erasure, but the pointer is
                # KEPT so run_maintenance() retries until the file is gone.
                logger.warning('Avatar removal failed; will be retried')

    def replay_erasure(self, user_id: str) -> str:
        """Re-erase an account the deletion journal says was erased but whose
        row came back (database restored from an older backup). No blocker
        check: the person already asked and was erased; only personal data is
        removed, financial and visit facts stay. Idempotent.
        Returns 'missing' | 'already_erased' | 'erased'."""
        user = self._lock_by_id(user_id)
        if user is None:
            self._db.rollback()
            return 'missing'
        if user.deleted_at is not None:
            # A mixed-age restore can retain V2 rows even when the account
            # snapshot already has an erasure marker. Cascade to all V2 proofs.
            self._erase_phone_v2(user.id)
            self._db.commit()
            return 'already_erased'
        user.deletion_channel = 'journal-replay'
        self._erase_local(user, journal=False)
        self._finish(user)
        return 'erased'

    def _erase_phone_v2(self, user_id: str) -> None:
        for model in (MobilePasswordReauthProof, MobileRecoveryCode, MobilePhoneCredential):
            self._db.execute(delete(model).where(model.user_id == user_id))

    def _erase_local(self, user: MobileUser, *, journal: bool = True,
                     terminal_fence: Callable[[], bool] | None = None) -> None:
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
        self._erase_phone_v2(uid)
        self._delete_otp_and_throttle_traces(user)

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
                child.gender = 'unspecified'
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
            lead.source_conversation_id = None  # WhatsApp thread id: links back to a person
            lead.source_page = None
            db.add(lead)
            self._redact_crm_copy('birthday', lead.id)
        for contact in db.scalars(
            select(ContactLead).where(ContactLead.mobile_user_id == uid)
        ).all():
            contact.customer_name = REDACTED
            contact.phone = REDACTED
            contact.email = None
            contact.message = None
            db.add(contact)
            self._redact_crm_copy('contact', contact.id)

        self._scrub_secondary_copies(uid)

        # The account row itself: kept only as an inactive, anonymous anchor
        # for payments, visits, passes and the loyalty ledger.
        user.phone = None
        user.phone_verified_at = None
        user.email = None
        user.first_name = None
        user.last_name = None
        # avatar_url is cleared only once the stored file is really deleted.
        user.child_birth_date = None
        user.password_hash = None
        user.privacy_consent_at = None
        user.privacy_consent_version = None
        user.onboarding_completed_at = None
        user.is_active = False
        user.deleted_at = now
        db.add(user)
        db.flush()  # surface constraint errors before anything is journaled
        if terminal_fence is not None and not terminal_fence():
            raise V2AuthorityUnavailable()
        if journal:
            self._journal.record(uid, user.deletion_channel)  # durable, before commit
        db.commit()

    # Copies of personal data outside the account/lead rows themselves.
    _PII_JSON_KEYS = frozenset(
        {'note', 'notes', 'customerName', 'customer_name', 'childName', 'child_name', 'phone', 'email'}
    )

    @classmethod
    def _scrub_json(cls, value):  # noqa: ANN001, ANN206
        if isinstance(value, dict):
            return {
                k: (None if k in cls._PII_JSON_KEYS and v is not None else cls._scrub_json(v))
                for k, v in value.items()
            }
        if isinstance(value, list):
            return [cls._scrub_json(v) for v in value]
        return value

    def _redact_crm_copy(self, lead_type: str, lead_id: str) -> None:
        """Cancel and scrub our queued copy, then queue the terminal CRM tombstone."""
        suppress_unsent_created(self._db, lead_type=lead_type, lead_id=lead_id)
        enqueue_redaction(self._db, lead_type=lead_type, lead_id=lead_id)

    def _scrub_secondary_copies(self, uid: str) -> None:
        db = self._db
        # FCM token copies kept per delivery (delivery status/counters stay).
        db.execute(
            update(PushCampaignDelivery)
            .where(PushCampaignDelivery.mobile_user_id == uid)
            .values(token_snapshot=REDACTED, last_error_message=None)
        )
        # Admin free text attached to this customer's birthday bookings.
        request_ids = db.scalars(select(BirthdayRequest.id).where(BirthdayRequest.mobile_user_id == uid)).all()
        if not request_ids:
            return
        db.execute(
            update(BirthdayPaymentFact).where(BirthdayPaymentFact.birthday_request_id.in_(request_ids)).values(note=None)
        )
        reservation_ids = db.scalars(
            select(BirthdaySlotReservation.id).where(BirthdaySlotReservation.birthday_request_id.in_(request_ids))
        ).all()
        db.execute(
            update(BirthdaySlotReservation)
            .where(BirthdaySlotReservation.id.in_(reservation_ids))
            .values(note=None, release_reason=None)
        ) if reservation_ids else None
        if reservation_ids:
            for command in db.scalars(
                select(BirthdayBookingCommand).where(BirthdayBookingCommand.reservation_id.in_(reservation_ids))
            ).all():
                command.response_json = self._scrub_json(command.response_json)
            for audit in db.scalars(
                select(BirthdayBookingAudit).where(BirthdayBookingAudit.reservation_id.in_(reservation_ids))
            ).all():
                audit.before_json = self._scrub_json(audit.before_json)
                audit.after_json = self._scrub_json(audit.after_json)
