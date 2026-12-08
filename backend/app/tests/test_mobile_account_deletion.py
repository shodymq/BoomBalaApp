from __future__ import annotations

import tempfile
import unittest
from datetime import UTC, date, datetime, timedelta
from unittest import mock

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import Settings
from app.core.database.session import get_db_session
from app.core.storage.backend import LocalStorageBackend
from app.db.models import Base
from app.db.models.account_deletion_request import AccountDeletionRequest
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.branch import Branch
from app.db.models.contact_lead import ContactLead
from app.db.models.lead_delivery_outbox import LeadDeliveryOutbox
from app.db.models.mobile_child import MobileChild
from app.db.models.mobile_notification_device import MobileNotificationDevice
from app.db.models.mobile_payment import MobilePayment
from app.db.models.mobile_session import MobileSession
from app.db.models.mobile_user import MobileUser
from app.db.models.visit import Visit
from app.main import app
from app.modules.mobile_account_deletion.dependencies import get_account_deletion_service
from app.modules.mobile_account_deletion.clerk_deleter import IdentityDeletionResult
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

    def verify(
        self,
        session_token: str,
        *,
        max_token_age_seconds: int | None = None,
        max_first_factor_age_minutes: int | None = None,
    ):
        if session_token in ('stale', 'old-login'):
            raise ClerkTokenVerificationError('Clerk session token is not fresh.')
        if not session_token.startswith('tok-'):
            raise ClerkTokenVerificationError('Invalid Clerk session token.')
        return VerifiedClerkIdentity(
            clerk_user_id=session_token[4:], email='x@example.com', email_verified=True
        )


