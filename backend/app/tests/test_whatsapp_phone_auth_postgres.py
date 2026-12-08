"""WhatsApp OTP security regressions on real PostgreSQL (and real Redis for the
rate-limit reservation tests).

    WA_TEST_DATABASE_URL=postgresql+psycopg://user@127.0.0.1:5432/disposable_db \
    REDIS_TEST_URL=redis://127.0.0.1:6379/15 \
    python -m unittest app.tests.test_whatsapp_phone_auth_postgres

The database must be disposable and migrated to the Alembic head; test rows are deleted. Covers the
Antigravity review of 4ca1bdb: no access or refresh token is ever issued for an
unverified, inactive, erased, Google-linked or dormant owner, including the
IntegrityError race and a concurrent deactivation.
"""

from __future__ import annotations

import os
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from uuid import uuid4

from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import Session, sessionmaker

from app.core.config.settings import Settings
from app.core.exceptions.http import DomainHTTPException
from app.core.rate_limit.service import RateLimitService, reset_rate_limit_state
from app.db.models.mobile_session import MobileSession
from app.db.models.mobile_user import MobileUser
from app.db.repositories.mobile_session_repository import MobileSessionRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.auth_security.dependencies import AuthRequestContext
from app.modules.mobile_auth.service import MobileAuthService
from app.modules.mobile_phone_auth.otp_store import MemoryOtpStore
from app.modules.mobile_phone_auth.service import PhoneAuthService

PG_URL = os.getenv('WA_TEST_DATABASE_URL')
REDIS_URL = os.getenv('REDIS_TEST_URL')
KEY = 'k' * 40
CTX = AuthRequestContext(ip_address='203.0.113.77', user_agent='regression')


class CapturingSender:
    def __init__(self) -> None:
        self.sent: list[tuple[str, str]] = []

    def send_code(self, phone: str, code: str, locale: str) -> None:
        self.sent.append((phone, code))


def settings(**over) -> Settings:
    values = dict(
        app_env='test', jwt_secret_key='j' * 48, whatsapp_otp_enabled=True, whatsapp_otp_provider='console',
        whatsapp_otp_hmac_key=KEY, whatsapp_otp_registration_enabled=True,
        whatsapp_otp_resend_cooldown_seconds=1, whatsapp_otp_limit_per_phone_hour=50,
        whatsapp_otp_limit_per_ip_hour=500, whatsapp_otp_global_cap_hour=1000, whatsapp_otp_global_cap_day=1000,
    )
    values.update(over)
    return Settings(**values)


class _PgBase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if cls is _PgBase or not PG_URL:
            raise unittest.SkipTest('base class')
        # The database must already be at the Alembic head (`alembic upgrade head`),
        # i.e. the real production schema, not metadata.create_all.
        cls.engine = create_engine(PG_URL, pool_pre_ping=True)
        cls.Session = sessionmaker(bind=cls.engine, autoflush=False, expire_on_commit=False, class_=Session)

    @classmethod
    def tearDownClass(cls):
        cls.engine.dispose()



    def setUp(self):
        reset_rate_limit_state()
        self.store = MemoryOtpStore()
        self.sender = CapturingSender()
        self.s = settings()
        with self.Session() as db:
            db.query(MobileSession).delete()
            db.query(MobileUser).delete()
            db.commit()

    # -- helpers -----------------------------------------------------------
    def service(self, db: Session, s: Settings | None = None) -> PhoneAuthService:
        s = s or self.s
        auth = MobileAuthService(
            user_repository=MobileUserRepository(db), session_repository=MobileSessionRepository(db), settings=s)
        return PhoneAuthService(session=db, settings=s, store=self.store, sender=self.sender,
                                rate_limits=RateLimitService(settings=s), auth_service=auth)

    def add_user(self, **fields) -> str:
        with self.Session() as db:
            user = MobileUser(**fields)
            db.add(user)
            db.commit()
            return user.id

    def code_for(self, db: Session, phone: str) -> tuple[str, str]:
        issued = self.service(db).request_sign_in(phone, 'ru', CTX)
        return issued.verification_id, self.sender.sent[-1][1]

    def session_count(self, user_id: str | None = None) -> int:
        with self.Session() as db:
            q = select(func.count()).select_from(MobileSession)
            if user_id:
                q = q.where(MobileSession.mobile_user_id == user_id)
            return db.scalar(q)

    def assert_refused(self, fn, code: str | None = None, status: int | None = None):
        with self.assertRaises(DomainHTTPException) as ctx:
            fn()
        if code:
            self.assertEqual(ctx.exception.code, code)
        if status:
            self.assertEqual(ctx.exception.status_code, status)
        return ctx.exception

    def sign_in(self, phone: str):
        with self.Session() as db:
            vid, code = self.code_for(db, phone)
            return self.service(db).sign_in(phone, vid, code, CTX)


