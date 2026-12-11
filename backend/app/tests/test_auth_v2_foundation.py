"""Dormant foundation regressions; live-service cases require explicit fixture URLs."""
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from threading import Barrier, Event
from unittest import TestCase, skipUnless
from unittest.mock import Mock, patch
from uuid import uuid4

from sqlalchemy import create_engine, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config.settings import Settings
from app.core.exceptions.http import DomainHTTPException
from app.core.rate_limit.service import RateLimitService
from app.core.security.passwords import (
    PasswordPolicyError, hash_password, normalize_v2_password, validate_new_v2_password,
    verify_password,
)
from app.db.models import (
    MobilePasswordReauthProof, MobilePhoneCredential, MobileRecoveryCode, MobileSession, MobileUser,
)
from app.modules.mobile_account_deletion.journal import DeletionJournal
from app.modules.mobile_account_deletion.service import AccountDeletionService
from app.modules.mobile_auth_v2.admission import run_v2_kdf
from app.modules.mobile_auth_v2.foundation import (
    TrustedCredentialState, consume_password_proof, credential_may_authenticate, verify_restored_password,
)
from app.modules.mobile_phone_auth.schemas import PhoneAuthConfigResponse


class PasswordPolicyTests(TestCase):
    def test_boundaries_and_config(self):
        for size in (11, 129):
            with self.assertRaisesRegex(PasswordPolicyError, 'password_length'):
                validate_new_v2_password('қ' * size)
        for size in (12, 128):
            self.assertEqual(validate_new_v2_password('қ' * size), 'қ' * size)
        payload = PhoneAuthConfigResponse(enabled=False).model_dump(by_alias=True)
        self.assertEqual(payload['phoneV2']['passwordPolicy'], {
            'minLength': 12, 'maxLength': 128, 'normalization': 'NFKC', 'compositionRules': False,
        })
        self.assertEqual(payload['locales'], ['ru', 'kk'])
        for name, value in payload['phoneV2'].items():
            if name.endswith('Enabled'):
                self.assertIs(value, False)

    def test_normalization_whitespace_blocklist_and_argon2(self):
        self.assertEqual(validate_new_v2_password(' Ａнан тілімxyz '), ' Aнан тілімxyz ')
        self.assertEqual(normalize_v2_password(' short '), ' short ')
        with self.assertRaisesRegex(PasswordPolicyError, 'password_blocklisted'):
            validate_new_v2_password('PASSWORDPASSWORD')
        with self.assertRaisesRegex(PasswordPolicyError, 'invalid_unicode'):
            normalize_v2_password(chr(0xd800))
        hashed = hash_password('жақсысөзқазақ')
        self.assertIn('$m=65536,t=3,p=4$', hashed)
        self.assertTrue(verify_password('жақсысөзқазақ', hashed))


PG = os.getenv('AUTH_V2_DISPOSABLE_DATABASE_URL')
REDIS = os.getenv('AUTH_V2_DISPOSABLE_REDIS_URL')
RESTORE = os.getenv('AUTH_V2_DISPOSABLE_RESTORE_URL')
PGBIN = os.getenv('AUTH_V2_TEST_PGBIN')


