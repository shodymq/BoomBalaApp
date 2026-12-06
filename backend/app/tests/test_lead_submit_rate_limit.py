import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import get_settings
from app.core.database.session import get_db_session
from app.core.rate_limit.service import reset_rate_limit_state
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


if __name__ == '__main__':
    unittest.main()