@unittest.skipUnless(PG_URL, 'set WA_TEST_DATABASE_URL to a disposable PostgreSQL database')
class PhoneSessionInvariantPostgresTests(_PgBase):
    # -- owners that must never get tokens -----------------------------------
    def test_unverified_owner_gets_no_tokens(self):
        uid = self.add_user(phone='+77010000001', phone_verified_at=None)
        self.assert_refused(lambda: self.sign_in('+77010000001'), 'phone_not_verified_owner', 409)
        self.assertEqual(self.session_count(uid), 0)

    def test_inactive_owner_gets_no_tokens(self):
        uid = self.add_user(phone='+77010000002', phone_verified_at=datetime.now(UTC), is_active=False)
        self.assert_refused(lambda: self.sign_in('+77010000002'), 'authentication_required', 401)
        self.assertEqual(self.session_count(uid), 0)

    def test_erased_owner_gets_no_tokens(self):
        uid = self.add_user(phone='+77010000003', phone_verified_at=datetime.now(UTC),
                            deleted_at=datetime.now(UTC))
        self.assert_refused(lambda: self.sign_in('+77010000003'), 'authentication_required', 401)
        self.assertEqual(self.session_count(uid), 0)

    def test_google_linked_owner_is_not_opened_by_phone_code(self):
        uid = self.add_user(phone='+77010000004', phone_verified_at=datetime.now(UTC),
                            clerk_user_id='user_clerk_x', email='parent@boombala.kz')
        self.assert_refused(lambda: self.sign_in('+77010000004'), 'use_linked_sign_in', 409)
        self.assertEqual(self.session_count(uid), 0)

    def test_dormant_phone_only_owner_needs_recovery_review(self):
        old = datetime.now(UTC) - timedelta(days=self.s.whatsapp_otp_dormant_days + 1)
        uid = self.add_user(phone='+77010000005', phone_verified_at=old, last_login_at=old)
        self.assert_refused(lambda: self.sign_in('+77010000005'), 'phone_recovery_review_required', 409)
        self.assertEqual(self.session_count(uid), 0)

    def test_registration_closed_creates_nothing(self):
        self.s = settings(whatsapp_otp_registration_enabled=False)
        self.assert_refused(lambda: self.sign_in('+77010000006'), 'phone_registration_closed', 403)
        with self.Session() as db:
            self.assertIsNone(db.scalar(select(MobileUser).where(MobileUser.phone == '+77010000006')))
        self.assertEqual(self.session_count(), 0)

    def test_recent_phone_only_owner_signs_in_and_refresh_works(self):
        uid = self.add_user(phone='+77010000007', phone_verified_at=datetime.now(UTC))
        auth = self.sign_in('+77010000007')
        self.assertEqual(auth.user.id, uid)
        self.assertTrue(auth.access_token and auth.refresh_token)
        self.assertEqual(self.session_count(uid), 1)
        from app.modules.mobile_auth.schemas import MobileRefreshRequest
        with self.Session() as db:
            rotated = self.service(db)._auth.refresh(MobileRefreshRequest(refresh_token=auth.refresh_token))
            self.assertNotEqual(rotated.refresh_token, auth.refresh_token)
        with self.Session() as db:  # deactivated afterwards: refresh is refused
            db.get(MobileUser, uid).is_active = False
            db.commit()
        with self.Session() as db:
            self.assert_refused(lambda: self.service(db)._auth.refresh(
                MobileRefreshRequest(refresh_token=rotated.refresh_token)), 'authentication_required')

    # -- the IntegrityError race (review finding 1) ---------------------------
    def test_integrity_error_recovery_never_issues_tokens_for_a_foreign_row(self):
        """Probe 1: _owner_of saw nothing, a concurrent insert of an unverified,
        inactive row wins the unique phone, our insert fails. The recovered row
        must be judged like any owner and refused."""
        phone = '+77010000008'
        with self.Session() as db:
            vid, code = self.code_for(db, phone)
            svc = self.service(db)
            real_owner_of = svc._owner_of
            calls = {'n': 0}

            def racing_owner_of(p):
                calls['n'] += 1
                if calls['n'] == 1:  # the first lookup races with the foreign insert
                    self.add_user(phone=p, phone_verified_at=None, is_active=False, clerk_user_id='clerk_victim')
                    return None
                return real_owner_of(p)

            svc._owner_of = racing_owner_of
            exc = self.assert_refused(lambda: svc.sign_in(phone, vid, code, CTX))
            self.assertIn(exc.code, {'phone_not_verified_owner', 'authentication_required'})
        self.assertEqual(self.session_count(), 0)

    def test_session_boundary_rejects_every_invalid_owner_directly(self):
        cases = {
            'unverified': dict(phone='+77010000011', phone_verified_at=None),
            'inactive': dict(phone='+77010000012', phone_verified_at=datetime.now(UTC), is_active=False),
            'erased': dict(phone='+77010000013', phone_verified_at=datetime.now(UTC), deleted_at=datetime.now(UTC)),
        }
        for name, fields in cases.items():
            uid = self.add_user(**fields)
            with self.Session() as db, self.subTest(name):
                auth = self.service(db)._auth
                self.assert_refused(lambda: auth.open_session_for_phone_owner(uid, fields['phone']))
        # a phone the account no longer owns
        uid = self.add_user(phone='+77010000014', phone_verified_at=datetime.now(UTC))
        with self.Session() as db:
            auth = self.service(db)._auth
            self.assert_refused(lambda: auth.open_session_for_phone_owner(uid, '+77010000099'), 'phone_not_verified_owner')
            self.assert_refused(lambda: auth.open_session_for_phone_owner(uuid4().hex, '+77010000014'))
        self.assertEqual(self.session_count(), 0)

    def test_concurrent_deactivation_wins_or_is_seen(self):
        """A deactivation holding the row lock while sign-in reaches the session
        boundary: sign-in waits for it and then refuses. No session row."""
        phone = '+77010000015'
        uid = self.add_user(phone=phone, phone_verified_at=datetime.now(UTC))
        locked = threading.Event()
        result: dict[str, object] = {}

        def deactivate():
            with self.Session() as db:
                user = db.execute(select(MobileUser).where(MobileUser.id == uid).with_for_update()).scalar_one()
                locked.set()
                time.sleep(0.8)  # sign-in arrives while we hold the lock
                user.is_active = False
                user.deleted_at = datetime.now(UTC)
                db.commit()

        def issue():
            locked.wait(5)
            with self.Session() as db:
                try:
                    result['auth'] = self.service(db)._auth.open_session_for_phone_owner(uid, phone)
                except DomainHTTPException as exc:
                    result['error'] = exc.code

        threads = [threading.Thread(target=deactivate), threading.Thread(target=issue)]
        for t in threads:
            t.start()
        for t in threads:
            t.join(15)
        self.assertNotIn('auth', result)
        self.assertEqual(result.get('error'), 'authentication_required')
        self.assertEqual(self.session_count(uid), 0)

    def test_account_guard_refuses_session_rows_for_inactive_accounts(self):
        uid = self.add_user(phone='+77010000016', phone_verified_at=datetime.now(UTC), is_active=False)
        with self.Session() as db:
            auth = self.service(db)._auth
            with self.assertRaises(DomainHTTPException):
                auth._create_session_for_user(db.get(MobileUser, uid))
            db.rollback()
        self.assertEqual(self.session_count(uid), 0)

    def test_concurrent_verifications_of_one_code_create_one_account(self):
        phone = '+77010000017'
        with self.Session() as db:
            codes = []
            for _ in range(6):
                vid, code = self.code_for(db, phone)
                codes.append((vid, code))
                time.sleep(1.05)  # resend cooldown
        # only the latest code survives a resend; sign in once and race creates with it
        vid, code = codes[-1]

        def worker(_):
            with self.Session() as db:
                try:
                    return self.service(db).sign_in(phone, vid, code, CTX).user.id
                except DomainHTTPException as exc:
                    return exc.code

        with ThreadPoolExecutor(max_workers=6) as pool:
            outcomes = list(pool.map(worker, range(6)))
        ids = {o for o in outcomes if o != 'invalid_otp'}
        self.assertEqual(len(ids), 1, outcomes)  # single-use code: exactly one winner
        with self.Session() as db:
            self.assertEqual(db.scalar(select(func.count()).select_from(MobileUser).where(MobileUser.phone == phone)), 1)


