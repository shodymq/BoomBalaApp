"""Server-to-server staff token bridge: the CRM authenticates staff; FastAPI issues a short-lived access token.

Fail closed: no configured secret, a wrong secret, an unknown or inactive staff member are all refused. The refresh
token is never returned, and the access token is accepted only while its session row is active.
"""

import os
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest import mock

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import get_settings
from app.core.database.session import get_db_session
from app.core.rate_limit.service import reset_rate_limit_state
from app.core.security.passwords import hash_password
from app.db.models import Base
from app.db.models.admin_session import AdminSession
from app.db.models.admin_user import AdminUser
from app.main import app


SERVICE_TOKEN = 'x' * 40
PATH = '/api/v1/admin/auth/service/staff-access-token'


class _FixedClientAddress:
    """ASGI wrapper that sets the caller address, so the source-address rule can be exercised."""

    def __init__(self, wrapped, address: tuple[str, int]) -> None:
        self.wrapped = wrapped
        self.address = address

    async def __call__(self, scope, receive, send):
        if scope['type'] == 'http':
            scope = {**scope, 'client': self.address}
        await self.wrapped(scope, receive, send)


def _client_from(address: tuple[str, int]) -> TestClient:
    return TestClient(_FixedClientAddress(app, address))


class StaffAccessBridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
        cls.SessionLocal = sessionmaker(bind=cls.engine, autoflush=False, autocommit=False,
                                        expire_on_commit=False, class_=Session)
        Base.metadata.create_all(cls.engine)

        def override_get_db_session():
            session = cls.SessionLocal()
            try:
                yield session
            finally:
                session.close()

        app.dependency_overrides[get_db_session] = override_get_db_session
        cls.client = _client_from(('127.0.0.1', 50000))
        cls.remote_client = _client_from(('203.0.113.9', 50000))

    @classmethod
    def tearDownClass(cls) -> None:
        app.dependency_overrides.clear()
        cls.engine.dispose()

    def setUp(self) -> None:
        reset_rate_limit_state()
        with self.SessionLocal() as session:
            session.query(AdminUser).delete()
            session.add_all([
                AdminUser(id='staff-a', email='manager-a@example.com', full_name='Manager A',
                          password_hash=hash_password('unused-in-bridge-1'), role='sales_manager',
                          branch_id='branch-main', is_active=True),
                AdminUser(id='staff-off', email='former@example.com', full_name='Former',
                          password_hash=hash_password('unused-in-bridge-2'), role='sales_manager',
                          branch_id='branch-main', is_active=False),
            ])
            session.commit()
        self._env = mock.patch.dict(os.environ, {'CRM_SERVICE_TOKEN': SERVICE_TOKEN})
        self._env.start()
        get_settings.cache_clear()

    def tearDown(self) -> None:
        self._env.stop()
        get_settings.cache_clear()

    def _post(self, email: str, token: str | None):
        headers = {'X-CRM-Service-Token': token} if token is not None else {}
        return self.client.post(PATH, json={'email': email, 'requestId': 'req-1'}, headers=headers)

    def test_bridge_is_disabled_when_the_secret_is_missing_or_short(self) -> None:
        with mock.patch.dict(os.environ, {'CRM_SERVICE_TOKEN': 'short'}):
            get_settings.cache_clear()
            response = self._post('manager-a@example.com', 'short')
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()['error']['code'], 'crm_service_unavailable')

    def test_wrong_or_missing_service_token_is_refused(self) -> None:
        self.assertEqual(self._post('manager-a@example.com', 'y' * 40).status_code, 401)
        self.assertEqual(self._post('manager-a@example.com', None).status_code, 401)

    def test_unknown_and_inactive_staff_get_no_token(self) -> None:
        for email in ('nobody@example.com', 'former@example.com'):
            with self.subTest(email=email):
                response = self._post(email, SERVICE_TOKEN)
                self.assertEqual(response.status_code, 403)
                self.assertEqual(response.json()['error']['code'], 'staff_not_linked')

    def test_linked_staff_gets_a_short_lived_access_token_without_refresh(self) -> None:
        response = self._post('manager-a@example.com', SERVICE_TOKEN)
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertNotIn('refresh_token', body)
        self.assertEqual(body['user']['role'], 'sales_manager')
        self.assertEqual(body['user']['branch_id'], 'branch-main')
        current = self.client.get(
            '/api/v1/admin/auth/current-user',
            headers={'Authorization': f"Bearer {body['access_token']}"},
        )
        self.assertEqual(current.status_code, 200)
        self.assertEqual(current.json()['email'], 'manager-a@example.com')

    def test_deactivating_the_staff_member_revokes_the_bridge_for_new_requests(self) -> None:
        with self.SessionLocal() as session:
            session.get(AdminUser, 'staff-a').is_active = False
            session.commit()
        self.assertEqual(self._post('manager-a@example.com', SERVICE_TOKEN).status_code, 403)

    def test_callers_outside_the_allowed_addresses_are_refused(self) -> None:
        response = self.remote_client.post(
            PATH,
            json={'email': 'manager-a@example.com', 'requestId': 'req-2'},
            headers={'X-CRM-Service-Token': SERVICE_TOKEN},
        )
        self.assertEqual(response.status_code, 403)
        self.assertEqual(response.json()['error']['code'], 'bridge_source_forbidden')

    def test_reissue_keeps_in_flight_token_valid_and_reuses_one_live_bridge_session(self) -> None:
        first = self._post('manager-a@example.com', SERVICE_TOKEN).json()['access_token']
        second = self._post('manager-a@example.com', SERVICE_TOKEN).json()['access_token']
        self.assertEqual(
            self.client.get('/api/v1/admin/auth/current-user', headers={'Authorization': f'Bearer {first}'}).status_code,
            200,
            'reissuing a bridge token must not interrupt an in-flight request',
        )
        self.assertEqual(
            self.client.get('/api/v1/admin/auth/current-user', headers={'Authorization': f'Bearer {second}'}).status_code,
            200,
        )
        with self.SessionLocal() as session:
            live = session.query(AdminSession).filter(
                AdminSession.admin_user_id == 'staff-a',
                AdminSession.source == 'crm_bridge',
                AdminSession.revoked_at.is_(None),
            ).count()
        self.assertEqual(live, 1)

    def test_bridge_tokens_are_short_lived(self) -> None:
        response = self._post('manager-a@example.com', SERVICE_TOKEN)
        self.assertLessEqual(response.json()['expires_in_seconds'], 15 * 60)

    def test_concurrent_bridge_issuance_keeps_all_access_tokens_usable(self) -> None:
        def issue(index: int) -> str:
            response = self._post(f'manager-a@example.com', SERVICE_TOKEN)
            self.assertEqual(response.status_code, 200, f'bridge request {index} failed: {response.text}')
            return response.json()['access_token']

        with ThreadPoolExecutor(max_workers=4) as executor:
            tokens = list(executor.map(issue, range(4)))

        for token in tokens:
            with self.subTest(token=token[:8]):
                current = self.client.get(
                    '/api/v1/admin/auth/current-user',
                    headers={'Authorization': f'Bearer {token}'},
                )
                self.assertEqual(current.status_code, 200, current.text)

        with self.SessionLocal() as session:
            live = session.query(AdminSession).filter(
                AdminSession.admin_user_id == 'staff-a',
                AdminSession.source == 'crm_bridge',
                AdminSession.revoked_at.is_(None),
            ).count()
        self.assertEqual(live, 1)

