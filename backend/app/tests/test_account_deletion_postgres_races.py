"""Real-Postgres checks: the user-row lock really serialises erasure against
creators (SQLite ignores SELECT ... FOR UPDATE, so this cannot be unit-tested
there). Skipped unless ACCOUNT_DELETION_POSTGRES_URL is set."""

from __future__ import annotations

import os
import threading
import time
import unittest
from datetime import date

from sqlalchemy import create_engine, select
from sqlalchemy.orm import sessionmaker

URL = os.environ.get('ACCOUNT_DELETION_POSTGRES_URL')


@unittest.skipUnless(URL, 'ACCOUNT_DELETION_POSTGRES_URL not set')
class PostgresRaceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        import subprocess
        import sys
        from pathlib import Path

        from sqlalchemy import text

        cls.engine = create_engine(URL)
        with cls.engine.begin() as conn:
            conn.execute(text('DROP SCHEMA public CASCADE'))
            conn.execute(text('CREATE SCHEMA public'))
        # Real migrations (also proves the 0063 migration applies on Postgres).
        backend = Path(__file__).resolve().parents[2]
        subprocess.run(
            [sys.executable, '-m', 'alembic', 'upgrade', 'head'],
            cwd=backend, env={**os.environ, 'DATABASE_URL': URL}, check=True,
        )
        cls.Session = sessionmaker(bind=cls.engine, expire_on_commit=False, autoflush=False)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.engine.dispose()

    def _user(self):
        from app.db.models.mobile_user import MobileUser

        with self.Session() as s:
            u = MobileUser(email=f'{time.time_ns()}@x.kz', first_name='A', is_active=True)
            s.add(u)
            s.commit()
            return u.id

    def test_creator_waiting_on_the_lock_is_refused_after_erasure_commits(self) -> None:
        from app.core.exceptions.http import DomainHTTPException
        from app.db.models.mobile_child import MobileChild
        from app.db.models.mobile_user import MobileUser

        uid = self._user()
        eraser = self.Session()
        # The eraser takes the lock exactly as AccountDeletionService._lock does.
        eraser.execute(select(MobileUser).where(MobileUser.id == uid).with_for_update())
        result: dict = {}

        def creator() -> None:
            with self.Session() as s:
                s.add(MobileChild(user_id=uid, name='Late', birth_date=date(2020, 1, 1), gender='male'))
                t0 = time.time()
                try:
                    s.commit()
                    result['outcome'] = 'inserted'
                except DomainHTTPException as exc:
                    result['outcome'] = exc.code
                result['waited'] = time.time() - t0

        t = threading.Thread(target=creator)
        t.start()
        time.sleep(1.0)  # creator must be blocked on the row lock meanwhile
        self.assertTrue(t.is_alive(), 'creator was not blocked by the erasure lock')
        user = eraser.get(MobileUser, uid)
        from datetime import UTC, datetime

        user.is_active = False
        user.deleted_at = datetime.now(UTC)
        eraser.commit()  # erasure commits -> lock released
        t.join(timeout=10)
        self.assertEqual(result['outcome'], 'account_unavailable')
        self.assertGreaterEqual(result['waited'], 0.9)
        with self.Session() as s:
            self.assertEqual(s.scalars(select(MobileChild).where(MobileChild.user_id == uid)).all(), [])
        eraser.close()

    def test_creator_committing_first_is_seen_by_the_blocker_check(self) -> None:
        from app.db.models.mobile_child import MobileChild

        uid = self._user()
        with self.Session() as s:
            s.add(MobileChild(user_id=uid, name='Early', birth_date=date(2020, 1, 1), gender='male'))
            s.commit()
        with self.Session() as s:
            self.assertEqual(len(s.scalars(select(MobileChild).where(MobileChild.user_id == uid)).all()), 1)

    def test_two_concurrent_deletions_do_not_double_erase(self) -> None:
        from app.db.models.mobile_user import MobileUser
        from app.modules.mobile_account_deletion.clerk_deleter import IdentityDeletionResult
        from app.modules.mobile_account_deletion.service import AccountDeletionService

        uid = self._user()
        calls: list[str] = []

        class Deleter:
            def delete(self, cid):
                calls.append(cid)
                return IdentityDeletionResult(deleted=True)

        with self.Session() as s:
            s.get(MobileUser, uid).clerk_user_id = 'clerk_x'
            s.commit()

        class Profile:
            def delete_avatar(self, user):
                return None

        outcomes: list[str] = []

        def run() -> None:
            with self.Session() as s:
                svc = AccountDeletionService(session=s, profile_service=Profile(), verifier=None,
                                             clerk_deleter=Deleter())
                outcomes.append(svc.request_deletion(s.get(MobileUser, uid), channel='app').status)

        threads = [threading.Thread(target=run) for _ in range(2)]
        [t.start() for t in threads]
        [t.join(timeout=15) for t in threads]
        self.assertEqual(outcomes, ['deleted', 'deleted'])
        self.assertEqual(calls, ['clerk_x'])  # Clerk was called once, not twice

    def test_full_erasure_against_real_foreign_keys(self) -> None:
        from app.db.models.birthday_request import BirthdayRequest
        from app.db.models.branch import Branch
        from app.db.models.contact_lead import ContactLead
        from app.db.models.mobile_child import MobileChild
        from app.db.models.mobile_user import MobileUser
        from app.db.models.visit import Visit
        from app.modules.mobile_account_deletion.clerk_deleter import IdentityDeletionResult
        from app.modules.mobile_account_deletion.service import AccountDeletionService

        uid = self._user()
        with self.Session() as s:
            b = Branch(slug=f'b{time.time_ns()}', name='B', city='C', address='A', short_label='B',
                       working_hours='9', description='d', phone='+7', whatsapp_phone='+7')
            s.add(b)
            s.flush()
            kept = MobileChild(user_id=uid, name='Miras', birth_date=date(2019, 5, 5), gender='male')
            s.add_all([kept, MobileChild(user_id=uid, name='Free', birth_date=date(2019, 1, 1), gender='male')])
            s.flush()
            s.add(Visit(mobile_user_id=uid, branch_id=b.id, child_id=kept.id, status='completed'))
            s.add(ContactLead(mobile_user_id=uid, customer_name='N', phone='+7', email='e@x.kz',
                              message='m', source='mobile', status='new'))
            s.add(BirthdayRequest(mobile_user_id=uid, branch_id=b.id, customer_name='N', phone='+7',
                                  child_name='C', status='completed', contact_method='phone',
                                  source='mobile', paid_amount_tenge=5000))
            from app.db.models.push_campaign import PushCampaign
            from app.db.models.push_campaign_delivery import PushCampaignDelivery

            camp = PushCampaign(internal_name='n', title='t', body='b', audience_type='all_users', destination='home')
            s.add(camp)
            s.flush()
            s.add(PushCampaignDelivery(campaign_id=camp.id, mobile_user_id=uid, token_snapshot='fcm-secret-token',
                                       status='sent', last_error_message='x'))
            s.commit()

        class Deleter:
            def delete(self, cid):
                return IdentityDeletionResult(deleted=True)

        class Profile:
            def delete_avatar(self, user):
                return None

        with self.Session() as s:
            out = AccountDeletionService(session=s, profile_service=Profile(), verifier=None,
                                         clerk_deleter=Deleter()).request_deletion(
                s.get(MobileUser, uid), channel='app')
        self.assertEqual(out.status, 'deleted')
        with self.Session() as s:
            u = s.get(MobileUser, uid)
            self.assertIsNotNone(u.deleted_at)
            self.assertIsNone(u.first_name)
            self.assertEqual([c.name for c in s.scalars(select(MobileChild).where(MobileChild.user_id == uid))],
                             ['[deleted]'])
            lead = s.scalars(select(BirthdayRequest).where(BirthdayRequest.mobile_user_id == uid)).one()
            self.assertEqual((lead.customer_name, lead.paid_amount_tenge), ('[deleted]', 5000))
            self.assertEqual(len(s.scalars(select(Visit).where(Visit.mobile_user_id == uid)).all()), 1)
            from app.db.models.push_campaign_delivery import PushCampaignDelivery

            d = s.scalars(select(PushCampaignDelivery).where(PushCampaignDelivery.mobile_user_id == uid)).one()
            self.assertEqual((d.token_snapshot, d.status, d.last_error_message), ('[deleted]', 'sent', None))


