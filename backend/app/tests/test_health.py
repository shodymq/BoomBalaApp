import unittest

from fastapi.testclient import TestClient
from sqlalchemy.exc import SQLAlchemyError

from app.core.database.session import get_db_session
from app.main import app


class HealthEndpointTests(unittest.TestCase):
    def tearDown(self) -> None:
        app.dependency_overrides.clear()

    def test_healthz_requires_database(self) -> None:
        class HealthySession:
            def execute(self, statement):
                return None

        def override_session():
            yield HealthySession()

        app.dependency_overrides[get_db_session] = override_session

        response = TestClient(app).get('/healthz')

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {'status': 'ok'})

    def test_healthz_fails_closed_when_database_is_unavailable(self) -> None:
        class BrokenSession:
            def execute(self, statement):
                raise SQLAlchemyError('connection details must not escape')

        def override_session():
            yield BrokenSession()

        app.dependency_overrides[get_db_session] = override_session

        response = TestClient(app).get('/healthz')

        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()['error']['message'], 'database_unavailable')
