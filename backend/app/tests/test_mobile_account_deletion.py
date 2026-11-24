from __future__ import annotations

import tempfile
import unittest
from datetime import date, timedelta

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import Settings
from app.core.database.session import get_db_session
from app.core.storage.backend import LocalStorageBackend
from app.db.models import Base
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.branch import Branch
from app.db.models.contact_lead import ContactLead
from app.db.models.mobile_child import MobileChild
from app.db.models.mobile_notification_device import MobileNotificationDevice
from app.db.models.mobile_payment import MobilePayment
from app.db.models.mobile_session import MobileSession
from app.db.models.mobile_user import MobileUser
from app.db.models.visit import Visit
from app.main import app
from app.modules.mobile_account_deletion.dependencies import get_account_deletion_service
from app.modules.mobile_account_deletion.service import AccountDeletionService
from app.modules.mobile_auth.clerk_verifier import (
    ClerkTokenVerificationError,
    VerifiedClerkIdentity,
)
from app.modules.mobile_auth.dependencies import get_clerk_session_verifier
from app.modules.mobile_profile.service import MobileProfileService
from app.db.repositories.mobile_request_history_repository import MobileRequestHistoryRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository


class FakeVerifier:
    """Token 'tok-<clerk id>' is valid; 'stale' is not fresh; others invalid."""

    def verify(self, session_token: str, *, max_token_age_seconds: int | None = None):
        if session_token == 'stale':
            raise ClerkTokenVerificationError('Clerk session token is not fresh.')
        if not session_token.startswith('tok-'):
            raise ClerkTokenVerificationError('Invalid Clerk session token.')
        return VerifiedClerkIdentity(
            clerk_user_id=session_token[4:], email='x@example.com', email_verified=True
        )


class FakeDeleter:
    def __init__(self) -> None:
        self.ok = True
        self.calls: list[str] = []

    def delete(self, clerk_user_id: str) -> bool:
        self.calls.append(clerk_user_id)
        return self.ok


class AccountDeletionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(
            'sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool
        )
        cls.SessionLocal = sessionmaker(
            bind=cls.engine, autoflush=False, autocommit=False,
            expire_on_commit=False, class_=Session,
        )
        Base.metadata.create_all(cls.engine)
        cls.tmp = tempfile.TemporaryDirectory()
        cls.settings = Settings(
            app_env='test', storage_backend='local', media_root=cls.tmp.name,
            media_url_prefix='/media', public_base_url='http://testserver',
            ticket_qr_secret='q' * 48,
        )
        cls.storage = LocalStorageBackend(
            media_root=cls.tmp.name, public_base_url='http://testserver',
            media_url_prefix='/media',
        )
        cls.deleter = FakeDeleter()

        def db_override():
            s = cls.SessionLocal()
            try:
                yield s
            finally:
                s.close()

        def service_override():
            s = cls.SessionLocal()
            profile = MobileProfileService(
                user_repository=MobileUserRepository(s),
                request_history_repository=MobileRequestHistoryRepository(s),
                storage=cls.storage, settings=cls.settings,
            )
            return AccountDeletionService(
                session=s, profile_service=profile,
                verifier=FakeVerifier(), clerk_deleter=cls.deleter,
            )

        app.dependency_overrides[get_db_session] = db_override
        app.dependency_overrides[get_clerk_session_verifier] = lambda: FakeVerifier()
        app.dependency_overrides[get_account_deletion_service] = service_override
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        app.dependency_overrides.clear()
        Base.metadata.drop_all(cls.engine)
        cls.tmp.cleanup()

    def setUp(self) -> None:
        self.deleter.ok = True
        self.deleter.calls.clear()
        with self.SessionLocal() as s:
            for model in (Visit, MobilePayment, BirthdayRequest, ContactLead,
                          MobileNotificationDevice, MobileChild, MobileSession,
                          MobileUser, Branch):
                s.query(model).delete()
            s.commit()

    # --- helpers ---------------------------------------------------------
    def _signup(self, email: str, clerk_id: str | None) -> dict:
        r = self.client.post('/api/v1/mobile/auth/register',
                             json={'email': email, 'password': 'pass123456'})
        self.assertEqual(r.status_code, 200, r.text)
        auth = r.json()
        with self.SessionLocal() as s:
            u = s.get(MobileUser, auth['user']['id'])
            u.clerk_user_id = clerk_id
            u.first_name = 'Aigerim'
            u.phone = '+77001112233' if email.startswith('a') else None
            s.commit()
        return auth

    def _h(self, auth: dict) -> dict:
        return {'Authorization': f"Bearer {auth['access_token']}"}

    def _branch(self, s: Session) -> Branch:
        b = Branch(slug='b', name='B', city='C', address='A', short_label='B',
                   working_hours='9-18', description='d', phone='+7', whatsapp_phone='+7')
        s.add(b)
        s.flush()
        return b

    def _delete(self, auth: dict, token: str, confirmation: str = 'DELETE'):
        return self.client.post(
            '/api/v1/mobile/me/account-deletion', headers=self._h(auth),
            json={'clerkSessionToken': token, 'confirmation': confirmation},
        )

    # --- tests -----------------------------------------------------------
    def test_requires_authentication(self) -> None:
        r = self.client.post('/api/v1/mobile/me/account-deletion',
                             json={'clerkSessionToken': 'tok-c1', 'confirmation': 'DELETE'})
        self.assertEqual(r.status_code, 401)

    def test_requires_typed_confirmation(self) -> None:
        auth = self._signup('a1@example.com', 'c1')
        self.assertEqual(self._delete(auth, 'tok-c1', 'yes').status_code, 422)
        self.assertEqual(self.deleter.calls, [])

    def test_reauthentication_must_be_fresh_valid_and_same_identity(self) -> None:
        auth = self._signup('a2@example.com', 'c2')
        for token in ('garbage', 'stale', 'tok-someone-else'):
            r = self._delete(auth, token)
            self.assertEqual(r.status_code, 403, (token, r.text))
            self.assertEqual(r.json()['error']['code'], 'reauthentication_failed')
        self.assertEqual(self.deleter.calls, [])
        # Account untouched and still usable.
        self.assertEqual(self.client.get('/api/v1/mobile/me', headers=self._h(auth)).status_code, 200)

    def test_account_without_clerk_identity_cannot_self_delete(self) -> None:
        auth = self._signup('a3@example.com', None)
        r = self._delete(auth, 'tok-anything')
        self.assertEqual(r.status_code, 409)
        self.assertEqual(r.json()['error']['code'], 'reauthentication_unavailable')

    def test_happy_path_erases_personal_data_and_revokes_everything(self) -> None:
        auth = self._signup('a4@example.com', 'c4')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            b = self._branch(s)
            sess = s.scalars(select(MobileSession).where(MobileSession.mobile_user_id == uid)).first()
            s.add(MobileNotificationDevice(mobile_user_id=uid, mobile_session_id=sess.id,
                                           platform='ios', push_token='secret-push-token'))
            s.add(MobileChild(user_id=uid, name='Alisa', birth_date=date(2020, 1, 1), gender='female'))
            kept = MobileChild(user_id=uid, name='Miras', birth_date=date(2019, 5, 5), gender='male')
            s.add(kept)
            s.flush()
            s.add(Visit(mobile_user_id=uid, branch_id=b.id, child_id=kept.id, status='completed'))
            s.add(BirthdayRequest(mobile_user_id=uid, branch_id=b.id, customer_name='Aigerim K',
                                  phone='+77001112233', child_name='Alisa', child_age=6,
                                  notes='allergy: nuts', status='completed',
                                  paid_amount_tenge=50000, contact_method='phone', source='mobile'))
            s.add(ContactLead(mobile_user_id=uid, customer_name='Aigerim K', phone='+77001112233',
                              email='a4@example.com', message='hello', source='mobile', status='new'))
            s.commit()

        r = self._delete(auth, 'tok-c4')
        self.assertEqual(r.status_code, 200, r.text)
        self.assertEqual(r.json(), {'status': 'deleted', 'identityDeletion': 'completed'})
        self.assertEqual(self.deleter.calls, ['c4'])

        # Every session is dead: access and refresh.
        self.assertEqual(self.client.get('/api/v1/mobile/me', headers=self._h(auth)).status_code, 401)
        rr = self.client.post('/api/v1/mobile/auth/refresh', json={'refresh_token': auth['refresh_token']})
        self.assertEqual(rr.status_code, 401)

        with self.SessionLocal() as s:
            u = s.get(MobileUser, uid)
            self.assertIsNotNone(u.deleted_at)
            self.assertFalse(u.is_active)
            for field in ('phone', 'email', 'first_name', 'last_name', 'avatar_url',
                          'password_hash', 'clerk_user_id', 'privacy_consent_at'):
                self.assertIsNone(getattr(u, field), field)
            self.assertEqual(s.scalars(select(MobileNotificationDevice)).all(), [])
            self.assertTrue(all(x.revoked_at is not None for x in s.scalars(select(MobileSession)).all()))
            children = s.scalars(select(MobileChild)).all()
            self.assertEqual([c.name for c in children], ['[deleted]'])  # unreferenced one deleted
            self.assertEqual(children[0].birth_date, date(1900, 1, 1))
            lead = s.scalars(select(BirthdayRequest)).one()
            self.assertEqual((lead.customer_name, lead.phone), ('[deleted]', '[deleted]'))
            self.assertIsNone(lead.child_name)
            self.assertIsNone(lead.notes)
            self.assertEqual(lead.paid_amount_tenge, 50000)  # financial fact kept
            self.assertEqual(lead.status, 'completed')
            c = s.scalars(select(ContactLead)).one()
            self.assertEqual((c.customer_name, c.phone, c.email, c.message),
                             ('[deleted]', '[deleted]', None, None))
            self.assertEqual(len(s.scalars(select(Visit)).all()), 1)  # visit record kept

    def test_other_users_data_is_untouched(self) -> None:
        a = self._signup('a5@example.com', 'c5')
        b = self._signup('b5@example.com', 'c5b')
        with self.SessionLocal() as s:
            s.add(MobileChild(user_id=b['user']['id'], name='Other', birth_date=date(2018, 1, 1), gender='male'))
            s.commit()
        self.assertEqual(self._delete(a, 'tok-c5').status_code, 200)
        self.assertEqual(self.client.get('/api/v1/mobile/me', headers=self._h(b)).status_code, 200)
        with self.SessionLocal() as s:
            self.assertEqual([c.name for c in s.scalars(select(MobileChild)).all()], ['Other'])

    def test_clerk_failure_leaves_identity_pending_then_finalizes(self) -> None:
        auth = self._signup('a6@example.com', 'c6')
        self.deleter.ok = False
        r = self._delete(auth, 'tok-c6')
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.json()['identityDeletion'], 'pending')
        with self.SessionLocal() as s:
            u = s.get(MobileUser, auth['user']['id'])
            self.assertEqual(u.clerk_user_id, 'c6')  # kept so sign-in stays refused
            self.assertFalse(u.is_active)
            self.assertIsNone(u.email)
        self.deleter.ok = True
        with self.SessionLocal() as s:
            svc = AccountDeletionService(
                session=s,
                profile_service=MobileProfileService(
                    user_repository=MobileUserRepository(s),
                    request_history_repository=MobileRequestHistoryRepository(s),
                    storage=self.storage, settings=self.settings),
                verifier=FakeVerifier(), clerk_deleter=self.deleter)
            self.assertEqual(svc.finalize_pending_identities(), 1)
        with self.SessionLocal() as s:
            self.assertIsNone(s.get(MobileUser, auth['user']['id']).clerk_user_id)

    def test_active_obligations_block_deletion_and_change_nothing(self) -> None:
        auth = self._signup('a7@example.com', 'c7')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            b = self._branch(s)
            s.add(MobilePayment(mobile_user_id=uid, branch_id=b.id, payable_entity_type='t',
                                payable_entity_id='x', local_order_id='o1', idempotency_key='k1',
                                amount_tenge=1000, quantity=1, status='pending'))
            s.add(BirthdayRequest(mobile_user_id=uid, branch_id=b.id, customer_name='N', phone='+7',
                                  status='booked', requested_date=date.today() + timedelta(days=10),
                                  contact_method='phone', source='mobile'))
            s.commit()
        r = self._delete(auth, 'tok-c7')
        self.assertEqual(r.status_code, 409, r.text)
        body = r.json()['error']
        self.assertEqual(body['code'], 'account_deletion_blocked')
        reasons = {d['field'] for d in body['details']}
        self.assertEqual(reasons, {'payment_in_progress', 'confirmed_birthday'})
        self.assertEqual(self.deleter.calls, [])
        self.assertEqual(self.client.get('/api/v1/mobile/me', headers=self._h(auth)).status_code, 200)
        with self.SessionLocal() as s:
            u = s.get(MobileUser, uid)
            self.assertTrue(u.is_active)
            self.assertIsNone(u.deleted_at)

    def test_deleted_clerk_identity_cannot_sign_in_again_while_pending(self) -> None:
        auth = self._signup('a8@example.com', 'c8')
        self.deleter.ok = False
        self.assertEqual(self._delete(auth, 'tok-c8').status_code, 200)
        from app.modules.mobile_auth.clerk_verifier import ClerkSessionVerifier as V

        class _V(FakeVerifier):
            def verify(self, session_token, *, max_token_age_seconds=None):
                return VerifiedClerkIdentity(clerk_user_id='c8', email='a8@example.com',
                                             email_verified=True)

        app.dependency_overrides[get_clerk_session_verifier] = lambda: _V()
        try:
            r = self.client.post('/api/v1/mobile/auth/clerk/exchange',
                                 json={'session_token': 'whatever'})
            self.assertIn(r.status_code, (401, 403), r.text)
        finally:
            app.dependency_overrides[get_clerk_session_verifier] = lambda: FakeVerifier()


if __name__ == '__main__':
    unittest.main()