@unittest.skipUnless(PG_URL, 'set WA_TEST_DATABASE_URL to a disposable PostgreSQL database')
class PhoneAbuseLimitPostgresTests(_PgBase):
    """Enumeration and verification throttles (review findings 3 and 4)."""

    def test_link_request_is_limited_before_any_ownership_lookup_and_reveals_nothing(self):
        self.s = settings(whatsapp_otp_link_request_limit_per_user_hour=3)
        for i in range(5):
            self.add_user(phone=f'+7701888000{i}', phone_verified_at=datetime.now(UTC))
        attacker = self.add_user(clerk_user_id='clerk_attacker', email='a@x.kz')
        statuses = []
        with self.Session() as db:
            user = db.get(MobileUser, attacker)
            svc = self.service(db)
            for i in range(5):
                try:
                    svc.request_link(user, f'+7701888000{i}', 'ru', CTX)
                    statuses.append(200)
                except DomainHTTPException as exc:
                    statuses.append(exc.status_code)
                    self.assertNotEqual(exc.code, 'phone_already_in_use')
        self.assertEqual(statuses, [200, 200, 200, 429, 429])

    def test_verification_is_throttled_per_ip(self):
        self.s = settings(whatsapp_otp_verify_limit_per_ip_10min=3)
        with self.Session() as db:
            vid, code = self.code_for(db, '+77010000020')
            svc = self.service(db)
            wrong = '000000' if code != '000000' else '111111'
            outcomes = []
            for _ in range(5):
                try:
                    svc.sign_in('+77010000020', vid, wrong, CTX)
                except DomainHTTPException as exc:
                    outcomes.append(exc.status_code)
        self.assertEqual(outcomes, [401, 401, 401, 429, 429])