class FakeDeleter:
    def __init__(self) -> None:
        self.ok = True
        self.apple = 'not_applicable'
        self.calls: list[str] = []
        self.codes: list[str] = []
        self.revoke_result = 'revoked'
        self.already_revoked: list[bool] = []

    def revoke_with_authorization_code(self, code: str, *, clerk_user_id: str | None = None) -> str:
        self.codes.append(code)
        return self.revoke_result

    def delete(self, clerk_user_id: str, *, apple_already_revoked: bool = False) -> IdentityDeletionResult:
        self.calls.append(clerk_user_id)
        self.already_revoked.append(apple_already_revoked)
        apple = 'revoked' if apple_already_revoked else self.apple
        return IdentityDeletionResult(deleted=self.ok, apple=apple)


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
        from app.core.rate_limit.service import reset_rate_limit_state

        reset_rate_limit_state()
        self.deleter.ok = True
        self.deleter.apple = 'not_applicable'
        self.deleter.calls.clear()
        self.deleter.codes.clear()
        self.deleter.already_revoked.clear()
        self.deleter.revoke_result = 'revoked'
        with self.SessionLocal() as s:
            s.query(AccountDeletionRequest).delete()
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

    def _service(self, s: Session) -> AccountDeletionService:
        return AccountDeletionService(
            session=s,
            profile_service=MobileProfileService(
                user_repository=MobileUserRepository(s),
                request_history_repository=MobileRequestHistoryRepository(s),
                storage=self.storage, settings=self.settings),
            verifier=FakeVerifier(), clerk_deleter=self.deleter, escalation_days=14)

    def _delete(self, auth: dict, token: str, confirmation: str = 'DELETE'):
        return self.client.post(
            '/api/v1/mobile/me/account-deletion', headers=self._h(auth),
            json={'clerkSessionToken': token, 'confirmation': confirmation},
        )

    # --- tests -----------------------------------------------------------
    def test_apple_code_from_reauthentication_is_revoked_server_side(self) -> None:
        auth = self._signup('a90@example.com', 'c90')
        r = self.client.post(
            '/api/v1/mobile/me/account-deletion', headers=self._h(auth),
            json={'clerkSessionToken': 'tok-c90', 'confirmation': 'DELETE',
                  'appleAuthorizationCode': 'apple-code-1'},
        )
        self.assertEqual(r.status_code, 200, r.text)
        self.assertEqual(r.json()['appleRevocation'], 'revoked')
        self.assertEqual(self.deleter.codes, ['apple-code-1'])
        self.assertEqual(self.deleter.already_revoked, [True])
        with self.SessionLocal() as s:
            self.assertIsNotNone(s.get(MobileUser, auth['user']['id']).apple_revoked_at)

    def test_apple_code_is_not_used_before_reauthentication_passes(self) -> None:
        auth = self._signup('a91@example.com', 'c91')
        r = self.client.post(
            '/api/v1/mobile/me/account-deletion', headers=self._h(auth),
            json={'clerkSessionToken': 'stale', 'confirmation': 'DELETE',
                  'appleAuthorizationCode': 'apple-code-2'},
        )
        self.assertEqual(r.status_code, 403)
        self.assertEqual(self.deleter.codes, [])

    def test_failed_apple_revocation_never_blocks_deletion(self) -> None:
        self.deleter.revoke_result = 'failed'
        self.deleter.apple = 'not_confirmed'
        auth = self._signup('a92@example.com', 'c92')
        r = self.client.post(
            '/api/v1/mobile/me/account-deletion', headers=self._h(auth),
            json={'clerkSessionToken': 'tok-c92', 'confirmation': 'DELETE',
                  'appleAuthorizationCode': 'apple-code-3'},
        )
        self.assertEqual(r.status_code, 200, r.text)
        self.assertEqual(r.json()['status'], 'deleted')
        self.assertEqual(r.json()['appleRevocation'], 'not_confirmed')
        self.assertEqual(self.deleter.already_revoked, [False])

    def test_h03_scheduled_deletion_reports_unrevoked_apple_code(self) -> None:
        self.deleter.revoke_result = 'failed'
        auth = self._signup('a93@example.com', 'c93')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            b = self._branch(s)
            s.add(MobilePayment(mobile_user_id=uid, branch_id=b.id, payable_entity_type='t',
                                payable_entity_id='x', local_order_id='o93', idempotency_key='k93',
                                amount_tenge=1000, quantity=1, status='pending'))
            s.commit()
        r = self.client.post(
            '/api/v1/mobile/me/account-deletion', headers=self._h(auth),
            json={'clerkSessionToken': 'tok-c93', 'confirmation': 'DELETE',
                  'appleAuthorizationCode': 'apple-code-93'},
        )
        self.assertEqual(r.status_code, 200, r.text)
        self.assertEqual(r.json()['status'], 'scheduled')
        self.assertEqual(r.json()['appleRevocation'], 'not_confirmed')

    def test_h03_scheduled_deletion_without_apple_code_is_not_applicable(self) -> None:
        auth2 = self._signup('a94@example.com', 'c94')
        with self.SessionLocal() as s:
            b = self._branch(s)
            s.add(MobilePayment(mobile_user_id=auth2['user']['id'], branch_id=b.id, payable_entity_type='t',
                                payable_entity_id='x', local_order_id='o94', idempotency_key='k94',
                                amount_tenge=1000, quantity=1, status='pending'))
            s.commit()
        self.assertEqual(self._delete(auth2, 'tok-c94').json()['appleRevocation'], 'not_applicable')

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
        for token in ('garbage', 'stale', 'old-login', 'tok-someone-else'):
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
            crm_req = BirthdayRequest(mobile_user_id=uid, branch_id=b.id, customer_name='Aigerim K',
                                  phone='+77001112233', child_name='Alisa', child_age=6,
                                  notes='allergy: nuts', status='completed',
                                  paid_amount_tenge=50000, contact_method='phone', source='mobile')
            s.add(crm_req)
            s.add(ContactLead(mobile_user_id=uid, customer_name='Aigerim K', phone='+77001112233',
                              email='a4@example.com', message='hello', source='mobile', status='new'))
            s.flush()
            crm_lead_id = crm_req.id
            s.add(LeadDeliveryOutbox(
                lead_type='birthday', lead_id=crm_lead_id, event='created',
                dedup_key=f'created:birthday:{crm_lead_id}',
                payload={'event': 'created', 'leadType': 'birthday', 'leadId': crm_lead_id,
                         'customerName': 'Aigerim K', 'phone': '+77001112233',
                         'comment': 'allergy: nuts', 'branchId': b.id}))
            s.commit()

        r = self._delete(auth, 'tok-c4')
        self.assertEqual(r.status_code, 200, r.text)
        self.assertEqual(
            r.json(),
            {'status': 'deleted', 'identityDeletion': 'completed',
             'appleRevocation': 'not_applicable', 'blockers': []},
        )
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
            # The queued CRM copy is scrubbed and the CRM is told to erase its own copy.
            created = s.scalars(select(LeadDeliveryOutbox).where(
                LeadDeliveryOutbox.event == 'created', LeadDeliveryOutbox.lead_id == crm_lead_id)).one()
            self.assertIsNone(created.payload['customerName'])
            self.assertIsNone(created.payload['phone'])
            self.assertIsNone(created.payload['comment'])
            self.assertEqual(created.payload['branchId'], b.id)
            redactions = s.scalars(select(LeadDeliveryOutbox).where(LeadDeliveryOutbox.event == 'redacted')).all()
            mine = [x for x in redactions if x.lead_id != 'x' and x.lead_type in ('birthday', 'contact')]
            self.assertIn(f'redacted:birthday:{crm_lead_id}', [x.dedup_key for x in mine])
            self.assertIn('contact', [x.lead_type for x in mine])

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

    def test_active_obligations_schedule_deletion_instead_of_blocking_forever(self) -> None:
        auth = self._signup('a7@example.com', 'c7')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            b = self._branch(s)
            sess = s.scalars(select(MobileSession).where(MobileSession.mobile_user_id == uid)).first()
            s.add(MobileNotificationDevice(mobile_user_id=uid, mobile_session_id=sess.id,
                                           platform='ios', push_token='tok'))
            s.add(MobilePayment(mobile_user_id=uid, branch_id=b.id, payable_entity_type='t',
                                payable_entity_id='x', local_order_id='o1', idempotency_key='k1',
                                amount_tenge=1000, quantity=1, status='pending'))
            booking = BirthdayRequest(mobile_user_id=uid, branch_id=b.id, customer_name='N', phone='+7',
                                      status='booked', requested_date=date.today() + timedelta(days=10),
                                      contact_method='phone', source='mobile')
            s.add(booking)
            s.commit()
        r = self._delete(auth, 'tok-c7')
        self.assertEqual(r.status_code, 200, r.text)
        body = r.json()
        self.assertEqual(body['status'], 'scheduled')
        self.assertEqual(set(body['blockers']), {'payment_in_progress', 'confirmed_birthday'})
        self.assertEqual(self.deleter.calls, [])  # identity untouched while obligations run
        # The customer keeps access to what they paid for ...
        self.assertEqual(self.client.get('/api/v1/mobile/me', headers=self._h(auth)).status_code, 200)
        with self.SessionLocal() as s:
            u = s.get(MobileUser, uid)
            self.assertTrue(u.is_active)
            self.assertIsNone(u.deleted_at)
            self.assertIsNotNone(u.deletion_requested_at)
            self.assertEqual(u.deletion_channel, 'app')
            self.assertEqual(s.scalars(select(MobileNotificationDevice)).all(), [])  # minimised now
        # ... but takes no NEW obligations or personal data.
        r = self.client.post('/api/v1/mobile/me/children', headers=self._h(auth),
                             json={'name': 'New', 'birthDate': '2020-01-01', 'gender': 'female'})
        self.assertEqual(r.status_code, 409, r.text)
        self.assertEqual(r.json()['error']['code'], 'account_deletion_pending')
        # Asking again is idempotent.
        self.assertEqual(self._delete(auth, 'tok-c7').json()['status'], 'scheduled')

        # Not yet: the maintenance job leaves it alone.
        with self.SessionLocal() as s:
            self.assertEqual(self._service(s).run_maintenance().erased_scheduled, 0)
        # Obligations end -> erased automatically.
        with self.SessionLocal() as s:
            s.query(MobilePayment).update({'status': 'failed'})
            s.query(BirthdayRequest).update({'status': 'completed'})
            s.commit()
        with self.SessionLocal() as s:
            self.assertEqual(self._service(s).run_maintenance().erased_scheduled, 1)
        with self.SessionLocal() as s:
            u = s.get(MobileUser, uid)
            self.assertIsNotNone(u.deleted_at)
            self.assertIsNone(u.email)
        self.assertEqual(self.deleter.calls, ['c7'])
        self.assertEqual(self.client.get('/api/v1/mobile/me', headers=self._h(auth)).status_code, 401)

    def test_long_pending_requests_are_escalated_to_staff(self) -> None:
        auth = self._signup('a7b@example.com', 'c7b')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            b = self._branch(s)
            s.add(Visit(mobile_user_id=uid, branch_id=b.id, status='active'))
            s.commit()
        self.assertEqual(self._delete(auth, 'tok-c7b').json()['status'], 'scheduled')
        with self.SessionLocal() as s:
            self.assertEqual(self._service(s).run_maintenance().escalated_user_ids, ())
            s.get(MobileUser, uid).deletion_requested_at = datetime.now(UTC) - timedelta(days=30)
            s.commit()
        with self.SessionLocal() as s:
            self.assertEqual(self._service(s).run_maintenance().escalated_user_ids, (uid,))

    def test_lapsed_pass_and_past_ticket_are_not_obligations(self) -> None:
        auth = self._signup('a7c@example.com', 'c7c')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            from app.db.models.customer_pass import CustomerPass
            now = datetime.now(UTC)
            b = self._branch(s)
            child = MobileChild(user_id=uid, name='K', birth_date=date(2020, 1, 1), gender='male')
            pay = MobilePayment(mobile_user_id=uid, branch_id=b.id, payable_entity_type='t',
                                payable_entity_id='x', local_order_id='o9', idempotency_key='k9',
                                amount_tenge=1, quantity=1, status='paid')
            s.add_all([child, pay])
            s.flush()
            s.add(CustomerPass(mobile_user_id=uid, child_id=child.id, mobile_payment_id=pay.id,
                               pass_plan_id='p', name_snapshot='n', price_tenge_snapshot=1,
                               visit_limit_snapshot=1, validity_days_snapshot=1, daily_limit_snapshot=1,
                               activated_at=now - timedelta(days=40), expires_at=now - timedelta(days=10),
                               remaining_visits=1, status='active'))
            s.commit()
        self.assertEqual(self._delete(auth, 'tok-c7c').json()['status'], 'deleted')

    def test_double_submit_and_retry_after_partial_failure_are_idempotent(self) -> None:
        auth = self._signup('a9@example.com', 'c9')
        uid = auth['user']['id']
        # Step 1 fails midway: nothing may be half-erased (single transaction).
        with self.SessionLocal() as s:
            svc = self._service(s)
            with mock.patch.object(AccountDeletionService, '_scrub_secondary_copies',
                                   side_effect=RuntimeError('boom')):
                with self.assertRaises(RuntimeError):
                    svc.request_deletion(s.get(MobileUser, uid), channel='app')
            s.rollback()
        with self.SessionLocal() as s:
            u = s.get(MobileUser, uid)
            self.assertIsNone(u.deleted_at)
            self.assertEqual(u.first_name, 'Aigerim')
            self.assertEqual(len(s.scalars(select(MobileSession).where(
                MobileSession.mobile_user_id == uid, MobileSession.revoked_at.is_(None))).all()) > 0, True)
        # Step 2: DB erasure commits, Clerk is down -> pending; retried until done.
        self.deleter.ok = False
        self.assertEqual(self._delete(auth, 'tok-c9').json()['identityDeletion'], 'pending')
        self.deleter.ok = True
        with self.SessionLocal() as s:
            svc = self._service(s)
            out1 = svc.request_deletion(s.get(MobileUser, uid), channel='app')
            out2 = svc.request_deletion(s.get(MobileUser, uid), channel='app')
        self.assertEqual((out1.status, out1.identity_deletion), ('deleted', 'completed'))
        self.assertEqual((out2.status, out2.identity_deletion), ('deleted', 'completed'))
        self.assertEqual(self.deleter.calls.count('c9'), 2)  # failed once, succeeded once, not re-sent
        with self.SessionLocal() as s:
            self.assertEqual(s.get(MobileUser, uid).deleted_at is not None, True)

    def test_avatar_pointer_survives_storage_failure_and_is_retried(self) -> None:
        auth = self._signup('a10@example.com', 'c10')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            # Real server-generated shape: avatars/<user_id>/<hex32>.<ext> (F-04).
            s.get(MobileUser, uid).avatar_url = (
                f'http://testserver/media/avatars/{uid}/{"a" * 32}.png'
            )
            s.commit()
        with mock.patch.object(LocalStorageBackend, 'delete', side_effect=OSError('disk')):
            self.assertEqual(self._delete(auth, 'tok-c10').json()['status'], 'deleted')
        with self.SessionLocal() as s:
            u = s.get(MobileUser, uid)
            self.assertIsNotNone(u.deleted_at)
            self.assertIsNotNone(u.avatar_url)  # kept: proves the file is still owed
        with self.SessionLocal() as s:
            self.assertEqual(self._service(s).run_maintenance().avatars_cleaned, 1)
        with self.SessionLocal() as s:
            self.assertIsNone(s.get(MobileUser, uid).avatar_url)

    def test_erased_account_cannot_gain_new_rows_even_with_a_stale_session(self) -> None:
        """Race guard: a creator that authenticated before the erasure cannot
        insert afterwards (it takes the same user-row lock and re-checks)."""
        from app.core.exceptions.http import DomainHTTPException
        auth = self._signup('a11@example.com', 'c11')
        uid = auth['user']['id']
        with self.SessionLocal() as stale:
            stale.get(MobileUser, uid)  # creator's view from before the erasure
            self.assertEqual(self._delete(auth, 'tok-c11').json()['status'], 'deleted')
            stale.add(MobileChild(user_id=uid, name='Late', birth_date=date(2020, 1, 1), gender='male'))
            with self.assertRaises(DomainHTTPException) as ctx:
                stale.flush()
            self.assertEqual(ctx.exception.code, 'account_unavailable')
            stale.rollback()
        with self.SessionLocal() as s:
            self.assertEqual(s.scalars(select(MobileChild).where(MobileChild.user_id == uid)).all(), [])

    def test_secondary_copies_of_personal_data_are_scrubbed(self) -> None:
        from app.db.models.push_campaign_delivery import PushCampaignDelivery
        auth = self._signup('a12@example.com', 'c12')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            from app.db.models.push_campaign import PushCampaign
            b = self._branch(s)
            camp = PushCampaign(title='t', body='b', status='sent', audience_type='all') if False else None
            req = BirthdayRequest(mobile_user_id=uid, branch_id=b.id, customer_name='N', phone='+7',
                                  status='completed', contact_method='phone', source='mobile')
            s.add(req)
            s.commit()
        # Exercise the JSON scrubber directly (shape used by booking audit/command rows).
        scrubbed = AccountDeletionService._scrub_json(
            {'note': 'allergy', 'customerName': 'N', 'priceKzt': 5, 'x': [{'phone': '+7', 'k': 1}]}
        )
        self.assertEqual(scrubbed, {'note': None, 'customerName': None, 'priceKzt': 5,
                                    'x': [{'phone': None, 'k': 1}]})

    def test_public_web_request_is_queued_not_erased_and_does_not_leak_existence(self) -> None:
        auth = self._signup('a13@example.com', 'c13')
        known = self.client.post('/api/v1/public/account-deletion-requests',
                                 json={'contact': 'a13@example.com'})
        unknown = self.client.post('/api/v1/public/account-deletion-requests',
                                   json={'contact': 'nobody@example.com'})
        self.assertEqual((known.status_code, unknown.status_code), (201, 201))
        self.assertEqual(set(known.json()), set(unknown.json()))
        self.assertEqual(known.json()['received'], unknown.json()['received'])
        # Nothing is erased by an unauthenticated request.
        self.assertEqual(self.client.get('/api/v1/mobile/me', headers=self._h(auth)).status_code, 200)
        self.assertEqual(self.deleter.calls, [])
        with self.SessionLocal() as s:
            self.assertEqual(len(s.scalars(select(AccountDeletionRequest)).all()), 2)
        # Per-contact throttle: further submissions are accepted silently, not stored.
        for _ in range(5):
            self.client.post('/api/v1/public/account-deletion-requests',
                             json={'contact': 'a13@example.com'})
        with self.SessionLocal() as s:
            self.assertEqual(len(s.scalars(select(AccountDeletionRequest).where(
                AccountDeletionRequest.contact == 'a13@example.com')).all()), 3)

    def test_paid_order_awaiting_issuance_blocks_erasure(self) -> None:
        auth = self._signup('a15@example.com', 'c15')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            b = self._branch(s)
            s.add(MobilePayment(mobile_user_id=uid, branch_id=b.id, payable_entity_type='t',
                                payable_entity_id='x', local_order_id='o15', idempotency_key='k15',
                                amount_tenge=1000, quantity=1, status='paid',
                                ticket_issuance_required=True))
            s.commit()
        body = self._delete(auth, 'tok-c15').json()
        self.assertEqual((body['status'], body['blockers']), ('scheduled', ['issuance_pending']))
        with self.SessionLocal() as s:
            s.query(MobilePayment).update({'ticket_issuance_required': False})
            s.commit()
        with self.SessionLocal() as s:
            self.assertEqual(self._service(s).run_maintenance().erased_scheduled, 1)

    def test_scheduled_account_cannot_register_or_steal_a_push_token(self) -> None:
        auth = self._signup('a16@example.com', 'c16')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            b = self._branch(s)
            s.add(Visit(mobile_user_id=uid, branch_id=b.id, status='active'))
            s.commit()
        self.assertEqual(self._delete(auth, 'tok-c16').json()['status'], 'scheduled')
        r = self.client.put('/api/v1/mobile/notifications/device', headers=self._h(auth),
                            json={'platform': 'ios', 'pushToken': 'x' * 40, 'appVersion': '1'})
        self.assertIn(r.status_code, (404, 405, 409, 422), r.text)

    def test_maintenance_survives_one_bad_account(self) -> None:
        a = self._signup('a17@example.com', 'c17')
        b = self._signup('b18@example.com', 'c18')
        self.deleter.ok = False
        self._delete(a, 'tok-c17')
        self._delete(b, 'tok-c18')
        calls = []

        def flaky(cid):
            calls.append(cid)
            if cid == 'c17':
                raise RuntimeError('bad key')
            return IdentityDeletionResult(deleted=True)

        self.deleter.delete = flaky  # type: ignore[method-assign]
        try:
            with self.SessionLocal() as s:
                report = self._service(s).run_maintenance()
        finally:
            del self.deleter.delete
        self.assertEqual(sorted(calls), ['c17', 'c18'])
        self.assertEqual(report.identities_finalized, 1)

    def test_public_request_validates_contact(self) -> None:
        for bad in ('x', 'a b', 'no-at-sign.kz', 'a@b', '12'):
            r = self.client.post('/api/v1/public/account-deletion-requests', json={'contact': bad})
            self.assertEqual(r.status_code, 422, bad)
        ok = self.client.post('/api/v1/public/account-deletion-requests',
                              json={'contact': '+7 (777) 123-45-67'})
        self.assertEqual(ok.status_code, 201)
        with self.SessionLocal() as s:
            self.assertEqual(s.scalars(select(AccountDeletionRequest.contact)).first(), '+77771234567')

    def test_public_endpoint_is_limited_per_ip_contact_and_globally(self) -> None:
        url = '/api/v1/public/account-deletion-requests'
        # per contact: 3 stored, the rest get the same receipt but store nothing
        for _ in range(6):
            self.assertEqual(self.client.post(url, json={'contact': 'same@example.com'}).status_code, 201)
        with self.SessionLocal() as s:
            self.assertEqual(len(s.scalars(select(AccountDeletionRequest)).all()), 3)
        # per IP: the 11th request from one client is refused (6 already used)
        codes = [self.client.post(url, json={'contact': f'u{i}@example.com'}).status_code for i in range(8)]
        self.assertEqual(codes, [201, 201, 201, 201, 429, 429, 429, 429])
        with self.SessionLocal() as s:
            self.assertEqual(len(s.scalars(select(AccountDeletionRequest)).all()), 7)

    def test_public_endpoint_global_limit_and_hashed_contact_key(self) -> None:
        from app.core.rate_limit import service as rl

        url = '/api/v1/public/account-deletion-requests'
        from unittest.mock import patch

        from app.core.config.settings import get_settings

        with patch.object(get_settings(), 'account_deletion_public_limit_global', 2):
            codes = [self.client.post(url, json={'contact': f'g{i}@example.com'}).status_code for i in range(4)]
        self.assertEqual(codes, [201, 201, 429, 429])
        # personal contact is never used as a limiter key
        self.assertFalse(any('example.com' in key for key in rl._MEMORY_BUCKETS))

    def test_residual_identifiers_are_scrubbed_but_financial_facts_stay(self) -> None:
        from datetime import UTC, datetime

        from app.db.models.auth_throttle_state import AuthThrottleState
        from app.db.models.mobile_otp_challenge import MobileOtpChallenge

        auth = self._signup('a20@example.com', 'c20')
        uid = auth['user']['id']
        with self.SessionLocal() as s:
            b = self._branch(s)
            u = s.get(MobileUser, uid)
            u.phone = '+77005550000'
            kept = MobileChild(user_id=uid, name='Miras', birth_date=date(2019, 5, 5), gender='female')
            s.add(kept)
            s.flush()
            s.add(Visit(mobile_user_id=uid, branch_id=b.id, child_id=kept.id, status='completed'))
            s.add(BirthdayRequest(mobile_user_id=uid, branch_id=b.id, customer_name='N', phone='+77005550000',
                                  status='completed', contact_method='phone', source='whatsapp',
                                  source_conversation_id='wa-thread-1', source_page='/birthday?x=1',
                                  paid_amount_tenge=7000))
            # OTP row for the phone without an account link, and throttle rows keyed by the identifiers
            s.add(MobileOtpChallenge(phone='+77005550000', code_hash='h', max_attempts=5,
                                     expires_at=datetime.now(UTC)))
            s.add(AuthThrottleState(auth_scope='mobile_email', bucket_type='ip_identifier',
                                    bucket_key='1.2.3.4|a20@example.com', ip_address='1.2.3.4',
                                    identifier='a20@example.com'))
            s.add(AuthThrottleState(auth_scope='mobile_email', bucket_type='ip',
                                    bucket_key='9.9.9.9', ip_address='9.9.9.9', identifier=None))
            s.commit()
        self.assertEqual(self._delete(auth, 'tok-c20').json()['status'], 'deleted')
        with self.SessionLocal() as s:
            self.assertEqual(s.scalars(select(MobileOtpChallenge)).all(), [])
            keys = [t.bucket_key for t in s.scalars(select(AuthThrottleState)).all()]
            self.assertNotIn('1.2.3.4|a20@example.com', keys)
            self.assertIn('9.9.9.9', keys)  # rows without the account's identifier stay
            self.assertEqual(s.scalars(select(MobileChild)).one().gender, 'unspecified')
            req = s.scalars(select(BirthdayRequest)).one()
            self.assertEqual((req.source_conversation_id, req.source_page, req.paid_amount_tenge),
                             (None, None, 7000))

    def test_login_logs_contain_no_email(self) -> None:
        from app.core.logging.privacy import log_ref

        self.assertNotIn('@', log_ref('someone@example.com'))
        self.assertEqual(log_ref('Someone@Example.com '), log_ref('someone@example.com'))
        with self.assertLogs('app.modules.mobile_auth.service', level='INFO') as logs:
            r = self.client.post('/api/v1/mobile/auth/login',
                                 json={'email': 'ghost@example.com', 'password': 'Wrong-pass-1'})
        self.assertGreaterEqual(r.status_code, 400)
        joined = '\n'.join(logs.output)
        self.assertIn('ref:', joined)
        self.assertNotIn('ghost@example.com', joined)

    def test_apple_not_confirmed_is_reported(self) -> None:
        auth = self._signup('a14@example.com', 'c14')
        self.deleter.apple = 'not_confirmed'
        self.assertEqual(self._delete(auth, 'tok-c14').json()['appleRevocation'], 'not_confirmed')

    def test_deleted_clerk_identity_cannot_sign_in_again_while_pending(self) -> None:
        auth = self._signup('a8@example.com', 'c8')
        self.deleter.ok = False
        self.assertEqual(self._delete(auth, 'tok-c8').status_code, 200)
        from app.modules.mobile_auth.clerk_verifier import ClerkSessionVerifier as V

        class _V(FakeVerifier):
            def verify(self, session_token, **_kwargs):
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
