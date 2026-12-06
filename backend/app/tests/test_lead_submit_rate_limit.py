import os
import threading
import unittest
from unittest.mock import Mock, patch

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import get_settings
from app.core.database.session import get_db_session
from app.core.rate_limit.service import (
    RateLimitService,
    RateLimitUnavailableError,
    reset_rate_limit_state,
)
from app.db.models import Base
from app.main import app


class LeadSubmitRateLimitTests(unittest.TestCase):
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

        app.dependency_overrides[get_db_session] = override_get_db_session
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        app.dependency_overrides.clear()
        Base.metadata.drop_all(cls.engine)

    def setUp(self) -> None:
        reset_rate_limit_state()
        self.addCleanup(reset_rate_limit_state)

    def _contact(self, n: int = 0):
        return self.client.post(
            '/api/v1/mobile/leads/contact',
            json={
                'name': 'Dana',
                'phone': '+77070000002',
                'email': 'dana@example.com',
                'message': f'Нужна консультация {n}.',
            },
        )

    def test_anonymous_contact_submissions_are_limited_per_ip(self) -> None:
        limit = get_settings().lead_submit_limit_per_actor
        for n in range(limit):
            self.assertEqual(self._contact(n).status_code, 201)
        blocked = self._contact(limit)
        self.assertEqual(blocked.status_code, 429)
        self.assertEqual(blocked.json()['error']['code'], 'rate_limited')

    def test_limit_applies_to_birthday_endpoint_too(self) -> None:
        limit = get_settings().lead_submit_limit_per_actor
        for n in range(limit):
            self._contact(n)
        response = self.client.post(
            '/api/v1/mobile/leads/birthday',
            json={
                'name': 'Amina',
                'phone': '+77070000000',
                'branchId': 'branch-main',
                'preferredDate': '2099-05-15',
            },
        )
        # Contact and birthday forms share one per-actor bucket.
        self.assertEqual(response.status_code, 429)

    def _birthday(self, key: str | None = None, headers: dict | None = None):
        body = {
            'name': 'Amina',
            'phone': '+77070000000',
            'branchId': 'branch-main',
            'preferredDate': '2099-05-15',
        }
        if key:
            body['idempotencyKey'] = key
        return self.client.post(
            '/api/v1/mobile/leads/birthday', json=body, headers=headers or {}
        )

    def test_spoofed_forwarded_for_from_untrusted_peer_cannot_dodge_limit(self) -> None:
        # TestClient peer is not a trusted proxy, so XFF must be ignored.
        limit = get_settings().lead_submit_limit_per_actor
        for n in range(limit):
            response = self.client.post(
                '/api/v1/mobile/leads/contact',
                json={'name': 'Dana', 'phone': '+77070000002', 'message': f'm{n}'},
                headers={'X-Forwarded-For': f'203.0.113.{n + 1}'},
            )
            self.assertEqual(response.status_code, 201)
        blocked = self.client.post(
            '/api/v1/mobile/leads/contact',
            json={'name': 'Dana', 'phone': '+77070000002', 'message': 'x'},
            headers={'X-Forwarded-For': '198.51.100.99'},
        )
        self.assertEqual(blocked.status_code, 429)

    def test_trusted_proxy_uses_rightmost_untrusted_client_ip(self) -> None:
        from ipaddress import ip_network

        from app.modules.auth_security.dependencies import resolve_client_ip

        trusted = (ip_network('10.0.0.0/8'),)
        # Client-supplied leftmost value is ignored; the proxy-appended one wins.
        self.assertEqual(
            resolve_client_ip(
                immediate_peer='10.0.0.5',
                forwarded_for='1.2.3.4, 198.51.100.7',
                trusted_proxy_networks=trusted,
            ),
            '198.51.100.7',
        )
        self.assertEqual(
            resolve_client_ip(
                immediate_peer='198.51.100.8',
                forwarded_for='1.2.3.4',
                trusted_proxy_networks=trusted,
            ),
            '198.51.100.8',
        )

    def test_idempotent_replay_is_not_limited_and_creates_no_duplicate(self) -> None:
        # Needs a branch to exist; reuse the seeded fixture path of the birthday tests.
        from app.db.models.branch import Branch

        with self.SessionLocal() as session:
            if session.get(Branch, 'branch-main') is None:
                session.add(
                    Branch(
                        id='branch-main', slug='branch-main', name='Main',
                        city='Shymkent', address='Al-Farabi', short_label='Main',
                        working_hours='11:00 - 23:00', description='Main',
                        phone='+77070000000', whatsapp_phone='+77070000000',
                        hero_image_url=None, gallery_image_urls=[], facilities=[],
                        display_order=1, is_active=True,
                    )
                )
                session.commit()
        first = self._birthday('retry-key-0001')
        self.assertEqual(first.status_code, 201)
        limit = get_settings().lead_submit_limit_per_actor
        for n in range(limit + 3):
            replay = self._birthday('retry-key-0001')
            self.assertEqual(replay.status_code, 201)
            self.assertEqual(replay.json()['requestId'], first.json()['requestId'])
        # Replays have their own bucket: new submissions still have the full quota ...
        self.assertEqual(self._birthday('retry-key-0002').status_code, 201)
        # ... but replays are not an unbounded path.
        replay_limit = get_settings().lead_replay_limit_per_actor
        codes = [self._birthday('retry-key-0001').status_code for _ in range(replay_limit)]
        self.assertIn(429, codes)

    def test_concurrent_consumption_never_exceeds_the_limit(self) -> None:
        # The shared limiter is the concurrency-critical part (Redis uses an atomic
        # Lua script; memory uses a lock). Exercise it directly, free of DB threading.
        from app.core.rate_limit.service import get_rate_limit_service

        limit = get_settings().lead_submit_limit_per_actor
        service = get_rate_limit_service()
        results: list[bool] = []
        lock = threading.Lock()

        def worker() -> None:
            allowed = service.consume(
                'leads:submit:ip:198.51.100.1', limit=limit, window_seconds=3600
            ).allowed
            with lock:
                results.append(allowed)

        threads = [threading.Thread(target=worker) for _ in range(limit + 15)]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual(results.count(True), limit)
        self.assertEqual(results.count(False), 15)

    def test_authenticated_users_have_separate_buckets_from_ip_and_each_other(self) -> None:
        from types import SimpleNamespace

        from app.core.exceptions.http import DomainHTTPException
        from app.modules.leads.router import _enforce_lead_rate_limit

        limit = get_settings().lead_submit_limit_per_actor
        request = SimpleNamespace(client=SimpleNamespace(host='198.51.100.2'), headers={})
        user_a, user_b = SimpleNamespace(id='user-a'), SimpleNamespace(id='user-b')
        for _ in range(limit):
            _enforce_lead_rate_limit(request, user_a)
        with self.assertRaises(DomainHTTPException) as raised:
            _enforce_lead_rate_limit(request, user_a)
        self.assertEqual(raised.exception.status_code, 429)
        # Same IP, other signed-in user and the anonymous bucket are unaffected.
        _enforce_lead_rate_limit(request, user_b)
        _enforce_lead_rate_limit(request, None)

    def test_redis_unavailable_in_production_fails_closed_with_503(self) -> None:
        from app.core.config.settings import Settings
        from redis.exceptions import RedisError

        strict = RateLimitService(
            settings=Settings(app_env='production', redis_url='redis://127.0.0.1:6379/0')
        )
        strict._redis_client = Mock()
        strict._redis_client.eval.side_effect = RedisError('down')
        with patch('app.modules.leads.router.get_rate_limit_service', return_value=strict):
            response = self._contact()
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()['error']['code'], 'rate_limit_unavailable')


