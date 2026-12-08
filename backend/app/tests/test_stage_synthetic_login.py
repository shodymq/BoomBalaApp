"""Policy tests for the closed synthetic-device staging login.

All values are synthetic: documentation-range addresses (RFC 5737), a reserved
+7000xxxxxxx number and a throwaway signing key. Nothing here reaches a network
or a real target.
"""

from datetime import UTC, datetime, timedelta
import unittest

from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import Settings
from app.core.config.validation import (
    ProductionConfigurationError,
    validate_runtime_configuration,
)
from app.core.exceptions.http import DomainHTTPException
from app.core.security.tokens import hash_secret_value
from app.db.models import Base
from app.db.models.mobile_otp_challenge import MobileOtpChallenge
from app.db.models.mobile_session import MobileSession
from app.db.models.mobile_user import MobileUser
from app.db.repositories.mobile_otp_challenge_repository import MobileOtpChallengeRepository
from app.db.repositories.mobile_session_repository import MobileSessionRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.auth_security.dependencies import AuthRequestContext, resolve_client_ip
from app.modules.mobile_auth.schemas import DevLoginRequest
from app.modules.mobile_auth.service import (
    DEV_LOGIN_PURPOSE,
    STAGE_SYNTHETIC_LOGIN_PURPOSE,
    MobileAuthService,
)

SECRET = 's' * 48
PEER = '192.0.2.10'
PROXY = '127.0.0.1'
PHONE = '+70000000001'
OTHER_PHONE = '+70000000002'
USER_ID = '0123456789abcdef' * 2
OTHER_ID = 'fedcba9876543210' * 2
VID = 'stg_test_credential'
CREDENTIAL = 'credential-' + ('x' * 40)


def make_settings(**overrides) -> Settings:
    values = dict(
        app_env='staging',
        stage_synthetic_login_enabled=True,
        stage_synthetic_login_peer_cidr=f'{PEER}/32',
        stage_synthetic_login_phone=PHONE,
        stage_synthetic_login_user_id=USER_ID,
        trusted_proxy_cidrs=f'{PROXY}/32',
        jwt_secret_key=SECRET,
        database_url='sqlite://',
    )
    values.update(overrides)
    return Settings(**values)


