from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
import os
import unittest

from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import Session, sessionmaker

from app.core.config.settings import Settings
from app.core.security.tokens import hash_secret_value
from app.db.models.mobile_otp_challenge import MobileOtpChallenge
from app.db.models.mobile_session import MobileSession
from app.db.models.mobile_user import MobileUser
from app.db.repositories.mobile_otp_challenge_repository import MobileOtpChallengeRepository
from app.db.repositories.mobile_session_repository import MobileSessionRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.auth_security.dependencies import AuthRequestContext
from app.modules.mobile_auth.schemas import DevLoginRequest
from app.modules.mobile_auth.service import DEV_LOGIN_PURPOSE, MobileAuthService


@unittest.skipUnless(
    os.environ.get('DATABASE_URL', '').startswith('postgresql'),
    'requires the PostgreSQL CI database',
)
class DevLoginPostgresConcurrencyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(os.environ['DATABASE_URL'], pool_pre_ping=True)
        cls.SessionLocal = sessionmaker(
            bind=cls.engine,
            autoflush=False,
            autocommit=False,
            expire_on_commit=False,
            class_=Session,
        )

    @classmethod
    def tearDownClass(cls) -> None:
        cls.engine.dispose()

    def setUp(self) -> None:
        self.phone = '+77079990001'
        self.verification_id = 'dev-pg-concurrency'
        self.credential = 'credential-' + ('p' * 40)
        with self.SessionLocal() as session:
            session.query(MobileOtpChallenge).filter(
                MobileOtpChallenge.id == self.verification_id,
            ).delete(synchronize_session=False)
            user = session.scalar(select(MobileUser).where(MobileUser.phone == self.phone))
            if user is not None:
                session.query(MobileSession).filter(
                    MobileSession.mobile_user_id == user.id,
                ).delete(synchronize_session=False)
                session.delete(user)
            session.commit()

            user = MobileUser(id='dev-pg-user', phone=self.phone, is_active=True)
            session.add(user)
            session.flush()
            session.add(
                MobileOtpChallenge(
                    id=self.verification_id,
                    phone=self.phone,
                    purpose=DEV_LOGIN_PURPOSE,
                    mobile_user_id=user.id,
                    code_hash=hash_secret_value(
                        self.credential,
                        secret_key='d' * 48,
                        purpose=DEV_LOGIN_PURPOSE,
                    ),
                    expires_at=datetime.now(UTC) + timedelta(minutes=5),
                    max_attempts=1,
                )
            )
            session.commit()

    def _attempt(self) -> str:
        with self.SessionLocal() as session:
            service = MobileAuthService(
                settings=Settings(
                    app_env='test',
                    dev_login_enabled=True,
                    dev_login_allowed_cidrs='127.0.0.1/32',
                    jwt_secret_key='d' * 48,
                    database_url=os.environ['DATABASE_URL'],
                ),
                user_repository=MobileUserRepository(session),
                session_repository=MobileSessionRepository(session),
                otp_challenge_repository=MobileOtpChallengeRepository(session),
            )
            try:
                service.dev_login(
                    DevLoginRequest(
                        phone=self.phone,
                        verification_id=self.verification_id,
                        credential=self.credential,
                    ),
                    context=AuthRequestContext(ip_address='127.0.0.1'),
                )
                return 'success'
            except Exception as exc:  # the second transaction must fail closed
                return getattr(exc, 'code', exc.__class__.__name__)

    def test_concurrent_exchange_consumes_credential_once(self) -> None:
        with ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(lambda _: self._attempt(), range(2)))

        self.assertEqual(results.count('success'), 1, results)
        with self.SessionLocal() as session:
            challenge = session.get(MobileOtpChallenge, self.verification_id)
            self.assertIsNotNone(challenge)
            self.assertIsNotNone(challenge.consumed_at)
            self.assertEqual(
                session.scalar(
                    select(func.count())
                    .select_from(MobileSession)
                    .where(MobileSession.mobile_user_id == 'dev-pg-user')
                ),
                1,
            )