@skipUnless(PG, 'auth-v2 disposable PG fixture not configured')
class PostgresTests(TestCase):
    @classmethod
    def setUpClass(cls):
        cls.engine = create_engine(PG)
        with cls.engine.connect() as connection:
            assert connection.exec_driver_sql('SELECT current_database()').scalar_one().startswith('auth_v2_ci_')
            assert connection.exec_driver_sql('SELECT version_num FROM alembic_version').scalar_one() == os.getenv('AUTH_V2_EXPECTED_REVISION', '20261211_0072')

    @classmethod
    def tearDownClass(cls):
        cls.engine.dispose()

    def _fixture(self, *, generation=1, state='verified', lookup=None, lookup_mode='timed'):
        now = datetime.now(UTC)
        with Session(self.engine) as db:
            user = MobileUser(is_active=True)
            db.add(user)
            db.flush()
            credential = MobilePhoneCredential(
                user_id=user.id, state=state, generation=generation, key_version=1, lookup_mode=lookup_mode,
                lookup_digest=lookup, handle_digest=uuid4().hex if lookup else None,
                lease_expires_at=now + timedelta(days=1) if lookup and lookup_mode == 'timed' else None,
                password_hash=hash_password('synthetic only password'),
            )
            db.add(credential)
            db.flush()
            session = MobileSession(mobile_user_id=user.id, refresh_token_hash='synthetic',
                                    expires_at=now + timedelta(minutes=20))
            db.add(session)
            db.flush()
            proof = MobilePasswordReauthProof(
                digest=uuid4().hex, user_id=user.id, session_id=session.id, purpose='account_deletion',
                generation=generation, expires_at=now + timedelta(minutes=5))
            db.add(proof)
            db.add(MobileRecoveryCode(digest=uuid4().hex, user_id=user.id, generation=generation,
                                      key_version=1, issued_at=now))
            result = (user.id, session.id, proof.digest)
            db.commit()
            return result

    def test_profile_a_stays_usable_and_transition_only_detaches_lookup(self):
        from app.modules.mobile_auth_v2.profile_a_lease import (
            LookupEligibility, VerifiedCohortTransition, detach_expired_lookup, unverified_lookup_eligibility,
        )
        lookup = uuid4().hex
        uid, sid, _ = self._fixture(state='unverified', lookup=lookup, lookup_mode='no_otp_launch')
        with self.assertRaises(IntegrityError):
            self._fixture(state='unverified', lookup=lookup, lookup_mode='no_otp_launch')
        later = datetime.now(UTC) + timedelta(days=90)
        transition = VerifiedCohortTransition(later)
        with Session(self.engine) as db:
            cred = db.get(MobilePhoneCredential, uid)
            password_hash, handle_digest = cred.password_hash, cred.handle_digest
            self.assertIsNone(db.get(MobileUser, uid).phone)
            self.assertIsNone(db.get(MobileUser, uid).phone_verified_at)
            self.assertIs(
                unverified_lookup_eligibility(cred, now=later, transition=VerifiedCohortTransition(None)),
                LookupEligibility.ELIGIBLE,
            )
            self.assertIs(unverified_lookup_eligibility(cred, now=later, transition=None),
                          LookupEligibility.AUTHORITY_REQUIRED)
            self.assertFalse(detach_expired_lookup(db, account_id=uid, now=later + timedelta(days=90),
                                                   transition=None))
            self.assertFalse(detach_expired_lookup(db, account_id=uid, now=later + timedelta(days=29),
                                                   transition=transition))
            self.assertTrue(detach_expired_lookup(db, account_id=uid, now=later + timedelta(days=30),
                                                  transition=transition))
            db.commit()
        with Session(self.engine) as db:
            cred = db.get(MobilePhoneCredential, uid)
            self.assertEqual(cred.state, 'detached')
            self.assertIsNone(cred.lookup_digest)
            self.assertEqual((cred.password_hash, cred.handle_digest), (password_hash, handle_digest))
            self.assertIsNone(db.get(MobileSession, sid).revoked_at)
            self.assertFalse(detach_expired_lookup(db, account_id=uid, now=later + timedelta(days=30),
                                                   transition=transition))

    def test_birthday_guard_applies_to_self_identified_limited_v2_not_legacy(self):
        from types import SimpleNamespace
        from app.db.repositories.lead_repository import LeadRepository
        from app.modules.leads.service import LeadService
        limited, _, _ = self._fixture(state='unverified', lookup=uuid4().hex, lookup_mode='no_otp_launch')
        with Session(self.engine) as db:
            legacy = MobileUser(is_active=True)
            db.add(legacy)
            db.commit()
            service = LeadService(repository=LeadRepository(db))
            # The legacy request reaches the existing website validation path
            # rather than hitting the reserved V2 capability guard.
            payload = SimpleNamespace(source='website', consent=False)
            with self.assertRaises(DomainHTTPException) as a:
                service.create_birthday_lead(payload, mobile_user_id=limited)
            with self.assertRaises(DomainHTTPException) as b:
                service.create_birthday_lead(payload, mobile_user_id=legacy.id)
            self.assertEqual((a.exception.code, b.exception.code),
                             ('capability_unavailable', 'website_consent_required'))

    def test_timed_profile_never_inherits_profile_a_exemption(self):
        from app.modules.mobile_auth_v2.profile_a_lease import (
            LookupEligibility, VerifiedCohortTransition, unverified_lookup_eligibility,
        )
        uid, _, _ = self._fixture(state='unverified', lookup=uuid4().hex)
        with Session(self.engine) as db:
            cred = db.get(MobilePhoneCredential, uid)
            self.assertIs(unverified_lookup_eligibility(cred, now=cred.lease_expires_at,
                                                       transition=VerifiedCohortTransition(None)),
                          LookupEligibility.EXPIRED)

    def test_active_lookup_unique_and_legacy_phone_not_written(self):
        lookup = uuid4().hex
        user, _, _ = self._fixture(state='unverified', lookup=lookup)
        with self.assertRaises(IntegrityError):
            self._fixture(state='unverified', lookup=lookup)
        with Session(self.engine) as db:
            self.assertIsNone(db.get(MobileUser, user).phone)

    def test_reauth_read_scope_rollback_and_one_concurrent_winner(self):
        user, session, digest = self._fixture()
        args = dict(digest=digest, account_id=user, session_id=session, purpose='account_deletion')
        with Session(self.engine) as db:
            self.assertFalse(consume_password_proof(db, **{**args, 'purpose': 'phone_change'}))
            self.assertTrue(consume_password_proof(db, **args))
            db.rollback()
        start = Barrier(2)
        def attempt():
            with Session(self.engine) as db:
                start.wait(timeout=5)
                result = consume_password_proof(db, **args)
                db.commit()
                return result
        with ThreadPoolExecutor(max_workers=2) as pool:
            result = list(pool.map(lambda _: attempt(), range(2)))
        self.assertEqual(sorted(result), [False, True])

    def test_real_replay_wipes_v2_and_preserves_unrelated_account(self):
        user, session, proof = self._fixture()
        control, _, _ = self._fixture()
        with Session(self.engine) as db:
            service = AccountDeletionService(session=db, profile_service=Mock(), verifier=Mock(),
                                             clerk_deleter=Mock())
            self.assertEqual(service.replay_erasure(user), 'erased')
            self.assertEqual(service.replay_erasure(user), 'already_erased')
            self.assertIsNone(db.get(MobilePhoneCredential, user))
            self.assertIsNone(db.get(MobilePasswordReauthProof, proof))
            self.assertIsNone(db.scalar(select(MobileRecoveryCode).where(MobileRecoveryCode.user_id == user)))
            self.assertIsNotNone(db.get(MobileSession, session).revoked_at)
            self.assertIsNotNone(db.get(MobilePhoneCredential, control))

    def test_restore_gate_denies_valid_old_hash_without_matching_authority(self):
        user, _, _ = self._fixture()
        with Session(self.engine) as db:
            credential = db.get(MobilePhoneCredential, user)
            self.assertTrue(verify_password('synthetic only password', credential.password_hash))
            self.assertFalse(verify_restored_password(credential, 'synthetic only password'))
            self.assertFalse(credential_may_authenticate(credential, lambda _: TrustedCredentialState(2, True)))
            self.assertFalse(credential_may_authenticate(credential, lambda _: TrustedCredentialState(1, False)))
            self.assertTrue(credential_may_authenticate(credential, lambda _: TrustedCredentialState(1, True)))

    @skipUnless(RESTORE and PGBIN, 'disposable backup/restore fixture not configured')
    def test_dump_restore_rejects_stale_hash_and_replays_erased_credentials(self):
        source = self.engine.url
        restore = create_engine(RESTORE)
        self.addCleanup(restore.dispose)
        target = restore.url
        # Only isolated Unix-socket databases in the same newly created cluster.
        self.assertEqual(source.query.get('host'), target.query.get('host'))
        self.assertTrue(Path(source.query['host']).name.startswith('auth-v2-pr1.'))
        self.assertEqual(source.query.get('port'), target.query.get('port'))
        self.assertNotEqual(source.database, target.database)
        self.assertTrue(target.database.startswith('auth_v2_ci_restore_'))
        with restore.connect() as conn:
            self.assertIsNone(conn.exec_driver_sql("SELECT to_regclass('public.mobile_users')").scalar_one())
        uid, session, proof = self._fixture()
        stale, _, _ = self._fixture(generation=1)
        control, _, _ = self._fixture()
        # Make the old snapshot before either the erasure or a password change.
        with TemporaryDirectory(prefix='auth-v2-dump-') as tmp:
            dump = Path(tmp) / 'snapshot.dump'
            cmd = ['-h', source.query['host'], '-p', source.query['port']]
            subprocess.run([f'{PGBIN}/pg_dump', *cmd, '-Fc', '--no-owner', '--no-acl',
                            '-f', str(dump), source.database], check=True, capture_output=True)
            external = DeletionJournal(str(Path(tmp) / 'deletion.ndjson'), required=True)
            with Session(self.engine) as db:
                db.get(MobilePhoneCredential, stale).generation = 2
                db.get(MobilePhoneCredential, stale).password_hash = hash_password('synthetic-new-credential')
                db.commit()
                service = AccountDeletionService(session=db, profile_service=Mock(), verifier=Mock(),
                                                 clerk_deleter=Mock(), journal=external)
                self.assertEqual(service.request_deletion(db.get(MobileUser, uid), channel='fixture').status,
                                 'deleted')
            self.assertEqual(external.read_user_ids(), [uid])
            subprocess.run([f'{PGBIN}/pg_restore', *cmd, '--exit-on-error', '--no-owner', '--no-acl',
                            '-d', target.database, str(dump)], check=True, capture_output=True)
            with Session(restore) as db:
                old = db.get(MobilePhoneCredential, stale)
                self.assertTrue(verify_password('synthetic only password', old.password_hash))
                # Fixture authority from outside the restored DB. No production
                # signer, freshness proof, or secret is simulated as accepted.
                floor = {stale: TrustedCredentialState(2, True), control: TrustedCredentialState(1, True),
                         uid: TrustedCredentialState(2, False)}
                self.assertFalse(verify_restored_password(old, 'synthetic only password'))
                self.assertFalse(verify_restored_password(old, 'synthetic only password', trusted_lookup=floor.get))
                self.assertTrue(verify_restored_password(db.get(MobilePhoneCredential, control),
                                                         'synthetic only password', trusted_lookup=floor.get))
                service = AccountDeletionService(session=db, profile_service=Mock(), verifier=Mock(),
                                                 clerk_deleter=Mock())
                self.assertEqual([service.replay_erasure(user) for user in external.read_user_ids()], ['erased'])
                self.assertIsNone(db.get(MobilePhoneCredential, uid))
                self.assertIsNone(db.get(MobilePasswordReauthProof, proof))
                self.assertIsNone(db.scalar(select(MobileRecoveryCode).where(MobileRecoveryCode.user_id == uid)))
                self.assertIsNotNone(db.get(MobileSession, session).revoked_at)
                self.assertIsNotNone(db.get(MobilePhoneCredential, control))

    @skipUnless(REDIS, 'auth-v2 disposable Redis fixture not configured')
    def test_profile_a_password_path_uses_own_account_and_requires_authority(self):
        from app.modules.mobile_auth_v2.profile_a_credentials import ProfileACredentials
        from app.modules.mobile_auth_v2.profile_a_lease import VerifiedCohortTransition
        limiter = RateLimitService(settings=Settings(app_env='staging', redis_url=REDIS,
                                                     redis_key_prefix=f'auth-v2-reg:{uuid4().hex}'))
        service = ProfileACredentials(engine=self.engine, limiter=limiter, lookup_key=b'x'*32,
                                      key_version=1, consent_versions={'fixture-consent'})
        # Synthetic-only fixture; no OTP provider exists in this test.
        suffix = int(uuid4().hex[:8], 16) % 10**7
        number = f'+7700{suffix:07}'
        client = uuid4().hex * 2
        args = dict(number=number, password='жақсысөзқазақ', client_fingerprint=client,
                    transition=VerifiedCohortTransition(None))
        with Session(self.engine) as db:
            registration = service.register(db, **args, consent_version='fixture-consent')
            db.commit()
            self.assertNotIn(registration.account_key, repr(registration))
            self.assertEqual(len(registration.account_key.replace('-', '')), 27)
        with Session(self.engine) as db:
            with self.assertRaises(DomainHTTPException) as duplicate:
                service.register(db, **args, consent_version='fixture-consent')
            self.assertEqual(duplicate.exception.code, 'credential_unavailable')
            self.assertEqual(db.scalar(select(MobileUser).where(MobileUser.id == registration.user_id))
                             .privacy_consent_version, 'fixture-consent')
        with Session(self.engine) as db:
            with self.assertRaises(DomainHTTPException) as absent:
                service.authenticate_lookup(db, **args, trusted_lookup=None)
            self.assertEqual(absent.exception.code, 'invalid_credentials')
        with Session(self.engine) as db:
            with self.assertRaises(DomainHTTPException):
                service.authenticate_lookup(db, **{**args, 'password': 'different passphrase'},
                                            trusted_lookup=lambda _: TrustedCredentialState(1, True))
        with Session(self.engine) as db:
            user = service.authenticate_lookup(db, **args, trusted_lookup=lambda uid:
                                               TrustedCredentialState(1, True) if uid == registration.user_id else None)
            self.assertEqual(user.id, registration.user_id)
            self.assertIsNone(user.phone)
            self.assertIsNone(user.phone_verified_at)
            self.assertIsNone(db.scalar(select(MobileSession).where(MobileSession.mobile_user_id == user.id)))
            self.assertNotIn(number, db.get(MobilePhoneCredential, user.id).lookup_digest)

    @skipUnless(REDIS, 'auth-v2 disposable Redis fixture not configured')
    def test_profile_a_resume_and_dummy_for_inactive_expired_and_untrusted(self):
        from app.modules.mobile_auth_v2.profile_a_credentials import ProfileACredentials
        from app.modules.mobile_auth_v2.profile_a_lease import VerifiedCohortTransition
        module = 'app.modules.mobile_auth_v2.profile_a_credentials'
        prefix = f'auth-v2-resume:{uuid4().hex}'
        limiter = RateLimitService(settings=Settings(app_env='staging', redis_url=REDIS, redis_key_prefix=prefix))
        service = ProfileACredentials(engine=self.engine, limiter=limiter, lookup_key=b'y'*32,
                                      key_version=1, consent_versions={'fixture'})
        number = f'+7701{int(uuid4().hex[:8], 16) % 10**7:07}'
        password = 'жақсысөзқазақ'
        setup = dict(number=number, password=password, client_fingerprint=uuid4().hex*2,
                     transition=VerifiedCohortTransition(None))
        with Session(self.engine) as db:
            registration = service.register(db, **setup, consent_version='fixture')
            db.commit()
        uid = registration.user_id
        def authority(user_id):
            return TrustedCredentialState(1, True) if user_id == uid else None

        def denied(transition, provider):
            with Session(self.engine) as db, patch(module + '.run_dummy_password_verification') as dummy, \
                    patch(module + '.verify_password') as real:
                arg = {**setup, 'transition': transition, 'client_fingerprint': uuid4().hex*2}
                with self.assertRaises(DomainHTTPException) as err:
                    service.authenticate_lookup(db, **arg, trusted_lookup=provider)
                self.assertEqual(err.exception.code, 'invalid_credentials')
                dummy.assert_called_once()
                real.assert_not_called()

        expired_transition = VerifiedCohortTransition(datetime.now(UTC) - timedelta(days=31))
        denied(expired_transition, authority)
        denied(None, authority)
        denied(VerifiedCohortTransition(None), None)
        with Session(self.engine) as db:
            user = service.resume(db, account_key=registration.account_key.lower(), password=password,
                                  client_fingerprint=uuid4().hex*2, trusted_lookup=authority)
            self.assertEqual(user.id, uid)
            self.assertIsNone(user.phone)
            db.rollback()
        with Session(self.engine) as db:
            user = db.get(MobileUser, uid)
            user.is_active = False
            db.commit()
        denied(VerifiedCohortTransition(None), authority)
        with Session(self.engine) as db, patch(module + '.run_dummy_password_verification') as dummy, \
                patch(module + '.verify_password') as real:
            with self.assertRaises(DomainHTTPException):
                service.resume(db, account_key=registration.account_key, password=password,
                               client_fingerprint=uuid4().hex*2, trusted_lookup=authority)
            dummy.assert_called_once()
            real.assert_not_called()

    @skipUnless(REDIS, 'auth-v2 disposable Redis fixture not configured')
    def test_profile_a_uses_shared_session_issuer_and_denies_missing_or_revoked_authority(self):
        from app.db.repositories.mobile_session_repository import MobileSessionRepository
        from app.db.repositories.mobile_user_repository import MobileUserRepository
        from app.modules.mobile_auth.schemas import MobileRefreshRequest
        from app.modules.mobile_auth.service import MobileAuthService
        from app.modules.mobile_auth_v2.profile_a_credentials import ProfileACredentials
        from app.modules.mobile_auth_v2.profile_a_lease import VerifiedCohortTransition

        class SyntheticAuthority:
            def __init__(self):
                self.active = set()

            def authorize_new(self, uid, sid, generation):
                self.active.add((uid, sid, generation))
                return True

            def is_current(self, uid, sid, generation):
                return (uid, sid, generation) in self.active

            def revoke(self, uid, sid, generation):
                self.active.discard((uid, sid, generation))
                return True

        authority = SyntheticAuthority()
        settings = Settings(app_env='test', jwt_secret_key='fixture-only-not-a-deployment-key-123')
        limiter = RateLimitService(settings=Settings(app_env='staging', redis_url=REDIS,
                                                     redis_key_prefix=f'v2-session:{uuid4().hex}'))
        profile_a = ProfileACredentials(engine=self.engine, limiter=limiter, lookup_key=b'z'*32,
                                         key_version=1, consent_versions={'fixture'})
        synthetic_number = f'+7702{int(uuid4().hex[:8], 16) % 10**7:07}'
        values = dict(number=synthetic_number, password='жақсысөзқазақ',
                      client_fingerprint=uuid4().hex*2, transition=VerifiedCohortTransition(None))
        with Session(self.engine) as db:
            enrolled = profile_a.register(db, **values, consent_version='fixture')
            db.commit()
        def auth(db, injected=None):
            return MobileAuthService(user_repository=MobileUserRepository(db),
                                     session_repository=MobileSessionRepository(db),
                                     settings=settings, v2_session_authority=injected)
        with Session(self.engine) as db:
            flow = auth(db, authority)
            pair = flow.open_isolated_profile_a_session(
                lambda session: profile_a.authenticate_lookup(
                    session, **values, trusted_lookup=lambda uid:
                    TrustedCredentialState(1, True) if uid == enrolled.user_id else None))
            self.assertEqual(pair.user.id, enrolled.user_id)
            self.assertIsNone(pair.user.phone)
            self.assertIsNone(pair.user.email)
            self.assertEqual(flow.get_current_user(pair.access_token).id, enrolled.user_id)
            rotated = flow.refresh(MobileRefreshRequest(refresh_token=pair.refresh_token))
            with self.assertRaises(DomainHTTPException) as stale:
                flow.refresh(MobileRefreshRequest(refresh_token=pair.refresh_token))
            self.assertEqual(stale.exception.status_code, 401)
        with Session(self.engine) as db:
            no_authority = auth(db)
            with self.assertRaises(DomainHTTPException):
                no_authority.get_current_user(rotated.access_token)
            with self.assertRaises(DomainHTTPException):
                no_authority.refresh(MobileRefreshRequest(refresh_token=rotated.refresh_token))
        with Session(self.engine) as db:
            flow = auth(db, authority)
            flow.logout(rotated.access_token)
            # Simulate the old snapshot resurrecting the locally revoked row.
            session = db.scalar(select(MobileSession).where(MobileSession.mobile_user_id == enrolled.user_id))
            self.assertEqual(session.v2_credential_generation, 1)
            session.revoked_at = None
            db.commit()
            self.assertEqual(authority.active, set())
            with self.assertRaises(DomainHTTPException):
                flow.get_current_user(rotated.access_token)
            with self.assertRaises(DomainHTTPException):
                flow.refresh(MobileRefreshRequest(refresh_token=rotated.refresh_token))

    @skipUnless(REDIS, 'auth-v2 disposable Redis fixture not configured')
    def test_profile_a_http_register_login_resume_refresh_and_logout_in_isolation(self):
        from fastapi.testclient import TestClient
        from app.db.repositories.mobile_session_repository import MobileSessionRepository
        from app.db.repositories.mobile_user_repository import MobileUserRepository
        from app.main import app
        from app.modules.mobile_auth.dependencies import get_mobile_auth_service
        from app.modules.mobile_auth.service import MobileAuthService
        from app.modules.mobile_auth_v2.profile_a_credentials import ProfileACredentials
        from app.modules.mobile_auth_v2.profile_a_lease import VerifiedCohortTransition
        from app.modules.mobile_auth_v2.profile_a_router import ProfileARuntime, get_profile_a_runtime

        class FixtureCheckpoint:
            def __init__(self):
                self.accounts, self.sessions = {}, set()
                self.activated_at = None

            def cohort(self):
                return VerifiedCohortTransition(self.activated_at)

            def enroll(self, uid, generation):
                self.accounts[uid] = TrustedCredentialState(generation, True)
                return True

            def lookup(self, uid):
                return self.accounts.get(uid)

            def authorize_new(self, uid, sid, generation):
                if self.lookup(uid) != TrustedCredentialState(generation, True):
                    return False
                self.sessions.add((uid, sid, generation))
                return True

            def is_current(self, uid, sid, generation):
                return (uid, sid, generation) in self.sessions

            def revoke(self, uid, sid, generation):
                self.sessions.discard((uid, sid, generation))
                return True

        checkpoint = FixtureCheckpoint()
        limiter = RateLimitService(settings=Settings(app_env='staging', redis_url=REDIS,
                                                     redis_key_prefix=f'v2-http:{uuid4().hex}'))
        runtime = ProfileARuntime(ProfileACredentials(engine=self.engine, limiter=limiter, lookup_key=b'q'*32,
                                                      key_version=1, consent_versions={'fixture'}), checkpoint)
        settings = Settings(app_env='test', jwt_secret_key='only-isolated-fixtures-not-a-deployment-key')

        def make_service():
            with Session(self.engine) as db:
                yield MobileAuthService(user_repository=MobileUserRepository(db),
                                        session_repository=MobileSessionRepository(db), settings=settings,
                                        v2_session_authority=checkpoint, v2_cohort_reader=checkpoint.cohort)

        base = '/api/v1/mobile/auth'
        secrets = {'phone': f'+7705{int(uuid4().hex[:8], 16) % 10**7:07}',
                   'password': 'жақсысөзқазақ'}
        previous = app.dependency_overrides.copy()

        def restore_overrides():
            app.dependency_overrides.clear()
            app.dependency_overrides.update(previous)

        self.addCleanup(restore_overrides)
        app.dependency_overrides[get_mobile_auth_service] = make_service
        with TestClient(app) as client:
            denied = client.post(base + '/phone/password/register', json={**secrets, 'consentVersion': 'fixture'})
            self.assertEqual(denied.status_code, 404)
            self.assertEqual(checkpoint.accounts, {})
            app.dependency_overrides[get_profile_a_runtime] = lambda: runtime
            with patch.object(ProfileACredentials, '_hash', wraps=runtime.credentials._hash) as kdf:
                for unsupported in ('+79991234567', '+77272000000'):
                    attempt = {**secrets, 'phone': unsupported}
                    for path, body in (
                        ('/register', {**attempt, 'consentVersion': 'fixture'}),
                        ('/login', attempt),
                    ):
                        denied = client.post(base + '/phone/password' + path, json=body)
                        self.assertEqual(denied.status_code, 422)
                        self.assertEqual(denied.json()['error']['code'], 'validation_error')
                kdf.assert_not_called()
            registered = client.post(base + '/phone/password/register', json={**secrets, 'consentVersion': 'fixture'})
            self.assertEqual(registered.status_code, 201)
            self.assertEqual(registered.headers['cache-control'], 'no-store')
            initial = registered.json()
            uid = initial['user']['id']
            self.assertEqual(initial['authState']['phoneStatus'], 'unverified')
            self.assertIsNone(initial['user']['phone'])
            self.assertFalse(initial['authState']['capabilities']['submitBirthdayLead'])
            self.assertTrue(initial['recoveryHandle'])
            self.assertIsNone(initial['authState'].get('phoneVerificationDeadlineAt'))
            checkpoint.activated_at = datetime.now(UTC).replace(microsecond=0) - timedelta(days=1)
            expected = checkpoint.activated_at + timedelta(days=30)

            def assert_deadline(payload):
                raw = payload['authState']['phoneVerificationDeadlineAt']
                received = datetime.fromisoformat(raw.replace('Z', '+00:00'))
                self.assertEqual(received.utcoffset(), timedelta(0))
                self.assertEqual(received, expected)

            login = client.post(base + '/phone/password/login', json=secrets)
            self.assertEqual(login.status_code, 200)
            self.assertEqual(login.json()['user']['id'], uid)
            assert_deadline(login.json())
            resume = client.post(base + '/phone/password/resume', json={
                'recoveryHandle': initial['recoveryHandle'], 'password': secrets['password'],
            })
            self.assertEqual(resume.status_code, 200)
            self.assertEqual(resume.json()['user']['id'], uid)
            assert_deadline(resume.json())
            rotated = client.post(base + '/refresh', json={'refresh_token': resume.json()['refresh_token']})
            self.assertEqual(rotated.status_code, 200)
            assert_deadline(rotated.json())
            bearer = {'Authorization': 'Bearer ' + rotated.json()['access_token']}
            current = client.get(base + '/me', headers=bearer).json()
            self.assertEqual(current['id'], uid)
            assert_deadline(current)
            mobile = '/api/v1/mobile'
            # Seed opaque synthetic control rows, not a provider or live account.
            other_uid, other_sid, _ = self._fixture()
            with Session(self.engine) as db:
                issued = datetime.now(UTC)
                db.add(MobileRecoveryCode(digest=uuid4().hex, user_id=uid, generation=1,
                                          key_version=1, issued_at=issued))
                db.add(MobileRecoveryCode(digest=uuid4().hex, user_id=uid, generation=1,
                                          key_version=1, issued_at=issued, consumed_at=issued))
                db.commit()
            security = client.get(mobile + '/me/security', headers=bearer)
            self.assertEqual(security.status_code, 200)
            self.assertEqual(security.headers['cache-control'], 'no-store')
            self.assertTrue(security.json()['hasPassword'])
            self.assertEqual(security.json()['recoveryCodes']['remainingCount'], 1)
            self.assertEqual(set(security.json()['recoveryCodes']), {'issuedAt', 'remainingCount'})
            listed = client.get(mobile + '/me/sessions', headers=bearer)
            self.assertEqual(listed.status_code, 200)
            sessions = listed.json()['items']
            self.assertTrue(sessions)
            self.assertEqual(sum(item['current'] for item in sessions), 1)
            self.assertNotIn(other_sid, [item['sessionId'] for item in sessions])
            self.assertNotIn(other_uid, listed.text)
            self.assertTrue(all(set(item) == {'sessionId', 'current', 'createdAt', 'lastUsedAt', 'expiresAt'}
                                for item in sessions))
            self.assertEqual(client.delete(mobile + '/me/sessions/' + other_sid, headers=bearer).status_code, 404)
            self.assertEqual(client.delete(mobile + '/me/sessions/' + uuid4().hex, headers=bearer).status_code, 404)
            to_revoke = next(item['sessionId'] for item in sessions if not item['current'])
            with patch.object(checkpoint, 'revoke', return_value=False):
                self.assertEqual(client.delete(mobile + '/me/sessions/' + to_revoke,
                                               headers=bearer).status_code, 503)
            self.assertEqual(client.delete(mobile + '/me/sessions/' + to_revoke, headers=bearer).status_code, 204)
            self.assertEqual(client.delete(mobile + '/me/sessions/' + to_revoke, headers=bearer).status_code, 204)
            self.assertNotIn(to_revoke, [item['sessionId'] for item in
                                        client.get(mobile + '/me/sessions', headers=bearer).json()['items']])


            missing = client.post(base + '/reauth/password', json={
                'purpose': 'password_change', 'password': secrets['password'],
            })
            self.assertEqual(missing.status_code, 401)
            wrong = client.post(base + '/reauth/password', headers=bearer, json={
                'purpose': 'password_change', 'password': 'future fixture passphrase',
            })
            self.assertEqual(wrong.status_code, 401)
            fresh = client.post(base + '/reauth/password', headers=bearer, json={
                'purpose': 'password_change', 'password': secrets['password'],
            })
            self.assertEqual(fresh.status_code, 200)
            self.assertEqual(fresh.headers['cache-control'], 'no-store')
            self.assertEqual(fresh.json()['expiresInSeconds'], 300)
            proof = fresh.json()['reauthProof']
            digest = runtime.credentials.proof_digest(proof)
            with Session(self.engine) as db:
                stored = db.get(MobilePasswordReauthProof, digest)
                self.assertIsNotNone(stored)
                self.assertNotEqual(stored.digest, proof)
                other = db.scalar(select(MobileSession).where(
                    MobileSession.mobile_user_id == uid, MobileSession.id != stored.session_id).limit(1))
                # Scope differs for both a valid same-account session and purpose.
                self.assertFalse(consume_password_proof(
                    db, digest=digest, account_id=uid, session_id=other.id, purpose='password_change'))
                self.assertFalse(consume_password_proof(
                    db, digest=digest, account_id=uid, session_id=stored.session_id, purpose='account_deletion'))
                self.assertTrue(consume_password_proof(
                    db, digest=digest, account_id=uid, session_id=stored.session_id, purpose='password_change'))
                db.commit()
            with Session(self.engine) as db:
                stored = db.get(MobilePasswordReauthProof, digest)
                self.assertIsNotNone(stored.consumed_at)
                self.assertFalse(consume_password_proof(
                    db, digest=digest, account_id=uid, session_id=stored.session_id, purpose='password_change'))

            checkpoint.activated_at -= timedelta(days=31)
            current = client.get(base + '/me', headers=bearer).json()
            self.assertNotIn('phoneVerificationDeadlineAt', current['authState'])
            self.assertEqual(client.post(base + '/phone/password/login', json=secrets).status_code, 401)
            self.assertEqual(client.post(base + '/phone/password/resume', json={
                'recoveryHandle': initial['recoveryHandle'], 'password': secrets['password'],
            }).status_code, 200)
            with patch.object(checkpoint, 'revoke', return_value=False):
                unavailable = client.post(base + '/logout', headers=bearer)
            self.assertEqual(unavailable.status_code, 503)
            self.assertEqual(unavailable.json()['error']['code'], 'auth_temporarily_unavailable')
            self.assertEqual(client.get(base + '/me', headers=bearer).status_code, 200)
            self.assertEqual(unavailable.json()['error']['retryAfterSeconds'], int(unavailable.headers['retry-after']))
            for _ in range(7):
                limited = client.post(base + '/phone/password/login', json=secrets)
                if limited.status_code == 429:
                    break
            self.assertEqual(limited.status_code, 429)
            self.assertEqual(limited.json()['error']['retryAfterSeconds'], int(limited.headers['retry-after']))

            self.assertIn(client.post(base + '/logout', headers=bearer).status_code, (200, 204))
            self.assertEqual(client.get(base + '/me', headers=bearer).status_code, 401)


    @skipUnless(REDIS, 'auth-v2 disposable Redis fixture not configured')
    def test_password_change_replaces_generation_and_preserves_limited_account_resume(self):
        from fastapi.testclient import TestClient
        from app.db.repositories.mobile_session_repository import MobileSessionRepository
        from app.db.repositories.mobile_user_repository import MobileUserRepository
        from app.main import app
        from app.modules.mobile_auth.dependencies import get_mobile_auth_service
        from app.modules.mobile_auth.service import MobileAuthService
        from app.modules.mobile_auth_v2.profile_a_credentials import ProfileACredentials
        from app.modules.mobile_auth_v2.profile_a_lease import VerifiedCohortTransition
        from app.modules.mobile_auth_v2.profile_a_router import (
            ProfileARuntime, get_password_change_checkpoint, get_profile_a_runtime,
        )

        class Checkpoint:
            def __init__(self):
                self.accounts, self.sessions, self.pending = {}, set(), {}
                self.allow_begin = self.allow_finish = True

            def cohort(self):
                return VerifiedCohortTransition(datetime.now(UTC) - timedelta(days=31)) if self.expired else VerifiedCohortTransition(None)

            def enroll(self, uid, generation):
                self.accounts[uid] = TrustedCredentialState(generation, True)
                return True

            def lookup(self, uid):
                return self.accounts.get(uid)

            def authorize_new(self, uid, sid, generation):
                if self.lookup(uid) != TrustedCredentialState(generation, True):
                    return False
                self.sessions.add((uid, sid, generation))
                return True

            def is_current(self, uid, sid, generation):
                return (self.lookup(uid) == TrustedCredentialState(generation, True)
                        and (uid, sid, generation) in self.sessions)

            def begin_password_change(self, uid, sid, generation, operation):
                if not self.allow_begin or not self.is_current(uid, sid, generation):
                    return False
                self.pending[uid] = (generation, operation)
                self.accounts[uid] = TrustedCredentialState(generation, False)
                return True

            def finish_password_change(self, uid, generation, operation, replacement_id):
                if not self.allow_finish or self.pending.get(uid) != (generation, operation):
                    return False
                self.accounts[uid] = TrustedCredentialState(generation + 1, True)
                self.sessions.add((uid, replacement_id, generation + 1))
                del self.pending[uid]
                return True

        base = '/api/v1/mobile/auth'
        for accepted in (True, False):
            with self.subTest(finish_accepted=accepted):
                checkpoint = Checkpoint()
                checkpoint.expired = False
                checkpoint.allow_finish = accepted
                settings = Settings(app_env='test', jwt_secret_key='fixture-only-not-a-deployment-key-123')
                limiter = RateLimitService(settings=Settings(app_env='staging', redis_url=REDIS,
                                                             redis_key_prefix=f'v2-change:{uuid4().hex}'))
                credentials = ProfileACredentials(engine=self.engine, limiter=limiter, lookup_key=b's'*32,
                                                  key_version=1, consent_versions={'fixture'})

                def make_service():
                    with Session(self.engine) as db:
                        yield MobileAuthService(user_repository=MobileUserRepository(db),
                                                session_repository=MobileSessionRepository(db), settings=settings,
                                                v2_session_authority=checkpoint, v2_cohort_reader=checkpoint.cohort)

                previous = app.dependency_overrides.copy()
                app.dependency_overrides.update({
                    get_mobile_auth_service: make_service,
                    get_profile_a_runtime: lambda: ProfileARuntime(credentials, checkpoint),
                    get_password_change_checkpoint: lambda: checkpoint,
                })
                try:
                    old = 'synthetic original phrase'
                    new = 'synthetic replacement phrase'
                    with TestClient(app) as client:
                        initial = client.post(base + '/phone/password/register', json={
                            'phone': f'+7705{int(uuid4().hex[:8], 16) % 10**7:07}',
                            'password': old, 'consentVersion': 'fixture',
                        }).json()
                        uid = initial['user']['id']
                        bearer = {'Authorization': 'Bearer ' + initial['access_token']}
                        resume = {'recoveryHandle': initial['recoveryHandle'], 'password': old}
                        second = client.post(base + '/phone/password/resume', json=resume).json()
                        checkpoint.expired = True
                        proof = client.post(base + '/reauth/password', headers=bearer, json={
                            'purpose': 'password_change', 'password': old,
                        }).json()['reauthProof']
                        body = {'reauthProof': proof, 'newPassword': new}
                        with Session(self.engine) as db:
                            row = db.get(MobilePhoneCredential, uid)
                            snapshot = (row.password_hash, row.generation, row.handle_digest)
                            db.add(MobileRecoveryCode(digest=uuid4().hex, user_id=uid, generation=1,
                                                      key_version=1, issued_at=datetime.now(UTC)))
                            db.commit()
                        checkpoint.allow_begin = False
                        denied = client.post(base + '/phone/password/change', headers=bearer, json=body)
                        self.assertEqual(denied.status_code, 503)
                        self.assertEqual(denied.json()['error']['retryAfterSeconds'], int(denied.headers['retry-after']))
                        with Session(self.engine) as db:
                            self.assertIsNone(db.scalar(select(MobileSession.id).where(
                                MobileSession.mobile_user_id == uid, MobileSession.v2_credential_generation == 2)))
                            self.assertEqual(db.get(MobilePhoneCredential, uid).generation, 1)
                            self.assertIsNone(db.get(MobilePasswordReauthProof, credentials.proof_digest(proof)).consumed_at)
                        checkpoint.allow_begin = True
                        with ThreadPoolExecutor(max_workers=2) as pool:
                            attempts = list(pool.map(
                                lambda _: client.post(base + '/phone/password/change', headers=bearer, json=body),
                                range(2),
                            ))
                        for r in attempts:
                            self.assertNotIn(proof, r.text)
                            self.assertNotIn(new, r.text)
                        if accepted:
                            responses = [r for r in attempts if r.status_code == 200]
                            self.assertEqual(len(responses), 1, [r.status_code for r in attempts])
                            current = responses[0].json()['session']
                            self.assertEqual(current['user']['id'], uid)
                            self.assertEqual(responses[0].headers['cache-control'], 'no-store')
                            self.assertEqual(client.get(base + '/me', headers={
                                'Authorization': 'Bearer ' + current['access_token'],
                            }).status_code, 200)
                        else:
                            self.assertTrue(any(r.status_code == 503 for r in attempts))
                            self.assertTrue(all('session' not in r.json() for r in attempts))
                            self.assertIn(uid, checkpoint.pending)
                        self.assertEqual(client.get(base + '/me', headers=bearer).status_code, 401)
                        self.assertEqual(client.post(base + '/refresh', json={
                            'refresh_token': second['refresh_token'],
                        }).status_code, 401)
                        self.assertEqual(client.post(base + '/phone/password/resume', json=resume).status_code, 401)
                        self.assertEqual(client.post(base + '/phone/password/resume', json={
                            **resume, 'password': new,
                        }).status_code, 200 if accepted else 401)
                        with Session(self.engine) as db:
                            row = db.get(MobilePhoneCredential, uid)
                            self.assertEqual((row.generation, row.handle_digest), (2, snapshot[2]))
                            replacement_rows = db.scalars(select(MobileSession).where(
                                MobileSession.mobile_user_id == uid, MobileSession.v2_credential_generation == 2,
                            )).all()
                            self.assertEqual(len(replacement_rows), 2 if accepted else 1)
                            if not accepted:
                                # Committed together even when the external acknowledgement fails.
                                self.assertEqual(db.get(MobilePhoneCredential, uid).generation, 2)
                                self.assertFalse(checkpoint.is_current(uid, replacement_rows[0].id, 2))

                            self.assertIsNone(db.get(MobilePasswordReauthProof, credentials.proof_digest(proof)))
                            self.assertIsNone(db.scalar(select(MobileRecoveryCode).where(MobileRecoveryCode.user_id == uid)))
                            # Synthetic stale application restore, external authority remains live.
                            row.password_hash, row.generation = snapshot[:2]
                            db.commit()
                        self.assertEqual(client.post(base + '/phone/password/resume', json=resume).status_code, 401)
                finally:
                    app.dependency_overrides.clear()
                    app.dependency_overrides.update(previous)

    @skipUnless(REDIS, 'auth-v2 disposable Redis fixture not configured')
    def test_admission_bounds_workers_and_fails_closed_without_redis(self):
        prefix = f'auth-v2-fixture:{uuid4().hex}'
        def limiter(url):
            return RateLimitService(settings=Settings(app_env='staging', redis_url=url, redis_key_prefix=prefix))
        go = Event()
        held = Barrier(3)
        def hold():
            index = uuid4().hex * 2
            def kdf():
                held.wait(8)
                if not go.wait(8):
                    raise TimeoutError('KDF fixture not released')
                return hash_password('fixture-password')
            return run_v2_kdf(self.engine, limiter(REDIS), account_fingerprint=index,
                              client_fingerprint=index, work=kdf)
        with ThreadPoolExecutor(max_workers=2) as pool:
            futures = [pool.submit(hold) for _ in range(2)]
            try:
                held.wait(8)
                with self.assertRaises(DomainHTTPException) as ctx:
                    run_v2_kdf(self.engine, limiter(REDIS), account_fingerprint='a'*64,
                               client_fingerprint='b'*64, work=lambda: self.fail('overbooked KDF'))
                self.assertEqual(ctx.exception.status_code, 429)
            finally:
                go.set()
            self.assertTrue(all('$m=65536,t=3,p=4$' in f.result(10) for f in futures))
        with self.assertRaises(DomainHTTPException) as ctx:
            run_v2_kdf(self.engine, limiter('unix:///tmp/auth-v2-nonexistent-fixture/redis.sock'),
                       account_fingerprint='c'*64, client_fingerprint='d'*64,
                       work=lambda: self.fail('KDF ran without Redis'))
        self.assertEqual(ctx.exception.status_code, 503)
