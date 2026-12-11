from __future__ import annotations

import logging
import os
import threading
import unittest
from unittest import mock

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import Settings, get_settings
from app.core.config.validation import (
    ProductionConfigurationError,
    validate_runtime_configuration,
    whatsapp_otp_configuration_errors,
)
from app.core.database.session import get_db_session
from app.core.rate_limit.service import reset_rate_limit_state
from app.db.models import Base
from app.db.models.mobile_session import MobileSession
from app.db.models.mobile_user import MobileUser
from app.db.repositories.mobile_session_repository import MobileSessionRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.main import app
from app.modules.mobile_auth.service import MobileAuthService
from app.modules.mobile_phone_auth.kz_phone import InvalidKazakhstanPhone, normalize_kz_mobile
from app.modules.mobile_phone_auth.otp_store import (
    MemoryOtpStore,
    RedisOtpStore,
    binding,
    code_mac,
)
from app.modules.mobile_phone_auth.whatsapp_sender import (
    HttpResult,
    SendFailed,
    WhatsAppOtpSender,
)

BASE = '/api/v1/mobile/auth/phone'
KEY = 'k' * 40


def issue_test_session(db: Session, user: MobileUser) -> str:
    """Access token for a non-phone test account (stands in for Clerk sign-in)."""
    service = MobileAuthService(
        user_repository=MobileUserRepository(db), session_repository=MobileSessionRepository(db),
        settings=Settings(app_env='test'))
    return service._create_session_for_user(user).access_token


def wa_settings(**over) -> Settings:
    values = dict(
        app_env='test',
        whatsapp_otp_enabled=True,
        whatsapp_otp_provider='console',
        whatsapp_otp_hmac_key=KEY,
        privacy_consent_accepted_versions='legal-approved-test-1',
    )
    values.update(over)
    return Settings(**values)


class KazakhstanPhoneTests(unittest.TestCase):
    def test_accepts_common_formats(self):
        for raw in ('+7 701 123 45 67', '8 (701) 123-45-67', '87011234567', '77011234567', '7011234567', '+77771234567'):
            self.assertEqual(normalize_kz_mobile(raw)[:3], '+77', raw)
        self.assertEqual(normalize_kz_mobile('8 701 123 45 67'), '+77011234567')

    def test_rejects_foreign_landline_and_malformed(self):
        for raw in ('+79161234567', '+380501234567', '+77272123456', '+7701123456', '+770112345678',
                    '', 'abc', '+7 701 123 45 6a', '8701123456', '+77991234567', '+7 000 000 00 00'):
            with self.assertRaises(InvalidKazakhstanPhone, msg=raw):
                normalize_kz_mobile(raw)