@unittest.skipUnless(REDIS_URL, 'set REDIS_TEST_URL to a disposable Redis database')
class AtomicReservationRedisTests(unittest.TestCase):
    """Review finding 5: rejected requests never consume the global budget."""

    def setUp(self):
        self.limits = RateLimitService(settings=Settings(app_env='test', redis_url=REDIS_URL,
                                                         redis_key_prefix=f'wa_regress_{uuid4().hex[:8]}'))

    def test_narrow_rule_refusal_consumes_nothing(self):
        ip = [('ip:a', 1, 3600)]
        glob = ('global', 10, 3600)
        self.assertTrue(self.limits.reserve_all(ip + [glob]).allowed)
        for _ in range(20):
            result = self.limits.reserve_all(ip + [glob])
            self.assertFalse(result.allowed)
            self.assertEqual(result.failed_index, 0)
        self.assertEqual(self.limits.peek('global', limit=10, window_seconds=3600).current_count, 1)

    def test_concurrent_abuse_from_one_ip_cannot_burn_global_or_victim_cooldown(self):
        rules = [('ip:attacker', 2, 3600), ('cool:victim', 1, 60), ('global', 1000, 3600)]
        with ThreadPoolExecutor(max_workers=30) as pool:
            results = list(pool.map(lambda _: self.limits.reserve_all(rules).allowed, range(30)))
        self.assertEqual(sum(results), 1)  # cooldown allows one; the rest are refused atomically
        self.assertEqual(self.limits.peek('global', limit=1000, window_seconds=3600).current_count, 1)
        self.assertEqual(self.limits.peek('ip:attacker', limit=2, window_seconds=3600).current_count, 1)

    def test_global_cap_is_exact_under_concurrency(self):
        with ThreadPoolExecutor(max_workers=40) as pool:
            results = list(pool.map(
                lambda i: self.limits.reserve_all([(f'ip:{i}', 5, 3600), ('global', 7, 3600)]).allowed, range(40)))
        self.assertEqual(sum(results), 7)


if __name__ == '__main__':
    unittest.main()