if __name__ == '__main__':
    unittest.main()


@unittest.skipUnless(URL, 'ACCOUNT_DELETION_POSTGRES_URL not set')
class PostgresUpdateRaceTests(PostgresRaceTests):
    """Writers of the account row (profile PATCH, avatar upload) versus erasure."""

    def _erase_in(self, eraser, uid):
        from datetime import UTC, datetime

        from app.db.models.mobile_user import MobileUser

        user = eraser.get(MobileUser, uid)
        user.first_name = None
        user.email = None
        user.is_active = False
        user.deleted_at = datetime.now(UTC)
        eraser.commit()

    def test_stale_profile_update_cannot_restore_pii_after_erasure(self) -> None:
        from app.core.exceptions.http import DomainHTTPException
        from app.db.models.mobile_user import MobileUser
        from app.db.repositories.mobile_user_repository import MobileUserRepository

        uid = self._user()
        writer = self.Session()
        stale = writer.get(MobileUser, uid)  # authenticated BEFORE the erasure
        with self.Session() as e:
            self._erase_in(e, uid)
        with self.assertRaises(DomainHTTPException) as ctx:
            MobileUserRepository(writer).update(stale, first_name='Restored', email='back@x.kz')
        self.assertEqual(ctx.exception.code, 'account_unavailable')
        writer.rollback()
        writer.close()
        with self.Session() as s:
            u = s.get(MobileUser, uid)
            self.assertIsNone(u.first_name)
            self.assertIsNone(u.email)

    def test_profile_update_waiting_on_the_lock_is_refused_after_erasure(self) -> None:
        from app.core.exceptions.http import DomainHTTPException
        from app.db.models.mobile_user import MobileUser
        from app.db.repositories.mobile_user_repository import MobileUserRepository

        uid = self._user()
        eraser = self.Session()
        eraser.execute(select(MobileUser).where(MobileUser.id == uid).with_for_update())
        result: dict = {}

        def writer() -> None:
            with self.Session() as s:
                u = s.get(MobileUser, uid)
                try:
                    MobileUserRepository(s).update(u, first_name='Late')
                    result['outcome'] = 'written'
                except DomainHTTPException as exc:
                    result['outcome'] = exc.code

        t = threading.Thread(target=writer)
        t.start()
        time.sleep(1.0)
        self.assertTrue(t.is_alive(), 'profile write was not blocked by the erasure lock')
        self._erase_in(eraser, uid)
        t.join(timeout=10)
        self.assertEqual(result['outcome'], 'account_unavailable')
        with self.Session() as s:
            self.assertIsNone(s.get(MobileUser, uid).first_name)
        eraser.close()

    def test_clearing_values_on_an_erased_row_is_still_allowed(self) -> None:
        from app.db.models.mobile_user import MobileUser
        from app.db.repositories.mobile_user_repository import MobileUserRepository

        uid = self._user()
        with self.Session() as s:
            s.get(MobileUser, uid).avatar_url = 'http://x/avatars/a.png'
            s.commit()
        with self.Session() as e:
            self._erase_in(e, uid)
        with self.Session() as s:  # avatar/Clerk retries only ever clear
            MobileUserRepository(s).update(s.get(MobileUser, uid), avatar_url=None, clerk_user_id=None)
            self.assertIsNone(s.get(MobileUser, uid).avatar_url)

    def test_avatar_upload_after_erasure_is_refused_and_leaves_no_file(self) -> None:
        from unittest.mock import MagicMock

        from app.core.config.settings import get_settings
        from app.core.exceptions.http import DomainHTTPException
        from app.db.models.mobile_user import MobileUser
        from app.db.repositories.mobile_user_repository import MobileUserRepository
        from app.modules.mobile_profile.service import MobileProfileService

        uid = self._user()
        writer = self.Session()
        stale = writer.get(MobileUser, uid)
        with self.Session() as e:
            self._erase_in(e, uid)
        storage = MagicMock()
        storage.save.return_value = MagicMock(url='http://x/avatars/new.png')
        svc = MobileProfileService(
            user_repository=MobileUserRepository(writer), request_history_repository=MagicMock(),
            storage=storage, settings=get_settings(),
        )
        with self.assertRaises(DomainHTTPException):
            svc.upload_avatar(stale, 'image/png', b'\x89PNG\r\n\x1a\n' + b'0' * 64)
        storage.delete.assert_called_once()  # the just-written file is removed
        with self.Session() as s:
            self.assertIsNone(s.get(MobileUser, uid).avatar_url)
        writer.close()


