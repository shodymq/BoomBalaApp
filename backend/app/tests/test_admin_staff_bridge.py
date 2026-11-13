"""Server-to-server staff token bridge: the CRM authenticates staff; FastAPI issues a short-lived access token.

Fail closed: no configured secret, a wrong secret, an unknown or inactive staff member are all refused. The refresh
token is never returned, and the access token is accepted only while its session row is active.
"""

import os
import unittest
import base64
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
import hashlib
import hmac
import json
import tempfile
from unittest import mock

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker

from app.core.config.settings import get_settings
from app.core.database.session import get_db_session
from app.core.rate_limit.service import reset_rate_limit_state
from app.core.security.passwords import hash_password
from app.db.models import Base
from app.db.models.admin_session import AdminSession
from app.db.models.admin_user import AdminUser
from app.main import app


SERVICE_TOKEN = 'x' * 40
ASSERTION_SECRET = 'a' * 40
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
        # The concurrency tests must use independent SQLite connections. A
        # StaticPool shares one connection across worker threads and can make
        # SQLAlchemy's result processing fail with sqlite3 API misuse.
        cls.db_file = tempfile.NamedTemporaryFile(prefix='bb-bridge-', suffix='.sqlite3', delete=False)
        cls.db_file.close()
        cls.engine = create_engine(
            f'sqlite:///{cls.db_file.name}',
            connect_args={'check_same_thread': False},
        )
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
        os.unlink(cls.db_file.name)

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
                AdminUser(id='owner-a', email='owner@example.com', full_name='Owner',
                          password_hash=hash_password('unused-in-bridge-3'), role='super_admin',
                          branch_id=None, is_active=True),
            ])
            session.commit()
        self._env = mock.patch.dict(os.environ, {
            'CRM_SERVICE_TOKEN': SERVICE_TOKEN,
            'CRM_STAFF_ASSERTION_SECRET': ASSERTION_SECRET,
        })
        self._env.start()
        get_settings.cache_clear()

    def tearDown(self) -> None:
        self._env.stop()
        get_settings.cache_clear()

    def _post(self, email: str, token: str | None):
        headers = {'X-CRM-Service-Token': token} if token is not None else {}
        if token is not None:
            staff_id = {
                'manager-a@example.com': 'staff-a',
                'former@example.com': 'staff-off',
            }.get(email, 'unknown-staff')
            headers['X-CRM-Staff-Assertion'] = self._assertion(staff_id, email, 'req-1')
        return self.client.post(PATH, json={'email': email, 'requestId': 'req-1'}, headers=headers)

    def _assertion(self, staff_id: str, email: str, request_id: str, platform_role: str = 'manager') -> str:
        now = int(datetime.now(UTC).timestamp())
        payload = {
            'staffId': staff_id,
            'email': email,
            'platformRole': platform_role,
            'requestId': request_id,
            'issuedAt': now,
            'expiresAt': now + 60,
        }
        encoded = base64.urlsafe_b64encode(
            json.dumps(payload, separators=(',', ':'), sort_keys=True).encode('utf-8'),
        ).decode('ascii').rstrip('=')
        signature = hmac.new(ASSERTION_SECRET.encode('utf-8'), encoded.encode('ascii'), hashlib.sha256).hexdigest()
        return f'v1.{encoded}.{signature}'

    def test_bridge_is_disabled_when_the_secret_is_missing_or_short(self) -> None:
        with mock.patch.dict(os.environ, {'CRM_SERVICE_TOKEN': 'short'}):
            get_settings.cache_clear()
            response = self._post('manager-a@example.com', 'short')
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()['error']['code'], 'crm_service_unavailable')

    def test_wrong_or_missing_service_token_is_refused(self) -> None:
        self.assertEqual(self._post('manager-a@example.com', 'y' * 40).status_code, 401)
        self.assertEqual(self._post('manager-a@example.com', None).status_code, 401)

    def test_separate_assertion_secret_is_required(self) -> None:
        with mock.patch.dict(os.environ, {'CRM_STAFF_ASSERTION_SECRET': ''}):
            get_settings.cache_clear()
            self.assertEqual(self._post('manager-a@example.com', SERVICE_TOKEN).status_code, 503)

    def test_tampered_and_expired_assertions_are_refused(self) -> None:
        assertion = self._assertion('platform-id', 'manager-a@example.com', 'req-1')
        headers = {'X-CRM-Service-Token': SERVICE_TOKEN, 'X-CRM-Staff-Assertion': assertion + '0'}
        body = {'email': 'manager-a@example.com', 'requestId': 'req-1'}
        self.assertEqual(self.client.post(PATH, json=body, headers=headers).status_code, 401)
        headers['X-CRM-Staff-Assertion'] = assertion
        with mock.patch('app.modules.admin_auth.service.datetime') as clock:
            clock.now.return_value = datetime.now(UTC) + timedelta(minutes=2)
            self.assertEqual(self.client.post(PATH, json=body, headers=headers).status_code, 401)

    def test_missing_or_mismatched_staff_assertion_is_refused(self) -> None:
        response = self.client.post(
            PATH,
            json={'email': 'manager-a@example.com', 'requestId': 'req-1'},
            headers={'X-CRM-Service-Token': SERVICE_TOKEN},
        )
        self.assertEqual(response.status_code, 401)
        response = self.client.post(
            PATH,
            json={'email': 'manager-a@example.com', 'requestId': 'req-1'},
            headers={
                'X-CRM-Service-Token': SERVICE_TOKEN,
                'X-CRM-Staff-Assertion': self._assertion('staff-a', 'former@example.com', 'req-1'),
            },
        )
        self.assertEqual(response.status_code, 403)
        self.assertEqual(response.json()['error']['code'], 'crm_staff_identity_mismatch')

    def test_bridge_refuses_role_mismatch_and_accepts_matching_owner(self) -> None:
        mismatch = self.client.post(
            PATH,
            json={'email': 'manager-a@example.com', 'requestId': 'req-1'},
            headers={
                'X-CRM-Service-Token': SERVICE_TOKEN,
                'X-CRM-Staff-Assertion': self._assertion('platform-owner', 'manager-a@example.com', 'req-1', 'owner'),
            },
        )
        self.assertEqual(mismatch.status_code, 403)
        self.assertEqual(mismatch.json()['error']['code'], 'crm_staff_role_mismatch')

        owner = self.client.post(
            PATH,
            json={'email': 'owner@example.com', 'requestId': 'req-1'},
            headers={
                'X-CRM-Service-Token': SERVICE_TOKEN,
                'X-CRM-Staff-Assertion': self._assertion('platform-owner', 'owner@example.com', 'req-1', 'owner'),
            },
        )
        self.assertEqual(owner.status_code, 200)
        self.assertEqual(owner.json()['user']['role'], 'super_admin')

    def test_correlation_header_cannot_change_assertion_request_binding(self) -> None:
        response = self.client.post(
            PATH,
            json={'email': 'manager-a@example.com', 'requestId': 'req-1'},
            headers={
                'X-CRM-Service-Token': SERVICE_TOKEN,
                'X-CRM-Staff-Assertion': self._assertion('staff-a', 'manager-a@example.com', 'req-1'),
                'X-Request-ID': 'different-correlation-id',
            },
        )
        self.assertEqual(response.status_code, 200)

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