class OtpStoreContract:
    def make(self):  # pragma: no cover
        raise NotImplementedError

    def setUp(self):
        self.store = self.make()
        self.b = binding('sign_in', '+77011234567', None)

    def mac(self, vid, code, b=None):
        return code_mac(KEY, vid, b or self.b, code)

    def test_valid_code_is_single_use(self):
        self.store.issue('v1', self.b, self.mac('v1', '123456'), 60, 5)
        self.assertTrue(self.store.verify('v1', self.b, self.mac('v1', '123456')))
        self.assertFalse(self.store.verify('v1', self.b, self.mac('v1', '123456')))

    def test_wrong_code_counts_attempts_and_locks(self):
        self.store.issue('v1', self.b, self.mac('v1', '123456'), 60, 3)
        for _ in range(3):
            self.assertFalse(self.store.verify('v1', self.b, self.mac('v1', '000000')))
        # the correct code no longer works once attempts are exhausted
        self.assertFalse(self.store.verify('v1', self.b, self.mac('v1', '123456')))

    def test_binding_mismatch_fails(self):
        self.store.issue('v1', self.b, self.mac('v1', '123456'), 60, 5)
        other = binding('delete_account', '+77011234567', 'u1')
        self.assertFalse(self.store.verify('v1', other, self.mac('v1', '123456', other)))

    def test_new_code_invalidates_previous_for_same_binding(self):
        self.store.issue('v1', self.b, self.mac('v1', '111111'), 60, 5)
        self.store.issue('v2', self.b, self.mac('v2', '222222'), 60, 5)
        self.assertFalse(self.store.verify('v1', self.b, self.mac('v1', '111111')))
        self.assertTrue(self.store.verify('v2', self.b, self.mac('v2', '222222')))

    def test_revoke(self):
        self.store.issue('v1', self.b, self.mac('v1', '111111'), 60, 5)
        self.store.revoke('v1')
        self.assertFalse(self.store.verify('v1', self.b, self.mac('v1', '111111')))

    def test_concurrent_correct_submissions_succeed_exactly_once(self):
        self.store.issue('v1', self.b, self.mac('v1', '424242'), 60, 5)
        results: list[bool] = []
        barrier = threading.Barrier(20)

        def worker():
            barrier.wait()
            results.append(self.store.verify('v1', self.b, self.mac('v1', '424242')))

        threads = [threading.Thread(target=worker) for _ in range(20)]
        [t.start() for t in threads]
        [t.join() for t in threads]
        self.assertEqual(results.count(True), 1)

    def test_attempt_budget_is_shared_between_concurrent_guesses(self):
        self.store.issue('v1', self.b, self.mac('v1', '424242'), 60, 5)
        results: list[bool] = []
        barrier = threading.Barrier(30)

        def worker(i):
            barrier.wait()
            results.append(self.store.verify('v1', self.b, self.mac('v1', f'{i:06d}')))

        threads = [threading.Thread(target=worker, args=(i,)) for i in range(30)]
        [t.start() for t in threads]
        [t.join() for t in threads]
        self.assertFalse(any(results))
        self.assertFalse(self.store.verify('v1', self.b, self.mac('v1', '424242')))


class MemoryStoreTests(OtpStoreContract, unittest.TestCase):
    def make(self):
        return MemoryOtpStore()


@unittest.skipUnless(os.environ.get('REDIS_TEST_URL'), 'REDIS_TEST_URL not set')
class RedisStoreTests(OtpStoreContract, unittest.TestCase):
    def make(self):
        store = RedisOtpStore(os.environ['REDIS_TEST_URL'], f'test_{os.getpid()}')
        store._r.flushdb()
        return store


class SenderTests(unittest.TestCase):
    def sender(self, result, **over):
        calls = []

        def post(url, headers, payload, timeout):
            calls.append((url, headers, payload, timeout))
            return result

        settings = wa_settings(
            whatsapp_otp_provider='meta',
            whatsapp_cloud_api_version='v99.0',
            whatsapp_cloud_phone_number_id='123456',
            whatsapp_cloud_access_token='EAAtoken',
            whatsapp_otp_template_name='boombala_login',
            **over,
        )
        return WhatsAppOtpSender(settings, post=post), calls

    def test_payload_matches_meta_authentication_template(self):
        sender, calls = self.sender(HttpResult(200, {'messages': [{'id': 'wamid.1'}]}))
        sender.send_code('+77011234567', '654321', 'kk')
        url, headers, payload, _ = calls[0]
        self.assertEqual(url, 'https://graph.facebook.com/v99.0/123456/messages')
        self.assertEqual(headers['Authorization'], 'Bearer EAAtoken')
        self.assertEqual(payload['to'], '77011234567')
        self.assertEqual(payload['type'], 'template')
        self.assertEqual(payload['template']['name'], 'boombala_login')
        self.assertEqual(payload['template']['language']['code'], 'kk')
        body, button = payload['template']['components']
        self.assertEqual(body['parameters'][0]['text'], '654321')
        self.assertEqual((button['sub_type'], button['index']), ('url', '0'))
        self.assertEqual(button['parameters'][0]['text'], '654321')

    def test_ru_locale_uses_ru_template_language(self):
        sender, calls = self.sender(HttpResult(200, {}))
        sender.send_code('+77011234567', '111111', 'ru')
        self.assertEqual(calls[0][2]['template']['language']['code'], 'ru')

    def test_failure_classification(self):
        cases = [
            (HttpResult(400, {'error': {'code': 131026}}), 'undeliverable'),
            (HttpResult(400, {'error': {'code': 131021}}), 'rejected'),  # sender == recipient, not "no WhatsApp"
            (HttpResult(400, {'error': {'code': 131056}}), 'unavailable'),  # pair rate limit: retry later
            (HttpResult(400, {'error': {'code': 130429}}), 'unavailable'),
            (HttpResult(500, {'error': {'code': 131000}}), 'unavailable'),
            (HttpResult(400, {'error': {'code': 133010}}), 'rejected'),  # our number not registered
            (HttpResult(400, {'error': {'code': 132001}}), 'rejected'),
            (HttpResult(401, {'error': {'code': 190}}), 'rejected'),
            (HttpResult(429, None), 'unavailable'),
            (HttpResult(503, None), 'unavailable'),
            (HttpResult(0, None), 'unavailable'),
        ]
        for result, reason in cases:
            sender, _ = self.sender(result)
            with self.assertRaises(SendFailed) as ctx:
                sender.send_code('+77011234567', '123456', 'ru')
            self.assertEqual(ctx.exception.reason, reason)

    def test_code_and_token_are_never_logged(self):
        sender, _ = self.sender(HttpResult(400, {'error': {'code': 131026, 'message': 'x'}}))
        with self.assertLogs('app.modules.mobile_phone_auth.whatsapp_sender', level='DEBUG') as logs:
            with self.assertRaises(SendFailed):
                sender.send_code('+77011234567', '987654', 'ru')
        text = '\n'.join(logs.output)
        self.assertNotIn('987654', text)
        self.assertNotIn('EAAtoken', text)
        self.assertNotIn('+77011234567', text)