class StageSyntheticLoginConfigTests(unittest.TestCase):
    def _validation_error(self, **overrides) -> str:
        with self.assertRaises(ProductionConfigurationError) as ctx:
            validate_runtime_configuration(make_settings(**overrides))
        return str(ctx.exception)

    def test_production_rejects_flag_and_profile(self) -> None:
        for overrides in (
            {'app_env': 'production'},
            {'app_env': 'production', 'stage_synthetic_login_enabled': False},
        ):
            with self.subTest(overrides=overrides):
                self.assertIn('only when APP_ENV=staging', self._validation_error(**overrides))

    def test_development_and_test_reject_stage_mode(self) -> None:
        for app_env in ('development', 'test'):
            with self.subTest(app_env=app_env):
                self.assertIn('only when APP_ENV=staging', self._validation_error(app_env=app_env))

    def test_dev_login_flag_still_rejected_in_staging_and_not_combinable(self) -> None:
        message = self._validation_error(dev_login_enabled=True)
        self.assertIn('DEV_LOGIN_ENABLED is allowed only in development and test', message)

    def test_profile_without_enable_flag_fails_closed(self) -> None:
        message = self._validation_error(stage_synthetic_login_enabled=False)
        self.assertIn('require STAGE_SYNTHETIC_LOGIN_ENABLED=true', message)

    def test_peer_must_be_exact_single_enrolled_address(self) -> None:
        for peer in (
            '192.0.2.0/24',
            '0.0.0.0/0',
            '192.0.2.10',
            f'{PEER}/32,192.0.2.11/32',
            '127.0.0.1/32',
            'not-an-ip',
            '',
            f'{PROXY}/32',
        ):
            with self.subTest(peer=peer):
                self._validation_error(stage_synthetic_login_peer_cidr=peer)

    def test_peer_must_not_overlap_trusted_proxy(self) -> None:
        message = self._validation_error(trusted_proxy_cidrs='192.0.2.0/24')
        self.assertIn('trusted proxy', message)

    def test_trusted_ingress_is_required(self) -> None:
        self._validation_error(trusted_proxy_cidrs='')

    def test_phone_must_be_synthetic(self) -> None:
        for phone in ('', '+77071234567', '87071234567', '+7000000000', PHONE + '1'):
            with self.subTest(phone=phone):
                self._validation_error(stage_synthetic_login_phone=phone)

    def test_stage_settings_pass_the_stage_check_when_valid(self) -> None:
        from app.core.config.validation import stage_synthetic_login_configuration_error

        self.assertIsNone(stage_synthetic_login_configuration_error(make_settings()))

    def test_no_clerk_only_in_strictly_isolated_profile(self) -> None:
        values = dict(
            database_url='postgresql+psycopg://bb-mobile-iphone-stg@bb-stage-unix.invalid/'
                         'bb_mobile_iphone_stg?host=/run/bb-mobile-iphone-stg-pg',
            redis_url='redis://:test-only-value@127.0.0.1:56387/0',
            backend_cors_origins='https://mobile-staging.boombala.kz:18443',
            ticket_qr_secret='q' * 48,
            push_notifications_enabled=False,
            otp_mock_mode=False,
            mobile_lead_intake_enabled=False,
        )
        self.assertEqual(validate_runtime_configuration(make_settings(**values)).environment, 'staging')
        for bad in (
            {'database_url': 'postgresql+psycopg://another@localhost/db'},
            {'redis_url': 'redis://:test-only-value@127.0.0.1:6379/0'},
            {'push_notifications_enabled': True}, {'mobile_lead_intake_enabled': True},
            {'online_payments_enabled': True}, {'clerk_secret_key': 'test-only-value'},
            {'trusted_proxy_cidrs': '127.0.0.0/24'}, {'stage_synthetic_login_user_id': ''},
        ):
            with self.subTest(bad=bad):
                self._validation_error(**(values | bad))
        regular = dict(stage_synthetic_login_enabled=False, stage_synthetic_login_phone='',
                       stage_synthetic_login_peer_cidr='', stage_synthetic_login_user_id='')
        for env in ('staging', 'production'):
            self.assertIn('CLERK_SECRET_KEY', self._validation_error(**(values | regular | {'app_env': env})))

    def test_default_settings_leave_mode_off(self) -> None:
        settings = Settings(app_env='staging')
        self.assertFalse(settings.stage_synthetic_login_enabled)


class StageSyntheticLoginExchangeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(
            'sqlite://',
            connect_args={'check_same_thread': False},
            poolclass=StaticPool,
        )
        cls.SessionLocal = sessionmaker(
            bind=cls.engine,
            autoflush=False,
            autocommit=False,
            expire_on_commit=False,
            class_=Session,
        )
        Base.metadata.create_all(cls.engine)

    @classmethod
    def tearDownClass(cls) -> None:
        Base.metadata.drop_all(cls.engine)

    def setUp(self) -> None:
        with self.SessionLocal() as session:
            session.query(MobileOtpChallenge).delete()
            session.query(MobileSession).delete()
            session.query(MobileUser).delete()
            session.commit()

    def _issue(
        self,
        *,
        phone: str = PHONE,
        purpose: str = STAGE_SYNTHETIC_LOGIN_PURPOSE,
        lifetime: timedelta = timedelta(seconds=120),
        age: timedelta = timedelta(0),
        active: bool = True,
        user_id: str = USER_ID,
    ) -> str:
        created = datetime.now(UTC) - age
        with self.SessionLocal() as session:
            user = MobileUser(phone=phone, id=user_id)
            session.add(user)
            session.flush()
            user.is_active = active
            challenge = MobileOtpChallengeRepository(session).create(
                verification_id=VID,
                phone=phone,
                purpose=purpose,
                mobile_user_id=user.id,
                code_hash=hash_secret_value(CREDENTIAL, secret_key=SECRET, purpose=purpose),
                expires_at=created + lifetime,
                max_attempts=1,
            )
            challenge.created_at = created
            session.commit()
            return user.id

    def _exchange(
        self,
        *,
        ip: str = PEER,
        phone: str = PHONE,
        credential: str = CREDENTIAL,
        settings: Settings | None = None,
    ):
        with self.SessionLocal() as session:
            service = MobileAuthService(
                settings=settings or make_settings(),
                user_repository=MobileUserRepository(session),
                session_repository=MobileSessionRepository(session),
                otp_challenge_repository=MobileOtpChallengeRepository(session),
            )
            return service.stage_synthetic_login(
                DevLoginRequest(phone=phone, verification_id=VID, credential=credential),
                context=AuthRequestContext(ip_address=ip),
            )

    def _denied(self, status_code: int, code: str, **kwargs) -> None:
        with self.assertRaises(DomainHTTPException) as ctx:
            self._exchange(**kwargs)
        self.assertEqual(ctx.exception.status_code, status_code)
        self.assertEqual(ctx.exception.code, code)

    def _session_count(self) -> int:
        with self.SessionLocal() as session:
            return session.query(MobileSession).count()

    def test_correct_gated_exchange_yields_standard_session_and_replay_fails(self) -> None:
        user_id = self._issue()
        response = self._exchange()
        self.assertEqual(response.user.id, user_id)
        self.assertEqual(self._session_count(), 1)

        self._denied(401, 'dev_login_invalid')
        self.assertEqual(self._session_count(), 1)

    def test_expired_credential_denied(self) -> None:
        self._issue(age=timedelta(seconds=200), lifetime=timedelta(seconds=120))
        self._denied(401, 'dev_login_invalid')
        self.assertEqual(self._session_count(), 0)

    def test_overlong_lifetime_credential_denied_even_if_unexpired(self) -> None:
        self._issue(lifetime=timedelta(hours=1))
        self._denied(401, 'dev_login_invalid')
        self.assertEqual(self._session_count(), 0)

    def test_wrong_peer_denied_without_consuming_credential(self) -> None:
        self._issue()
        for ip in ('192.0.2.11', '198.51.100.7', PROXY, 'unknown', ''):
            with self.subTest(ip=ip):
                self._denied(404, 'dev_login_unavailable', ip=ip)
        self.assertEqual(self._session_count(), 0)
        self._exchange()  # credential intact for the enrolled peer

    def test_peer_resolved_through_trusted_ingress_only(self) -> None:
        networks = make_settings().trusted_proxy_networks
        via_proxy = resolve_client_ip(
            immediate_peer=PROXY, forwarded_for=PEER, trusted_proxy_networks=networks
        )
        self.assertEqual(via_proxy, PEER)
        # Untrusted direct caller spoofing the header is not the enrolled peer.
        spoofed = resolve_client_ip(
            immediate_peer='203.0.113.9', forwarded_for=PEER, trusted_proxy_networks=networks
        )
        self.assertEqual(spoofed, '203.0.113.9')
        self._issue()
        self._denied(404, 'dev_login_unavailable', ip=spoofed)
        # Header absent: ingress address itself is never accepted.
        bare = resolve_client_ip(
            immediate_peer=PROXY, forwarded_for=None, trusted_proxy_networks=networks
        )
        self._denied(404, 'dev_login_unavailable', ip=bare)

    def test_wrong_account_denied_and_no_user_created(self) -> None:
        self._issue()
        self._denied(401, 'dev_login_invalid', phone=OTHER_PHONE)
        with self.SessionLocal() as session:
            self.assertEqual(session.query(MobileUser).count(), 1)
        self.assertEqual(self._session_count(), 0)

    def test_challenge_for_non_pinned_account_is_not_redeemable(self) -> None:
        # Even a well-formed credential for another account cannot be used.
        self._issue(phone=OTHER_PHONE)
        self._denied(401, 'dev_login_invalid', phone=OTHER_PHONE)
        self.assertEqual(self._session_count(), 0)

    def test_same_phone_does_not_substitute_for_pinned_identity(self) -> None:
        self._issue(user_id=OTHER_ID)
        self._denied(401, 'dev_login_invalid')
        self.assertEqual(self._session_count(), 0)

    def test_wrong_credential_consumes_and_inactive_user_denied(self) -> None:
        self._issue()
        self._denied(401, 'dev_login_invalid', credential='wrong-' + ('x' * 40))
        self._denied(401, 'dev_login_invalid')  # now consumed
        self.setUp()
        self._issue(active=False)
        self._denied(401, 'dev_login_invalid')

    def test_dev_login_credential_not_redeemable_on_stage_path(self) -> None:
        self._issue(purpose=DEV_LOGIN_PURPOSE)
        self._denied(401, 'dev_login_invalid')
        self.assertEqual(self._session_count(), 0)

    def test_production_and_ordinary_staging_denied(self) -> None:
        self._issue()
        cases = {
            'production': make_settings(app_env='production'),
            'development': make_settings(app_env='development'),
            'test': make_settings(app_env='test'),
            'ordinary staging': make_settings(stage_synthetic_login_enabled=False),
            'dev flag only': make_settings(
                stage_synthetic_login_enabled=False, dev_login_enabled=True
            ),
            'dev flag combined': make_settings(dev_login_enabled=True),
        }
        for name, settings in cases.items():
            with self.subTest(name=name):
                self._denied(404, 'dev_login_unavailable', settings=settings)
        self.assertEqual(self._session_count(), 0)

    def test_misconfigured_stage_runtime_fails_closed(self) -> None:
        self._issue()
        for overrides in (
            {'stage_synthetic_login_peer_cidr': '192.0.2.0/24'},
            {'stage_synthetic_login_phone': '+77071234567'},
            {'trusted_proxy_cidrs': ''},
        ):
            with self.subTest(overrides=overrides):
                self._denied(
                    503,
                    'dev_login_configuration_error',
                    settings=make_settings(**overrides),
                )
        self.assertEqual(self._session_count(), 0)

    def test_ordinary_dev_login_stays_unavailable_in_staging(self) -> None:
        with self.SessionLocal() as session:
            service = MobileAuthService(
                settings=make_settings(),
                user_repository=MobileUserRepository(session),
                session_repository=MobileSessionRepository(session),
                otp_challenge_repository=MobileOtpChallengeRepository(session),
            )
            with self.assertRaises(DomainHTTPException) as ctx:
                service.dev_login(
                    DevLoginRequest(phone=PHONE, verification_id=VID, credential=CREDENTIAL),
                    context=AuthRequestContext(ip_address=PEER),
                )
        self.assertEqual(ctx.exception.code, 'dev_login_unavailable')