@unittest.skipUnless(URL, 'ACCOUNT_DELETION_POSTGRES_URL not set')
class PostgresPublicEndpointTests(PostgresRaceTests):
    """The public form under concurrent load: the limiter must be atomic."""

    def test_concurrent_requests_from_one_ip_store_exactly_the_limit(self) -> None:
        from fastapi.testclient import TestClient

        from app.core.database.session import get_db_session
        from app.core.rate_limit.service import reset_rate_limit_state
        from app.db.models.account_deletion_request import AccountDeletionRequest
        from app.main import app

        reset_rate_limit_state()

        def override():
            with self.Session() as s:
                yield s

        app.dependency_overrides[get_db_session] = override
        try:
            with self.Session() as s:
                s.query(AccountDeletionRequest).delete()
                s.commit()
            codes: list[int] = []
            lock = threading.Lock()
            client = TestClient(app)

            def post(i: int) -> None:
                r = client.post('/api/v1/public/account-deletion-requests', json={'contact': f'p{i}@example.com'})
                with lock:
                    codes.append(r.status_code)

            threads = [threading.Thread(target=post, args=(i,)) for i in range(30)]
            [t.start() for t in threads]
            [t.join(timeout=30) for t in threads]
            self.assertEqual(sorted(codes), [201] * 10 + [429] * 20)  # default: 10 per IP
            with self.Session() as s:
                self.assertEqual(len(s.scalars(select(AccountDeletionRequest)).all()), 10)
        finally:
            app.dependency_overrides.pop(get_db_session, None)
            reset_rate_limit_state()