class FakeSender:
    """Captures codes in place of the Meta adapter."""

    sent: list[tuple[str, str, str]] = []
    fail_with: str | None = None

    def __init__(self, settings):
        pass

    def send_code(self, phone, code, locale):
        if FakeSender.fail_with:
            raise SendFailed(FakeSender.fail_with)
        FakeSender.sent.append((phone, code, locale))


class PhoneAuthEndpointTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
        cls.SessionLocal = sessionmaker(bind=cls.engine, autoflush=False, expire_on_commit=False, class_=Session)
        Base.metadata.create_all(cls.engine)

        def override_db():
            session = cls.SessionLocal()
            try:
                yield session
            finally:
                session.close()

        app.dependency_overrides[get_db_session] = override_db
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls):
        app.dependency_overrides.clear()
        Base.metadata.drop_all(cls.engine)

    def setUp(self):
        reset_rate_limit_state()
        FakeSender.sent = []
        FakeSender.fail_with = None
        self.settings = wa_settings(
            whatsapp_otp_global_cap_hour=1000, whatsapp_otp_global_cap_day=1000,
            whatsapp_otp_limit_per_phone_hour=50, whatsapp_otp_limit_per_ip_hour=500,
            whatsapp_otp_resend_cooldown_seconds=1, whatsapp_otp_registration_enabled=True,
        )
        app.dependency_overrides[get_settings] = lambda: self.settings
        patcher = mock.patch('app.modules.mobile_phone_auth.dependencies.WhatsAppOtpSender', FakeSender)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.addCleanup(app.dependency_overrides.pop, get_settings, None)
        from app.modules.mobile_phone_auth.dependencies import _memory_store
        _memory_store.cache_clear()
        with self.SessionLocal() as s:
            s.query(MobileSession).delete()
            s.query(MobileUser).delete()
            s.commit()

    # -- helpers -----------------------------------------------------------
    def request(self, phone='+77011234567', locale='ru', path='/otp/request', headers=None):
        return self.client.post(BASE + path, json={'phone': phone, 'locale': locale}, headers=headers or {})

    def last_code(self):
        return FakeSender.sent[-1][1]

    def sign_in(self, phone='+77011234567'):
        r = self.request(phone)
        self.assertEqual(r.status_code, 200, r.text)
        v = self.client.post(BASE + '/otp/verify', json={
            'phone': phone, 'verificationId': r.json()['verificationId'], 'code': self.last_code()})
        return v

    def bearer(self, response):
        return {'Authorization': f"Bearer {response.json()['access_token']}"}

    def google_style_user(self, email='g@boombala.kz'):
        with self.SessionLocal() as s:
            user = MobileUser(email=email, clerk_user_id='user_clerk_1')
            s.add(user)
            s.commit()
            return user.id, {'Authorization': f'Bearer {issue_test_session(s, user)}'}

    # -- feature flag -----------------------------------------------------
    def test_disabled_by_default_everywhere(self):
        self.settings = wa_settings(whatsapp_otp_enabled=False)
        app.dependency_overrides[get_settings] = lambda: self.settings
        config = self.client.get(BASE + '/config')
        self.assertEqual(config.status_code, 200)
        self.assertEqual(config.json(), {
            'enabled': False,
            'registrationEnabled': False,
            'locales': ['ru', 'kk'],
            'phoneV2': {
                'registrationEnabled': False,
                'loginEnabled': False,
                'resumeEnabled': False,
                'recoveryEnabled': False,
                'verificationEnabled': False,
                'passwordReauthEnabled': False,
                'otpTransports': [],
                'passwordPolicy': {
                    'minLength': 12,
                    'maxLength': 128,
                    'normalization': 'NFKC',
                    'compositionRules': False,
                },
            },
        })
        r = self.request()
        self.assertEqual((r.status_code, r.json()['error']['code'] if 'error' in r.json() else r.json().get('code')), (503, 'phone_auth_disabled'))
        self.assertEqual(FakeSender.sent, [])
        self.assertFalse(Settings(app_env='test').whatsapp_otp_enabled)

    # -- sign in ----------------------------------------------------------
    def test_new_phone_creates_account_and_session_works(self):
        r = self.sign_in()
        self.assertEqual(r.status_code, 200, r.text)
        self.assertEqual(r.json()['user']['phone'], '+77011234567')
        me = self.client.get('/api/v1/mobile/auth/me', headers=self.bearer(r))
        self.assertEqual(me.status_code, 200)
        with self.SessionLocal() as s:
            user = s.scalar(select(MobileUser).where(MobileUser.phone == '+77011234567'))
            self.assertIsNotNone(user.phone_verified_at)

    def test_code_is_single_use_and_wrong_code_rejected(self):
        r = self.request()
        vid = r.json()['verificationId']
        bad = self.client.post(BASE + '/otp/verify', json={'phone': '+77011234567', 'verificationId': vid, 'code': '000000' if self.last_code() != '000000' else '111111'})
        self.assertEqual(bad.status_code, 401)
        ok = self.client.post(BASE + '/otp/verify', json={'phone': '+77011234567', 'verificationId': vid, 'code': self.last_code()})
        self.assertEqual(ok.status_code, 200)
        replay = self.client.post(BASE + '/otp/verify', json={'phone': '+77011234567', 'verificationId': vid, 'code': self.last_code()})
        self.assertEqual(replay.status_code, 401)

    def test_same_phone_signs_into_same_account(self):
        first = self.sign_in().json()['user']['id']
        import time; time.sleep(1.1)
        second = self.sign_in().json()['user']['id']
        self.assertEqual(first, second)

    def test_code_for_one_phone_cannot_verify_another(self):
        r = self.request('+77011234567')
        wrong_phone = self.client.post(BASE + '/otp/verify', json={
            'phone': '+77021234567', 'verificationId': r.json()['verificationId'], 'code': self.last_code()})
        self.assertEqual(wrong_phone.status_code, 401)

    def test_invalid_and_foreign_numbers_rejected_before_any_send(self):
        for phone in ('+79161234567', '+7701123', 'hello'):
            self.assertEqual(self.request(phone).status_code, 422)
        self.assertEqual(FakeSender.sent, [])

    def test_unverified_stored_phone_is_never_used_to_sign_in(self):
        with self.SessionLocal() as s:
            s.add(MobileUser(phone='+77011234567', email='old@x.kz'))  # legacy: no phone_verified_at
            s.commit()
        r = self.sign_in()
        self.assertEqual(r.status_code, 409)
        self.assertEqual(r.json()['error']['code'] if 'error' in r.json() else r.json()['code'], 'phone_not_verified_owner')

    def test_phone_signin_does_not_merge_into_email_account(self):
        uid, _ = self.google_style_user()
        r = self.sign_in()
        self.assertNotEqual(r.json()['user']['id'], uid)
        with self.SessionLocal() as s:
            self.assertEqual(s.query(MobileUser).count(), 2)

    def test_delivery_failure_invalidates_code_and_reports_whatsapp_missing(self):
        FakeSender.fail_with = 'undeliverable'
        r = self.request()
        self.assertEqual(r.status_code, 422)
        self.assertEqual(r.json()['error']['code'] if 'error' in r.json() else r.json()['code'], 'otp_undeliverable')
        FakeSender.fail_with = 'unavailable'
        import time; time.sleep(1.1)
        self.assertEqual(self.request().status_code, 503)

    # -- linking ----------------------------------------------------------
    def test_explicit_link_verifies_phone_but_phone_alone_never_opens_google_account(self):
        uid, headers = self.google_style_user()
        r = self.request('+77051234567', path='/link/request', headers=headers)
        self.assertEqual(r.status_code, 200, r.text)
        v = self.client.post(BASE + '/link/verify', json={
            'phone': '+77051234567', 'verificationId': r.json()['verificationId'], 'code': self.last_code()}, headers=headers)
        self.assertEqual(v.status_code, 200, v.text)
        with self.SessionLocal() as s:
            self.assertIsNotNone(s.get(MobileUser, uid).phone_verified_at)
        import time; time.sleep(1.1)
        again = self.sign_in('+77051234567')  # e.g. the number was later reassigned
        self.assertEqual(again.status_code, 409, again.text)
        self.assertEqual(again.json()['error']['code'] if 'error' in again.json() else again.json()['code'], 'use_linked_sign_in')
        self.assertNotIn('access_token', again.json())

    def test_d1_flag_lets_explicitly_linked_phone_open_the_same_account(self):
        uid, headers = self.google_style_user()
        r = self.request('+77051234568', path='/link/request', headers=headers)
        v = self.client.post(BASE + '/link/verify', json={
            'phone': '+77051234568', 'verificationId': r.json()['verificationId'], 'code': self.last_code()}, headers=headers)
        self.assertEqual(v.status_code, 200, v.text)
        self.settings.whatsapp_otp_linked_account_sign_in = True
        import time; time.sleep(1.1)
        again = self.sign_in('+77051234568')
        self.assertEqual(again.status_code, 200, again.text)
        self.assertEqual(again.json()['user']['id'], uid)  # same family account, no duplicate
        with self.SessionLocal() as s:
            self.assertEqual(s.query(MobileUser).filter(MobileUser.phone == '+77051234568').count(), 1)

    def test_link_requires_authentication(self):
        self.assertEqual(self.request(path='/link/request').status_code, 401)

    def test_link_to_phone_owned_by_another_account_is_refused(self):
        other = self.sign_in('+77011234567').json()['user']['id']
        _, headers = self.google_style_user()
        # The request does not reveal ownership (no enumeration); verification does,
        # and only to whoever holds the phone.
        r = self.request('+77011234567', path='/link/request', headers=headers)
        self.assertEqual(r.status_code, 200, r.text)
        v = self.client.post(BASE + '/link/verify', json={
            'phone': '+77011234567', 'verificationId': r.json()['verificationId'], 'code': self.last_code()}, headers=headers)
        self.assertEqual(v.status_code, 409)
        with self.SessionLocal() as s:
            self.assertEqual(s.get(MobileUser, other).phone, '+77011234567')

    def test_sign_in_code_cannot_be_used_to_link(self):
        _, headers = self.google_style_user()
        issued = self.request('+77051234567')  # sign_in purpose
        v = self.client.post(BASE + '/link/verify', json={
            'phone': '+77051234567', 'verificationId': issued.json()['verificationId'], 'code': self.last_code()}, headers=headers)
        self.assertEqual(v.status_code, 401)

    def test_second_different_phone_cannot_replace_linked_phone(self):
        _, headers = self.google_style_user()
        r = self.request('+77051234567', path='/link/request', headers=headers)
        self.client.post(BASE + '/link/verify', json={
            'phone': '+77051234567', 'verificationId': r.json()['verificationId'], 'code': self.last_code()}, headers=headers)
        import time; time.sleep(1.1)
        self.assertEqual(self.request('+77061234567', path='/link/request', headers=headers).status_code, 409)

    # -- deletion re-auth ---------------------------------------------------
    def reauth_code(self, headers):
        r = self.client.post(BASE + '/reauth/request', json={'locale': 'ru'}, headers=headers)
        self.assertEqual(r.status_code, 200, r.text)
        return r.json()['verificationId'], self.last_code()

    def test_phone_only_account_can_delete_with_fresh_code(self):
        signed = self.sign_in()
        headers = self.bearer(signed)
        vid, code = self.reauth_code(headers)
        r = self.client.post('/api/v1/mobile/me/account-deletion', headers=headers, json={
            'phoneVerificationId': vid, 'phoneCode': code, 'confirmation': 'DELETE'})
        self.assertEqual(r.status_code, 200, r.text)
        with self.SessionLocal() as s:
            user = s.get(MobileUser, signed.json()['user']['id'])
            self.assertIsNone(user.phone)
            self.assertIsNone(user.phone_verified_at)
            self.assertIsNotNone(user.deleted_at)
        # the phone is free again and the old session is dead
        self.assertEqual(self.client.get('/api/v1/mobile/auth/me', headers=headers).status_code, 401)

    def test_sign_in_code_cannot_authorise_deletion(self):
        signed = self.sign_in()
        headers = self.bearer(signed)
        import time; time.sleep(1.1)
        issued = self.request()  # a sign_in code for the same phone
        r = self.client.post('/api/v1/mobile/me/account-deletion', headers=headers, json={
            'phoneVerificationId': issued.json()['verificationId'], 'phoneCode': self.last_code(), 'confirmation': 'DELETE'})
        self.assertEqual(r.status_code, 403)

    def test_deletion_requires_exactly_one_proof(self):
        headers = self.bearer(self.sign_in())
        self.assertEqual(self.client.post('/api/v1/mobile/me/account-deletion', headers=headers,
                                          json={'confirmation': 'DELETE'}).status_code, 422)
        self.assertEqual(self.client.post('/api/v1/mobile/me/account-deletion', headers=headers, json={
            'clerkSessionToken': 'x', 'phoneVerificationId': 'v', 'phoneCode': '123456', 'confirmation': 'DELETE'}).status_code, 422)

    def test_reauth_request_for_account_without_verified_phone_is_refused(self):
        _, headers = self.google_style_user()
        r = self.client.post(BASE + '/reauth/request', json={'locale': 'ru'}, headers=headers)
        self.assertEqual(r.status_code, 409)

    # -- limits -----------------------------------------------------------
    def test_resend_cooldown(self):
        self.settings = wa_settings(whatsapp_otp_resend_cooldown_seconds=60, whatsapp_otp_global_cap_hour=1000,
                                    whatsapp_otp_global_cap_day=1000, whatsapp_otp_limit_per_phone_hour=50, whatsapp_otp_limit_per_ip_hour=500)
        app.dependency_overrides[get_settings] = lambda: self.settings
        self.assertEqual(self.request().status_code, 200)
        r = self.request()
        self.assertEqual(r.status_code, 429)
        self.assertIn('Retry-After', r.headers)
        self.assertEqual(len(FakeSender.sent), 1)

    def test_per_phone_hourly_limit(self):
        self.settings = wa_settings(whatsapp_otp_resend_cooldown_seconds=1, whatsapp_otp_limit_per_phone_hour=2,
                                    whatsapp_otp_global_cap_hour=1000, whatsapp_otp_global_cap_day=1000, whatsapp_otp_limit_per_ip_hour=500)
        app.dependency_overrides[get_settings] = lambda: self.settings
        import time
        self.assertEqual(self.request().status_code, 200)
        time.sleep(1.1)
        self.assertEqual(self.request().status_code, 200)
        time.sleep(1.1)
        self.assertEqual(self.request().status_code, 429)
        self.assertEqual(len(FakeSender.sent), 2)

    def test_global_spending_cap_stops_all_sends(self):
        self.settings = wa_settings(whatsapp_otp_global_cap_hour=2, whatsapp_otp_global_cap_day=100,
                                    whatsapp_otp_resend_cooldown_seconds=1, whatsapp_otp_limit_per_phone_hour=50, whatsapp_otp_limit_per_ip_hour=500)
        app.dependency_overrides[get_settings] = lambda: self.settings
        self.assertEqual(self.request('+77011234567').status_code, 200)
        self.assertEqual(self.request('+77021234567').status_code, 200)
        r = self.request('+77051234567')
        self.assertEqual(r.status_code, 503)
        self.assertEqual(len(FakeSender.sent), 2)

    def test_per_ip_limit_with_many_numbers(self):
        self.settings = wa_settings(whatsapp_otp_limit_per_ip_hour=3, whatsapp_otp_global_cap_hour=1000,
                                    whatsapp_otp_global_cap_day=1000, whatsapp_otp_limit_per_phone_hour=50, whatsapp_otp_resend_cooldown_seconds=1)
        app.dependency_overrides[get_settings] = lambda: self.settings
        statuses = [self.request(f'+7701123456{i}').status_code for i in range(5)]
        self.assertEqual(statuses, [200, 200, 200, 429, 429])

    def test_denied_request_does_not_burn_global_budget(self):
        self.settings = wa_settings(whatsapp_otp_global_cap_hour=3, whatsapp_otp_global_cap_day=100,
                                    whatsapp_otp_resend_cooldown_seconds=60, whatsapp_otp_limit_per_phone_hour=50, whatsapp_otp_limit_per_ip_hour=500)
        app.dependency_overrides[get_settings] = lambda: self.settings
        self.assertEqual(self.request('+77011234567').status_code, 200)
        for _ in range(5):  # cooldown rejects; must not consume the global cap
            self.assertEqual(self.request('+77011234567').status_code, 429)
        self.assertEqual(self.request('+77021234567').status_code, 200)
        self.assertEqual(self.request('+77051234567').status_code, 200)


class ConsentVersionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
        cls.SessionLocal = sessionmaker(bind=cls.engine, autoflush=False, expire_on_commit=False, class_=Session)
        Base.metadata.create_all(cls.engine)

        def override_db():
            s = cls.SessionLocal()
            try:
                yield s
            finally:
                s.close()

        app.dependency_overrides[get_db_session] = override_db
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls):
        app.dependency_overrides.clear()
        Base.metadata.drop_all(cls.engine)

    def onboard(self, version, accepted='legal-approved-test-1', env='test'):
        with self.SessionLocal() as s:
            s.query(MobileSession).delete()
            s.query(MobileUser).delete()
            user = MobileUser(email='c@boombala.kz')
            s.add(user)
            s.commit()
            token = issue_test_session(s, user)
        settings = Settings(app_env=env, privacy_consent_accepted_versions=accepted)
        app.dependency_overrides[get_settings] = lambda: settings
        self.addCleanup(app.dependency_overrides.pop, get_settings, None)
        return self.client.post('/api/v1/mobile/onboarding/complete', headers={'Authorization': f'Bearer {token}'}, json={
            'firstName': 'Айдана', 'privacyConsentAccepted': True, 'privacyConsentVersion': version, 'children': []})

    def test_unapproved_version_is_rejected_and_nothing_recorded(self):
        r = self.onboard('whatever-the-client-says')
        self.assertEqual(r.status_code, 422, r.text)
        with self.SessionLocal() as s:
            self.assertIsNone(s.scalar(select(MobileUser)).privacy_consent_version)

    def test_approved_version_is_recorded(self):
        r = self.onboard('legal-approved-test-1')
        self.assertEqual(r.status_code, 200, r.text)
        with self.SessionLocal() as s:
            self.assertEqual(s.scalar(select(MobileUser)).privacy_consent_version, 'legal-approved-test-1')

    def test_multiple_approved_versions_allow_rolling_upgrades(self):
        self.assertEqual(self.onboard('v-new', accepted='v-old, v-new').status_code, 200)

    def test_production_without_configured_versions_fails_closed(self):
        # Single consent policy (hardening 4fe5138): production refuses to
        # start without the legally approved list, so it never reaches
        # onboarding with an empty one.
        from app.core.config.validation import validate_runtime_configuration
        from app.core.config.validation import ProductionConfigurationError
        with self.assertRaises(ProductionConfigurationError) as ctx:
            validate_runtime_configuration(ConfigurationValidationTests().prod(
                privacy_consent_accepted_versions=''))
        self.assertIn('PRIVACY_CONSENT_ACCEPTED_VERSIONS is required in production', str(ctx.exception))