if __name__ == '__main__':
    unittest.main()


DEVICE_KEY = 'k' * 43
DEVICE_KEY_SHA256 = __import__('hashlib').sha256(DEVICE_KEY.encode()).hexdigest()


class StageTesterDeviceLoginTests(StageSyntheticLoginExchangeTests):
    """"Sign in as tester": enrolled device key on the same staging-only gate."""

    def _device(self, *, key: str = DEVICE_KEY, ip: str = PEER, settings: Settings | None = None):
        from app.modules.mobile_auth.schemas import StageTesterLoginRequest

        with self.SessionLocal() as session:
            service = MobileAuthService(
                settings=settings or make_settings(
                    stage_synthetic_login_device_key_sha256=DEVICE_KEY_SHA256
                ),
                user_repository=MobileUserRepository(session),
                session_repository=MobileSessionRepository(session),
                otp_challenge_repository=MobileOtpChallengeRepository(session),
            )
            return service.stage_tester_device_login(
                StageTesterLoginRequest(device_key=key),
                context=AuthRequestContext(ip_address=ip),
            ), service

    def _device_denied(self, status_code: int, code: str, **kwargs) -> None:
        with self.assertRaises(DomainHTTPException) as ctx:
            self._device(**kwargs)
        self.assertEqual(ctx.exception.status_code, status_code)
        self.assertEqual(ctx.exception.code, code)

    def _seed_user(self, active: bool = True) -> None:
        with self.SessionLocal() as session:
            user = MobileUser(phone=PHONE, id=USER_ID)
            session.add(user)
            session.flush()
            user.is_active = active
            session.commit()

    def test_enrolled_key_yields_standard_refreshable_session_repeatedly(self) -> None:
        from app.modules.mobile_auth.schemas import MobileRefreshRequest

        self._seed_user()
        for expected in (1, 2):
            response, service = self._device()
            self.assertEqual(response.user.id, USER_ID)
            self.assertEqual(self._session_count(), expected)
        with self.SessionLocal() as session:
            full_profile = make_settings(
                stage_synthetic_login_device_key_sha256=DEVICE_KEY_SHA256,
                database_url='postgresql+psycopg://bb-mobile-iphone-stg@bb-stage-unix.invalid/'
                             'bb_mobile_iphone_stg?host=/run/bb-mobile-iphone-stg-pg',
                redis_url='redis://:test-only-value@127.0.0.1:56387/0',
                backend_cors_origins='https://mobile-staging.boombala.kz:18443',
                ticket_qr_secret='q' * 48, push_notifications_enabled=False,
                otp_mock_mode=False, mobile_lead_intake_enabled=False,
            )
            service = MobileAuthService(
                settings=full_profile,
                user_repository=MobileUserRepository(session),
                session_repository=MobileSessionRepository(session),
                otp_challenge_repository=MobileOtpChallengeRepository(session),
            )
            refreshed = service.refresh(MobileRefreshRequest(refresh_token=response.refresh_token))
            self.assertEqual(refreshed.user.id, USER_ID)

    def test_wrong_key_denied(self) -> None:
        self._seed_user()
        self._device_denied(401, 'dev_login_invalid', key='x' * 43)
        self.assertEqual(self._session_count(), 0)

    def test_not_enrolled_or_revoked_hash_is_unavailable(self) -> None:
        self._seed_user()
        self._device_denied(404, 'dev_login_unavailable', settings=make_settings())

    def test_wrong_peer_and_non_staging_denied(self) -> None:
        self._seed_user()
        self._device_denied(404, 'dev_login_unavailable', ip='192.0.2.11')
        for env in ('production', 'development', 'test'):
            with self.subTest(env=env):
                self._device_denied(404, 'dev_login_unavailable', settings=make_settings(
                    app_env=env, stage_synthetic_login_device_key_sha256=DEVICE_KEY_SHA256))
        self.assertEqual(self._session_count(), 0)

    def test_inactive_or_missing_synthetic_user_denied(self) -> None:
        self._device_denied(401, 'dev_login_invalid')
        self._seed_user(active=False)
        self._device_denied(401, 'dev_login_invalid')
        self.assertEqual(self._session_count(), 0)

    def test_hash_must_be_lowercase_hex_sha256(self) -> None:
        from app.core.config.validation import stage_synthetic_login_configuration_error

        for bad in ('abc', DEVICE_KEY_SHA256.upper(), DEVICE_KEY_SHA256 + '0'):
            with self.subTest(bad=bad):
                self.assertIn('DEVICE_KEY_SHA256', stage_synthetic_login_configuration_error(
                    make_settings(stage_synthetic_login_device_key_sha256=bad)) or '')
        self.assertIn('only when APP_ENV=staging', stage_synthetic_login_configuration_error(
            make_settings(app_env='production', stage_synthetic_login_enabled=False,
                          stage_synthetic_login_peer_cidr='', stage_synthetic_login_phone='',
                          stage_synthetic_login_user_id='',
                          stage_synthetic_login_device_key_sha256=DEVICE_KEY_SHA256)) or '')