@unittest.skipUnless(os.getenv('REDIS_TEST_URL'), 'REDIS_TEST_URL is not configured')
class RealRedisLimiterTests(unittest.TestCase):
    def test_concurrent_consumption_against_real_redis_is_exact(self) -> None:
        from app.core.config.settings import Settings

        service = RateLimitService(
            settings=Settings(app_env='production', redis_url=os.environ['REDIS_TEST_URL'],
                              redis_key_prefix=f'lead-test-{os.getpid()}')
        )
        results: list[bool] = []
        lock = threading.Lock()

        def worker() -> None:
            allowed = service.consume('leads:submit:ip:203.0.113.9', limit=20, window_seconds=60).allowed
            with lock:
                results.append(allowed)

        threads = [threading.Thread(target=worker) for _ in range(50)]
        [t.start() for t in threads]
        [t.join() for t in threads]
        service.clear('leads:submit:ip:203.0.113.9')
        self.assertEqual(results.count(True), 20)
        self.assertEqual(results.count(False), 30)

    def test_real_redis_down_fails_closed_in_production(self) -> None:
        from app.core.config.settings import Settings

        service = RateLimitService(
            settings=Settings(app_env='production', redis_url='redis://127.0.0.1:1/0')
        )
        with self.assertRaises(RateLimitUnavailableError):
            service.consume('leads:submit:ip:203.0.113.10', limit=20, window_seconds=60)


if __name__ == '__main__':
    unittest.main()
