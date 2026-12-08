"""Closed-device authentication contracts on a disposable in-memory database."""

from datetime import UTC, datetime, timedelta
import unittest

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.validation import stage_synthetic_login_configuration_error
from app.core.exceptions.http import DomainHTTPException
from app.core.security import stage_device
from app.db.models import Base
from app.db.models.mobile_otp_challenge import MobileOtpChallenge
from app.db.models.mobile_session import MobileSession
from app.db.models.mobile_user import MobileUser
from app.db.repositories.mobile_otp_challenge_repository import MobileOtpChallengeRepository
from app.db.repositories.mobile_session_repository import MobileSessionRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.auth_security.dependencies import AuthRequestContext
from app.modules.mobile_auth.schemas import DevLoginRequest, MobileRefreshRequest
from app.modules.mobile_auth.service import MobileAuthService
from app.tests.test_stage_synthetic_login import (
    CREDENTIAL,
    OTHER_ID,
    PEER,
    PHONE,
    USER_ID,
    VID,
    make_settings,
)


def _public(key: ec.EllipticCurvePrivateKey) -> str:
    return stage_device.encode(key.public_key().public_bytes(
        serialization.Encoding.X962,
        serialization.PublicFormat.UncompressedPoint,
    ))


class StageDeviceLoginTests(unittest.TestCase):
    def setUp(self) -> None:
        engine = create_engine(
            'sqlite://',
            connect_args={'check_same_thread': False},
            poolclass=StaticPool,
        )
        self.addCleanup(engine.dispose)
        Base.metadata.create_all(engine)
        self.sessions = sessionmaker(bind=engine, expire_on_commit=False, class_=Session)
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.peer = AuthRequestContext(ip_address=PEER)
        self.profile = dict(
            database_url='postgresql+psycopg://bb-mobile-iphone-stg@bb-stage-unix.invalid/'
                         'bb_mobile_iphone_stg?host=/run/bb-mobile-iphone-stg-pg',
            redis_url='redis://:test-only-value@127.0.0.1:56387/0',
            backend_cors_origins='https://mobile-staging.boombala.kz:18443',
            ticket_qr_secret='q' * 48,
            push_notifications_enabled=False,
            otp_mock_mode=False,
            mobile_lead_intake_enabled=False,
            stage_synthetic_device_required=True,
            stage_synthetic_device_public_key=_public(self.key),
        )
        with self.sessions() as db:
            db.add(MobileUser(id=USER_ID, phone=PHONE))
            db.commit()

    def _service(self, db: Session, **overrides) -> MobileAuthService:
        return MobileAuthService(
            settings=make_settings(**(self.profile | overrides)),
            user_repository=MobileUserRepository(db),
            session_repository=MobileSessionRepository(db),
            otp_challenge_repository=MobileOtpChallengeRepository(db),
        )

    def _issue(self) -> tuple[str, str]:
        with self.sessions() as db:
            data = self._service(db).stage_device_challenge(self.peer)
            self.assertEqual(data['expires_in_seconds'], 60)
            self.assertIsInstance(data['challenge_id'], str)
            self.assertIsInstance(data['message'], str)
            return data['challenge_id'], data['message']

    def _exchange(self, challenge_id: str, message: str, *, key=None):
        signature = (key or self.key).sign(stage_device.decode(message), ec.ECDSA(hashes.SHA256()))
        with self.sessions() as db:
            return self._service(db).stage_device_exchange(
                challenge_id, message, stage_device.encode(signature), self.peer,
            )

    def test_enrolled_device_gets_one_normal_session_refresh_and_logout(self) -> None:
        auth = self._exchange(*self._issue())
        self.assertEqual(auth.user.id, USER_ID)
        with self.sessions() as db:
            service = self._service(db)
            service.require_mobile_session_peer(self.peer)
            refreshed = service.refresh(MobileRefreshRequest(refresh_token=auth.refresh_token))
            self.assertEqual(refreshed.user.id, USER_ID)
            self.assertNotEqual(auth.refresh_token, refreshed.refresh_token)
            service.logout(refreshed.access_token)
            self.assertEqual(db.query(MobileSession).count(), 1)
            self.assertIsNotNone(db.query(MobileSession).one().revoked_at)
            with self.assertRaises(DomainHTTPException) as ctx:
                service.refresh(MobileRefreshRequest(refresh_token=refreshed.refresh_token))
            self.assertEqual(ctx.exception.status_code, 401)

    def test_exchange_is_single_use_and_issued_token_is_for_pinned_account(self) -> None:
        issued = self._issue()
        self._exchange(*issued)
        with self.assertRaises(DomainHTTPException) as ctx:
            self._exchange(*issued)
        self.assertEqual(ctx.exception.status_code, 401)
        with self.sessions() as db:
            self.assertEqual(db.query(MobileSession).count(), 1)
            self.assertEqual(db.query(MobileSession).one().mobile_user_id, USER_ID)

    def test_expired_challenge_is_not_accepted(self) -> None:
        issued = self._issue()
        with self.sessions() as db:
            row = db.query(MobileOtpChallenge).one()
            row.created_at = datetime.now(UTC) - timedelta(seconds=61)
            row.expires_at = row.created_at + timedelta(seconds=60)
            db.commit()
        with self.assertRaises(DomainHTTPException) as ctx:
            self._exchange(*issued)
        self.assertEqual(ctx.exception.status_code, 401)

    def test_second_issue_replaces_first_without_extra_session(self) -> None:
        first = self._issue()
        second = self._issue()
        with self.assertRaises(DomainHTTPException):
            self._exchange(*first)
        self.assertEqual(self._exchange(*second).user.id, USER_ID)
        with self.sessions() as db:
            self.assertEqual(db.query(MobileSession).count(), 1)

    def test_another_device_has_no_session(self) -> None:
        with self.assertRaises(DomainHTTPException) as ctx:
            self._exchange(*self._issue(), key=ec.generate_private_key(ec.SECP256R1()))
        self.assertEqual(ctx.exception.status_code, 401)
        with self.sessions() as db:
            self.assertEqual(db.query(MobileSession).count(), 0)

    def test_fixed_peer_across_login_and_session_endpoints(self) -> None:
        with self.sessions() as db:
            service = self._service(db)
            context = AuthRequestContext(ip_address='192.0.2.11')
            for operation in (service.stage_device_challenge, service.require_mobile_session_peer):
                with self.assertRaises(DomainHTTPException) as ctx:
                    operation(context)
                self.assertEqual(ctx.exception.status_code, 404)
            self.assertEqual(db.query(MobileOtpChallenge).count(), 0)

    def test_unregistered_or_removed_key_blocks_login_and_existing_session(self) -> None:
        auth = self._exchange(*self._issue())
        with self.sessions() as db:
            service = self._service(db, stage_synthetic_device_public_key='')
            with self.assertRaises(DomainHTTPException) as ctx:
                service.stage_device_challenge(self.peer)
            self.assertEqual(ctx.exception.status_code, 404)
            with self.assertRaises(DomainHTTPException):
                service.refresh(MobileRefreshRequest(refresh_token=auth.refresh_token))
            with self.assertRaises(DomainHTTPException):
                service.get_current_user(auth.access_token)

    def test_closed_device_mode_never_falls_back_to_hand_entered_credential(self) -> None:
        with self.sessions() as db:
            service = self._service(db, stage_synthetic_device_public_key='')
            with self.assertRaises(DomainHTTPException) as ctx:
                service.stage_synthetic_login(
                    DevLoginRequest(phone=PHONE, verification_id=VID, credential=CREDENTIAL),
                    context=self.peer,
                )
            self.assertEqual(ctx.exception.status_code, 404)

    def test_invalid_profile_rejected_and_wrong_account_has_no_challenge(self) -> None:
        for overrides in (
            {'app_env': 'production'},
            {'stage_synthetic_device_required': False},
            {'stage_synthetic_device_public_key': 'invalid-fixture'},
        ):
            with self.subTest(overrides=overrides):
                settings = make_settings(**(self.profile | overrides))
                self.assertIsNotNone(stage_synthetic_login_configuration_error(settings))
        with self.sessions() as db:
            with self.assertRaises(DomainHTTPException) as ctx:
                self._service(db, stage_synthetic_login_user_id=OTHER_ID).stage_device_challenge(self.peer)
            self.assertEqual(ctx.exception.status_code, 401)
            self.assertEqual(db.query(MobileOtpChallenge).count(), 0)

    def test_operator_revokes_sessions_and_challenges_only_for_pinned_account(self) -> None:
        from scripts.revoke_stage_device_login import (
            RevocationScopeError,
            revoke_pinned_stage_device,
        )

        auth = self._exchange(*self._issue())
        self._issue()  # Pending proof also retires before a key is re-enrolled.
        with self.sessions() as db:
            service = self._service(db)
            with self.assertRaises(RevocationScopeError):
                revoke_pinned_stage_device(service.settings, db)
            db.add(MobileUser(id=OTHER_ID, phone='+70000000002'))
            db.commit()
            MobileSessionRepository(db).create(
                session_id='other-fixture-id', mobile_user_id=OTHER_ID,
                refresh_token_hash='synthetic', expires_at=datetime.now(UTC) + timedelta(days=1),
            )
            disabled = self._service(db, stage_synthetic_device_public_key='').settings
            self.assertEqual(revoke_pinned_stage_device(disabled, db), (1, 1))
            self.assertEqual(revoke_pinned_stage_device(disabled, db), (0, 0))
            self.assertIsNone(MobileSessionRepository(db).get_by_id('other-fixture-id').revoked_at)
            with self.assertRaises(DomainHTTPException) as ctx:
                service.refresh(MobileRefreshRequest(refresh_token=auth.refresh_token))
            self.assertEqual(ctx.exception.status_code, 401)
