from datetime import UTC, datetime, timedelta
import unittest

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import Settings
from app.core.config.validation import ProductionConfigurationError, validate_runtime_configuration
from app.core.database.session import get_db_session
from app.core.exceptions.http import DomainHTTPException
from app.core.security.tokens import hash_secret_value
from app.db.models import Base
from app.db.models.mobile_otp_challenge import MobileOtpChallenge
from app.db.models.mobile_session import MobileSession
from app.db.models.mobile_user import MobileUser
from app.db.repositories.mobile_otp_challenge_repository import MobileOtpChallengeRepository
from app.db.repositories.mobile_session_repository import MobileSessionRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.main import app
from app.modules.auth_security.dependencies import AuthRequestContext, get_auth_request_context
from app.modules.mobile_auth.dependencies import get_mobile_auth_service
from app.modules.mobile_auth.service import DEV_LOGIN_PURPOSE, MobileAuthService


class DevLoginTests(unittest.TestCase):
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

        def override_get_db_session():
            session = cls.SessionLocal()
            try:
                yield session
            finally:
                session.close()

        def override_context() -> AuthRequestContext:
            return AuthRequestContext(ip_address='127.0.0.1')

        def override_service():
            session = cls.SessionLocal()
            try:
                yield MobileAuthService(
                    settings=Settings(
                        app_env='test',
                        dev_login_enabled=True,
                        dev_login_allowed_cidrs='127.0.0.1/32',
                        jwt_secret_key='d' * 48,
                        database_url='sqlite://',
                    ),
                    user_repository=MobileUserRepository(session),
                    session_repository=MobileSessionRepository(session),
                    otp_challenge_repository=MobileOtpChallengeRepository(session),
                )
            finally:
                session.close()

        app.dependency_overrides[get_db_session] = override_get_db_session
        app.dependency_overrides[get_auth_request_context] = override_context
        app.dependency_overrides[get_mobile_auth_service] = override_service
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        app.dependency_overrides.clear()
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
        phone: str = '+77071234567',
        expires_at: datetime | None = None,
    ) -> tuple[str, str, str]:
        credential = 'credential-' + ('x' * 40)
        verification_id = 'dev_test_credential'
        with self.SessionLocal() as session:
            user = MobileUserRepository(session).create(phone=phone)
            MobileOtpChallengeRepository(session).create(
                verification_id=verification_id,
                phone=phone,
                purpose=DEV_LOGIN_PURPOSE,
                mobile_user_id=user.id,
                code_hash=hash_secret_value(
                    credential,
                    secret_key='d' * 48,
                    purpose=DEV_LOGIN_PURPOSE,
                ),
                expires_at=expires_at or datetime.now(UTC) + timedelta(minutes=5),
                max_attempts=1,
            )
            session.commit()
            return user.id, phone, credential

    def _post(self, phone: str, credential: str, verification_id: str = 'dev_test_credential'):
        return self.client.post(
            '/api/v1/mobile/auth/dev-login',
            json={
                'phone': phone,
                'verification_id': verification_id,
                'credential': credential,
            },
        )

    def test_existing_user_gets_normal_session_and_replay_is_rejected(self) -> None:
        user_id, phone, credential = self._issue()

        response = self._post(phone, credential)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['user']['id'], user_id)
        with self.SessionLocal() as session:
            self.assertEqual(session.query(MobileSession).count(), 1)

        replay = self._post(phone, credential)
        self.assertEqual(replay.status_code, 401)
        self.assertEqual(replay.json()['error']['code'], 'dev_login_invalid')

    def test_unknown_credential_wrong_phone_and_expired_credential_fail(self) -> None:
        _, phone, credential = self._issue()

        unknown = self._post(phone, 'unknown-' + ('x' * 40))
        self.assertEqual(unknown.status_code, 401)
        self.assertEqual(unknown.json()['error']['code'], 'dev_login_invalid')

        wrong_phone = self._post('+77071234568', credential)
        self.assertEqual(wrong_phone.status_code, 401)
        self.assertEqual(wrong_phone.json()['error']['code'], 'dev_login_invalid')

        self.setUp()
        _, phone, credential = self._issue(
            expires_at=datetime.now(UTC) - timedelta(seconds=1),
        )
        expired = self._post(phone, credential)
        self.assertEqual(expired.status_code, 401)
        self.assertEqual(expired.json()['error']['code'], 'dev_login_invalid')

    def test_no_user_is_created_by_dev_login(self) -> None:
        response = self._post('+77071234569', 'unknown-' + ('x' * 40))
        self.assertEqual(response.status_code, 401)
        with self.SessionLocal() as session:
            self.assertEqual(session.query(MobileUser).count(), 0)

    def test_production_rejects_enabled_bypass_at_startup(self) -> None:
        with self.assertRaisesRegex(
            ProductionConfigurationError,
            'DEV_LOGIN_ENABLED is allowed only in development, test and staging',
        ):
            validate_runtime_configuration(
                Settings(
                    app_env='production',
                    dev_login_enabled=True,
                    database_url='postgresql+psycopg://boom:secret@db.internal:5432/boom',
                )
            )

    def test_staging_dev_login_requires_single_vpn_peer_addresses(self) -> None:
        from app.core.config.validation import _dev_login_configuration_error

        def error(cidrs: str) -> str | None:
            return _dev_login_configuration_error(
                Settings(app_env='staging', dev_login_enabled=True, dev_login_allowed_cidrs=cidrs)
            )

        self.assertIsNone(error('10.8.0.6/32'))
        self.assertIsNone(error('fd00::6/128'))
        for cidrs in ('', '10.8.0.0/24', '0.0.0.0/0', '10.8.0.6/32,10.8.0.0/16'):
            with self.subTest(cidrs=cidrs):
                self.assertIsNotNone(error(cidrs))
        self.assertIsNone(
            _dev_login_configuration_error(Settings(app_env='staging', dev_login_enabled=False))
        )

    def test_staging_service_guard_allows_only_the_vpn_peer(self) -> None:
        settings = Settings(
            app_env='staging', dev_login_enabled=True, dev_login_allowed_cidrs='10.8.0.6/32'
        )
        service = MobileAuthService.__new__(MobileAuthService)
        service.settings = settings
        service._ensure_dev_login_available(AuthRequestContext(ip_address='10.8.0.6'))
        with self.assertRaises(DomainHTTPException) as ctx:
            service._ensure_dev_login_available(AuthRequestContext(ip_address='10.8.0.7'))
        self.assertEqual(ctx.exception.status_code, 404)
        production = Settings(
            app_env='production', dev_login_enabled=True, dev_login_allowed_cidrs='10.8.0.6/32'
        )
        service.settings = production
        with self.assertRaises(DomainHTTPException):
            service._ensure_dev_login_available(AuthRequestContext(ip_address='10.8.0.6'))
