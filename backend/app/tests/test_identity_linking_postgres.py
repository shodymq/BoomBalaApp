"""F-03 regression proof: email pre-hijacking and Clerk identity linking.

Runs on real PostgreSQL at Alembic head (``OTP_POSTGRES_URL``), because the
fix relies on row locks and unique indexes that SQLite does not model.

Threat model: an attacker controls a Boom Bala account and puts the victim's
email on it *without proving ownership* (legacy ``PATCH /me`` email edit,
legacy email/password registration, or a row created before this fix). The
victim later signs in with Google/Apple through Clerk, which proves the email.
The verified identity must never be attached to the attacker's row, and the
victim must never be locked out by the attacker's unverified claim.
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime
import os
import threading
import unittest
from uuid import uuid4

from sqlalchemy import create_engine, delete, select
from sqlalchemy.orm import Session, sessionmaker

from app.core.config.settings import Settings
from app.core.exceptions.http import DomainHTTPException
from app.db.models.mobile_session import MobileSession
from app.db.models.mobile_user import MobileUser
from app.db.repositories.auth_throttle_state_repository import AuthThrottleStateRepository
from app.db.repositories.mobile_request_history_repository import (
    MobileRequestHistoryRepository,
)
from app.db.repositories.mobile_session_repository import MobileSessionRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.auth_security.service import AuthProtectionService
from app.modules.mobile_auth.clerk_verifier import VerifiedClerkIdentity
from app.modules.mobile_auth.schemas import MobileClerkExchangeRequest
from app.modules.mobile_auth.service import MobileAuthService
from app.modules.mobile_profile.schemas import MobileProfileUpdateRequest
from app.modules.mobile_profile.service import MobileProfileService


class _FixedVerifier:
    def __init__(self, identity: VerifiedClerkIdentity, barrier: threading.Barrier | None = None):
        self._identity = identity
        self._barrier = barrier

    def verify(self, session_token: str, **_: object) -> VerifiedClerkIdentity:
        if self._barrier is not None:
            self._barrier.wait(timeout=10)
        return self._identity


def _email() -> str:
    return f'victim-{uuid4().hex[:12]}@example.com'


def _clerk_id() -> str:
    return f'user_{uuid4().hex}'


@unittest.skipUnless(os.getenv('OTP_POSTGRES_URL'), 'set OTP_POSTGRES_URL')
class IdentityLinkingPostgresTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(
            os.environ['OTP_POSTGRES_URL'],
            pool_size=8,
            max_overflow=0,
            pool_pre_ping=True,
        )
        cls.SessionLocal = sessionmaker(bind=cls.engine, class_=Session, expire_on_commit=False)
        cls.settings = Settings(app_env='test', database_url=os.environ['OTP_POSTGRES_URL'])

    @classmethod
    def tearDownClass(cls) -> None:
        cls.engine.dispose()

    def setUp(self) -> None:
        self._created_emails: list[str] = []
        self._created_clerk_ids: list[str] = []

    def tearDown(self) -> None:
        with self.SessionLocal() as db:
            ids = db.scalars(
                select(MobileUser.id).where(
                    (MobileUser.email.in_(self._created_emails))
                    | (MobileUser.clerk_user_id.in_(self._created_clerk_ids))
                    | (MobileUser.phone.in_(getattr(self, '_created_phones', [])))
                )
            ).all()
            if ids:
                db.execute(delete(MobileSession).where(MobileSession.mobile_user_id.in_(ids)))
                db.execute(delete(MobileUser).where(MobileUser.id.in_(ids)))
            db.commit()

    # -- helpers -----------------------------------------------------------

    def _auth_service(self, db: Session) -> MobileAuthService:
        return MobileAuthService(
            user_repository=MobileUserRepository(db),
            session_repository=MobileSessionRepository(db),
            auth_protection_service=AuthProtectionService(
                throttle_repository=AuthThrottleStateRepository(db),
                settings=self.settings,
            ),
            settings=self.settings,
        )

    def _identity(self, email: str, clerk_user_id: str, *, verified: bool = True):
        self._created_emails.append(email)
        self._created_clerk_ids.append(clerk_user_id)
        return VerifiedClerkIdentity(
            clerk_user_id=clerk_user_id,
            email=email,
            email_verified=verified,
            first_name='Victim',
        )

    def _exchange(self, identity: VerifiedClerkIdentity, barrier=None) -> str:
        with self.SessionLocal() as db:
            response = self._auth_service(db).exchange_clerk_session(
                MobileClerkExchangeRequest(session_token='header.payload.sig'),
                verifier=_FixedVerifier(identity, barrier),
            )
            return response.user.id

    def _insert_unverified_holder(self, email: str, *, clerk_user_id: str | None) -> str:
        """A row that claims ``email`` without proof (legacy PATCH/registration)."""
        phone = f'+7701{uuid4().int % 10**7:07d}'
        self._created_emails.append(email)
        self._created_phones = [*getattr(self, '_created_phones', []), phone]
        if clerk_user_id:
            self._created_clerk_ids.append(clerk_user_id)
        with self.SessionLocal() as db:
            user = MobileUser(phone=phone, email=email, clerk_user_id=clerk_user_id)
            db.add(user)
            db.commit()
            return user.id

    def _load(self, user_id: str) -> MobileUser:
        with self.SessionLocal() as db:
            user = db.get(MobileUser, user_id)
            assert user is not None
            return user

    # -- PATCH /me ---------------------------------------------------------

    def test_profile_update_cannot_attach_unverified_email(self) -> None:
        attacker_id = self._insert_unverified_holder(_email(), clerk_user_id=None)
        victim_email = _email()
        self._created_emails.append(victim_email)
        with self.SessionLocal() as db:
            repo = MobileUserRepository(db)
            service = MobileProfileService(
                user_repository=repo,
                request_history_repository=MobileRequestHistoryRepository(db),
                storage=None,
                settings=self.settings,
            )
            attacker = repo.get_by_id(attacker_id)
            with self.assertRaises(DomainHTTPException) as ctx:
                service.update_profile(attacker, MobileProfileUpdateRequest(email=victim_email))
            self.assertEqual(ctx.exception.status_code, 422)
            self.assertEqual(ctx.exception.code, 'email_change_not_allowed')
        self.assertNotEqual(self._load(attacker_id).email, victim_email)

    def test_profile_update_with_unchanged_email_is_accepted(self) -> None:
        email = _email()
        user_id = self._insert_unverified_holder(email, clerk_user_id=None)
        with self.SessionLocal() as db:
            repo = MobileUserRepository(db)
            service = MobileProfileService(
                user_repository=repo,
                request_history_repository=MobileRequestHistoryRepository(db),
                storage=None,
                settings=self.settings,
            )
            response = service.update_profile(
                repo.get_by_id(user_id),
                MobileProfileUpdateRequest(firstName='Same', email=email.upper()),
            )
        self.assertEqual(response.email, email)
        self.assertEqual(response.firstName, 'Same')

    # -- Clerk exchange ----------------------------------------------------

    def test_verified_identity_is_not_linked_to_unverified_unlinked_account(self) -> None:
        victim_email = _email()
        attacker_id = self._insert_unverified_holder(victim_email, clerk_user_id=None)

        user_id = self._exchange(self._identity(victim_email, _clerk_id()))

        self.assertNotEqual(user_id, attacker_id, 'verified identity was linked to attacker row')
        attacker = self._load(attacker_id)
        self.assertIsNone(attacker.clerk_user_id)
        self.assertIsNone(attacker.email, 'unverified claim must be released')
        victim = self._load(user_id)
        self.assertEqual(victim.email, victim_email)
        self.assertIsNotNone(victim.email_verified_at)

    def test_unverified_claim_on_other_clerk_account_does_not_lock_victim_out(self) -> None:
        victim_email = _email()
        attacker_id = self._insert_unverified_holder(victim_email, clerk_user_id=_clerk_id())

        user_id = self._exchange(self._identity(victim_email, _clerk_id()))

        self.assertNotEqual(user_id, attacker_id)
        self.assertIsNone(self._load(attacker_id).email)
        self.assertEqual(self._load(user_id).email, victim_email)

    def test_verified_email_owned_by_other_clerk_account_still_conflicts(self) -> None:
        email = _email()
        first_id = self._exchange(self._identity(email, _clerk_id()))
        self.assertIsNotNone(self._load(first_id).email_verified_at)

        with self.assertRaises(DomainHTTPException) as ctx:
            self._exchange(self._identity(email, _clerk_id()))
        self.assertEqual(ctx.exception.status_code, 409)
        self.assertEqual(ctx.exception.code, 'account_already_linked')
        self.assertEqual(self._load(first_id).email, email)

    def test_returning_user_with_matching_email_gets_verified_marker(self) -> None:
        email = _email()
        clerk_id = _clerk_id()
        user_id = self._insert_unverified_holder(email, clerk_user_id=clerk_id)
        self.assertIsNone(self._load(user_id).email_verified_at)

        self.assertEqual(self._exchange(self._identity(email, clerk_id)), user_id)
        self.assertIsNotNone(self._load(user_id).email_verified_at)

    def test_unverified_clerk_email_is_rejected(self) -> None:
        with self.assertRaises(DomainHTTPException) as ctx:
            self._exchange(self._identity(_email(), _clerk_id(), verified=False))
        self.assertEqual(ctx.exception.code, 'clerk_email_not_verified')

    def test_known_clerk_user_signs_in_without_email(self) -> None:
        # Apple returns name/email only on the first authorization; email is
        # never the identity, so a returning user is found by the Clerk id.
        email = _email()
        clerk_id = _clerk_id()
        user_id = self._exchange(self._identity(email, clerk_id))
        no_email = VerifiedClerkIdentity(clerk_user_id=clerk_id, email=None, email_verified=False)
        self.assertEqual(self._exchange(no_email), user_id)
        self.assertEqual(self._load(user_id).email, email)  # contact kept

    def test_known_clerk_user_with_unproven_email_is_not_verified_by_it(self) -> None:
        email = _email()
        clerk_id = _clerk_id()
        user_id = self._insert_unverified_holder(email, clerk_user_id=clerk_id)
        self.assertEqual(self._exchange(self._identity(email, clerk_id, verified=False)), user_id)
        self.assertIsNone(self._load(user_id).email_verified_at)

    def test_new_clerk_user_without_email_creates_nothing(self) -> None:
        identity = VerifiedClerkIdentity(clerk_user_id=_clerk_id(), email=None, email_verified=False)
        self._created_clerk_ids.append(identity.clerk_user_id)
        with self.assertRaises(DomainHTTPException) as ctx:
            self._exchange(identity)
        self.assertEqual(ctx.exception.code, 'clerk_email_not_verified')

    def test_attacker_sessions_are_not_attached_to_victim(self) -> None:
        victim_email = _email()
        attacker_id = self._insert_unverified_holder(victim_email, clerk_user_id=None)
        with self.SessionLocal() as db:
            db.add(
                MobileSession(
                    id=uuid4().hex,
                    mobile_user_id=attacker_id,
                    refresh_token_hash='x' * 64,
                    expires_at=datetime(2100, 1, 1, tzinfo=UTC),
                )
            )
            db.commit()

        user_id = self._exchange(self._identity(victim_email, _clerk_id()))

        with self.SessionLocal() as db:
            owners = set(
                db.scalars(
                    select(MobileSession.mobile_user_id).where(
                        MobileSession.mobile_user_id.in_([attacker_id, user_id])
                    )
                ).all()
            )
        self.assertIn(attacker_id, owners)
        self.assertNotEqual(user_id, attacker_id)

    # -- concurrency -------------------------------------------------------

    def test_concurrent_first_sign_in_creates_one_user(self) -> None:
        identity = self._identity(_email(), _clerk_id())
        barrier = threading.Barrier(2)
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(lambda _: self._exchange(identity, barrier), range(2)))
        self.assertEqual(results[0], results[1])
        with self.SessionLocal() as db:
            count = len(
                db.scalars(
                    select(MobileUser.id).where(
                        MobileUser.clerk_user_id == identity.clerk_user_id
                    )
                ).all()
            )
        self.assertEqual(count, 1)

    def test_concurrent_sign_in_against_unverified_holder(self) -> None:
        victim_email = _email()
        attacker_id = self._insert_unverified_holder(victim_email, clerk_user_id=None)
        identity = self._identity(victim_email, _clerk_id())
        barrier = threading.Barrier(2)
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(lambda _: self._exchange(identity, barrier), range(2)))
        self.assertEqual(results[0], results[1])
        self.assertNotEqual(results[0], attacker_id)
        self.assertIsNone(self._load(attacker_id).email)
        self.assertIsNone(self._load(attacker_id).clerk_user_id)


if __name__ == '__main__':
    unittest.main()