class ConfigurationValidationTests(unittest.TestCase):
    def prod(self, **over):
        base = dict(
            app_env='production', jwt_secret_key='p' * 48, otp_mock_mode=False,
            database_url='postgresql+psycopg://boom:secret@db.internal:5432/boom',
            backend_cors_origins='https://app.boombala.kz', ticket_qr_secret='q' * 48,
            redis_url='redis://127.0.0.1:6379/0', trusted_proxy_cidrs='127.0.0.1/32',
            clerk_secret_key='sk_test_' + 'c' * 48, clerk_issuer='https://clerk.example.test',
            clerk_jwks_url='https://clerk.example.test/.well-known/jwks.json', clerk_authorized_parties='boombala-mobile',
            privacy_consent_accepted_versions='legal-approved-test-1',
            freedompay_merchant_id='merchant', freedompay_secret_key='secret', freedompay_base_url='https://api.freedompay.kz',
            freedompay_result_url='https://api.boombala.kz/payments/result', freedompay_success_url='https://app.boombala.kz/ok',
            freedompay_failure_url='https://app.boombala.kz/fail',
        )
        base.update(over)
        return Settings(**base)

    def test_feature_is_off_by_default_and_production_is_valid_without_it(self):
        s = self.prod()
        self.assertFalse(s.whatsapp_otp_enabled)
        validate_runtime_configuration(s)

    def test_enabling_requires_complete_meta_configuration(self):
        errs = whatsapp_otp_configuration_errors(self.prod(whatsapp_otp_enabled=True))
        joined = ' '.join(errs)
        for needle in ('WHATSAPP_CLOUD_API_VERSION', 'WHATSAPP_CLOUD_PHONE_NUMBER_ID', 'WHATSAPP_CLOUD_ACCESS_TOKEN',
                       'WHATSAPP_OTP_TEMPLATE_NAME', 'WHATSAPP_OTP_HMAC_KEY'):
            self.assertIn(needle, joined)
        with self.assertRaises(ProductionConfigurationError):
            validate_runtime_configuration(self.prod(whatsapp_otp_enabled=True))

    def test_complete_configuration_passes(self):
        s = self.prod(whatsapp_otp_enabled=True, whatsapp_cloud_api_version='v99.0', whatsapp_cloud_phone_number_id='109876543210987',
                      whatsapp_cloud_access_token='t', whatsapp_otp_template_name='n', whatsapp_otp_hmac_key='h' * 40)
        self.assertEqual(whatsapp_otp_configuration_errors(s), [])
        validate_runtime_configuration(s)

    def test_hmac_key_must_not_reuse_jwt_secret(self):
        s = self.prod(whatsapp_otp_enabled=True, whatsapp_cloud_api_version='v', whatsapp_cloud_phone_number_id='1',
                      whatsapp_cloud_access_token='t', whatsapp_otp_template_name='n', whatsapp_otp_hmac_key='p' * 48)
        self.assertTrue(any('HMAC' in e for e in whatsapp_otp_configuration_errors(s)))

    def test_console_provider_refused_in_production(self):
        s = self.prod(whatsapp_otp_enabled=True, whatsapp_otp_provider='console', whatsapp_otp_hmac_key='h' * 40)
        self.assertTrue(any('console' in e for e in whatsapp_otp_configuration_errors(s)))

    def test_unset_consent_version_stops_production_and_placeholders_do(self):
        with self.assertRaises(ProductionConfigurationError):
            validate_runtime_configuration(self.prod(privacy_consent_accepted_versions=''))
        for value in ('v1-pending-legal', 'PLACEHOLDER-1'):
            with self.assertRaises(ProductionConfigurationError, msg=value):
                validate_runtime_configuration(self.prod(privacy_consent_accepted_versions=value))


if __name__ == '__main__':
    unittest.main()
