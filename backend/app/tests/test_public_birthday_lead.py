from concurrent.futures import ThreadPoolExecutor
import hashlib
import importlib.util
import hmac
import json
from pathlib import Path
from threading import Lock
import time
import unittest
from unittest import mock
from uuid import uuid4

from fastapi.testclient import TestClient
from redis.exceptions import ConnectionError
from alembic.migration import MigrationContext
from alembic.operations import Operations
from sqlalchemy import create_engine, inspect
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import Settings, get_settings
from app.core.database.session import get_db_session
from app.db.models import Base
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.branch import Branch
from app.main import app
from app.modules.public_leads.router import WebsiteLeadRepository

PATH = '/api/v1/public/leads/birthday'
SECRET = 'test-website-signing-key-' * 2


class PublicBirthdayLeadTests(unittest.TestCase):
    def setUp(self):
        self.engine = create_engine(
            'sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool,
        )
        Base.metadata.create_all(self.engine)
        self.sessions = sessionmaker(bind=self.engine, expire_on_commit=False)

        def db():
            with self.sessions() as session:
                yield session

        self.settings = Settings(
            app_env='test', jwt_secret_key='test-jwt-key-' * 4,
            website_lead_service_secrets={'site': [SECRET]},
            redis_url='redis://unused-in-unit-tests',
        )
        app.dependency_overrides[get_db_session] = db
        app.dependency_overrides[get_settings] = lambda: self.settings
        self.client = TestClient(app)
        with self.sessions() as session:
            session.add(Branch(
                id='branch-test', slug='branch-test', name='Test', city='Test',
                address='Test', short_label='Test', working_hours='10:00-22:00',
                description='Test', phone='+10000000000', whatsapp_phone='+10000000000',
                gallery_image_urls=[], facilities=[], is_active=True,
            ))
            session.commit()
        self.redis_patch = mock.patch('app.modules.public_leads.dependencies.Redis.from_url')
        self.redis = self.redis_patch.start().return_value.__enter__.return_value
        self.nonces = set()
        self.lock = Lock()

        def claim(key, value, *, nx, ex):
            self.assertTrue(nx)
            self.assertEqual(ex, 601)
            with self.lock:
                if key in self.nonces:
                    return False
                self.nonces.add(key)
                return True

        self.redis.set.side_effect = claim
        self.payload = {
            'name': 'Synthetic fixture', 'phone': '+10000000000', 'branchId': 'branch-test',
            'preferredDate': '2099-05-15', 'roomId': 'room-preference',
            'slotId': 'slot-preference', 'source': 'mobile_app',
            'sourcePage': '/birthday', 'utmSource': 'test',
            'consent': True, 'consentDocumentKind': 'personal_data_consent',
            'consentDocumentVersion': 3, 'consentMethod': 'web_checkbox',
        }

    def tearDown(self):
        self.redis_patch.stop()
        app.dependency_overrides.clear()
        self.engine.dispose()

    def headers(self, body, *, timestamp=None, nonce=None, secret=SECRET, method='POST', path=PATH):
        timestamp = str(int(time.time()) if timestamp is None else timestamp)
        nonce = nonce or uuid4().hex
        message = '\n'.join((method, path, timestamp, nonce, hashlib.sha256(body).hexdigest()))
        return {
            'Content-Type': 'application/json', 'X-Service-Id': 'site',
            'X-Request-Timestamp': timestamp, 'X-Request-Nonce': nonce,
            'X-Request-Signature': hmac.new(secret.encode(), message.encode(), hashlib.sha256).hexdigest(),
            'Idempotency-Key': 'test-idempotency-key',
        }

    def post(self, payload=None):
        body = json.dumps(self.payload if payload is None else payload).encode()
        return self.client.post(PATH, content=body, headers=self.headers(body))

    def test_lead_is_persisted_in_existing_birthday_storage(self):
        response = self.post()
        self.assertEqual(response.status_code, 201, response.text)
        self.assertIn('X-Request-ID', response.headers)
        lead_id = response.json()['requestId']
        with self.sessions() as session:
            lead = session.get(BirthdayRequest, lead_id)
            self.assertEqual(lead.source, 'website')
            self.assertIsNone(lead.mobile_user_id)
            self.assertEqual(lead.source_page, '/birthday')
            self.assertEqual(lead.utm_source, 'test')
            self.assertEqual(lead.preferred_room_id, 'room-preference')
            self.assertEqual(lead.preferred_slot_id, 'slot-preference')
            self.assertEqual(lead.consent_document_version, 3)
            self.assertIsNotNone(lead.consent_at)
        repeated = self.post()
        self.assertEqual(repeated.status_code, 201)
        self.assertEqual(repeated.json()['requestId'], lead_id)

    def test_authentication_rejects_missing_headers_unknown_service_and_tampering(self):
        body = json.dumps(self.payload).encode()
        self.assertEqual(self.client.post(PATH, content=body).status_code, 401)
        for changes in (
            {'X-Service-Id': 'other'}, {'X-Request-Signature': '0' * 64},
            {'X-Request-Timestamp': 'invalid'}, {'X-Request-Nonce': 'short'},
        ):
            with self.subTest(changes=changes):
                headers = {**self.headers(body), **changes}
                self.assertEqual(self.client.post(PATH, content=body, headers=headers).status_code, 401)
        self.assertEqual(self.client.post(PATH, content=body + b' ', headers=self.headers(body)).status_code, 401)
        self.redis.set.assert_not_called()

    def test_signature_binds_method_path_and_timestamp_window(self):
        body = json.dumps(self.payload).encode()
        now = int(time.time())
        for kwargs in (
            {'method': 'GET'}, {'path': '/other'},
            {'timestamp': now - 301}, {'timestamp': now + 301},
        ):
            with self.subTest(kwargs=kwargs), mock.patch(
                'app.modules.public_leads.dependencies.time', return_value=now,
            ):
                response = self.client.post(PATH, content=body, headers=self.headers(body, **kwargs))
                self.assertEqual(response.status_code, 401)
        self.redis.set.assert_not_called()

    def test_nonce_is_single_use_including_concurrent_requests(self):
        # Invalid consent prevents DB writes while exercising the actual auth dependency.
        body = json.dumps({**self.payload, 'consent': False}).encode()
        headers = self.headers(body)
        with ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(
                lambda _: self.client.post(PATH, content=body, headers=headers).status_code, range(2),
            ))
        self.assertEqual(sorted(results), [401, 422])
        self.assertEqual(self.client.post(PATH, content=body, headers=headers).status_code, 401)

    def test_configuration_and_redis_failure_are_fail_closed(self):
        for field, value in (
            ('website_lead_service_secrets', {}),
            ('website_lead_service_secrets', {'site': ['short']}), ('redis_url', None),
        ):
            original = getattr(self.settings, field)
            setattr(self.settings, field, value)
            self.assertEqual(self.post().status_code, 503)
            setattr(self.settings, field, original)
        self.redis.set.side_effect = ConnectionError('unavailable')
        self.assertEqual(self.post().status_code, 503)
        with self.sessions() as session:
            self.assertEqual(session.query(BirthdayRequest).count(), 0)

    def test_rotation_overlap_accepts_previous_key(self):
        self.settings.website_lead_service_secrets = {'site': ['new-test-key-' * 4, SECRET]}
        self.assertEqual(self.post().status_code, 201)

    def test_consent_and_anonymous_fields_are_validated(self):
        for changes in (
            {'consent': False}, {'consent': 'true'}, {'consentDocumentKind': None},
            {'consentDocumentVersion': None}, {'consentMethod': None},
            {'childId': 'unverified-child'}, {'children': 2},
            {'sourceCampaignId': 'unverified'}, {'birthdayCycleId': 'unverified'},
            {'conversationId': 'unverified'}, {'idempotencyKey': 'body-key-ignored'},
            {'mobileUserId': 'unverified'}, {'guestCount': True}, {'guestCount': '2'},
            {'guestCount': 2.0}, {'consentDocumentVersion': True},
            {'consentDocumentVersion': '3'}, {'name': '  '},
            {'branchId': ' '}, {'consentDocumentKind': ' '},
            {'preferredDate': 4082400000}, {'phone': '----------'},
        ):
            with self.subTest(changes=changes):
                response = self.post({**self.payload, **changes})
                self.assertEqual(response.status_code, 422, response.text)
                self.assertIn('error', response.json())
        with self.sessions() as session:
            self.assertEqual(session.query(BirthdayRequest).count(), 0)

    def test_idempotency_header_is_required(self):
        body = json.dumps(self.payload).encode()
        headers = self.headers(body)
        del headers['Idempotency-Key']
        self.assertEqual(self.client.post(PATH, content=body, headers=headers).status_code, 422)

    def test_changed_input_conflicts_without_altering_original(self):
        first = self.post()
        for changes in ({'comment': 'Synthetic change'}, {'guestCount': 4}, {'utmSource': 'other'}):
            response = self.post({**self.payload, **changes})
            self.assertEqual(response.status_code, 409, response.text)
            self.assertEqual(response.json()['error']['code'], 'idempotency_conflict')
        with self.sessions() as session:
            self.assertEqual(session.query(BirthdayRequest).count(), 1)
            lead = session.get(BirthdayRequest, first.json()['requestId'])
            self.assertIsNone(lead.notes)
            self.assertEqual(len(lead.website_input_fingerprint), 64)
            self.assertNotIn('test-idempotency-key', lead.idempotency_key)

    def test_canonical_replay_and_service_scoping(self):
        first = self.post()
        response = self.post({**dict(reversed(list(self.payload.items()))), 'comment': None, 'source': 'website'})
        self.assertEqual(response.status_code, 201, response.text)
        self.assertEqual(response.json(), first.json())
        self.settings.website_lead_service_secrets['other-site'] = [SECRET]
        body = json.dumps(self.payload).encode()
        headers = {**self.headers(body), 'X-Service-Id': 'other-site'}
        other = self.client.post(PATH, content=body, headers=headers)
        self.assertEqual(other.status_code, 201, other.text)
        self.assertNotEqual(other.json()['requestId'], first.json()['requestId'])

    def test_invalid_idempotency_headers(self):
        body = json.dumps(self.payload).encode()
        for value in ('short', ' ' * 8, 'a' * 129, 'invalid key'):
            headers = {**self.headers(body), 'Idempotency-Key': value}
            self.assertEqual(self.client.post(PATH, content=body, headers=headers).status_code, 422)

    def test_payload_and_credentials_are_absent_from_logs_and_errors(self):
        with self.assertLogs(level='INFO') as logs:
            response = self.post({**self.payload, 'phone': 'SYNTHETIC_PRIVATE_MARKER'})
        self.assertEqual(response.status_code, 422)
        output = '\n'.join(logs.output) + response.text
        for value in ('SYNTHETIC_PRIVATE_MARKER', self.payload['name'], SECRET):
            self.assertNotIn(value, output)

    def test_unique_constraint_race_recovery_checks_winning_fingerprint(self):
        original_create = WebsiteLeadRepository.create_birthday_lead
        for different_body in (False, True):
            with self.subTest(different_body=different_body):
                with self.sessions() as session:
                    session.query(BirthdayRequest).delete()
                    session.commit()

                def competing_insert(repository, payload):
                    # A committed winner is visible when LeadService rolls back
                    # the losing insert and re-reads by the unique scoped key.
                    if different_body:
                        repository.fingerprint = '0' * 64
                    original_create(repository, payload)
                    raise IntegrityError('synthetic unique violation', {}, Exception())

                with mock.patch.object(WebsiteLeadRepository, 'create_birthday_lead', competing_insert):
                    response = self.post()
                self.assertEqual(response.status_code, 409 if different_body else 201, response.text)
                with self.sessions() as session:
                    self.assertEqual(session.query(BirthdayRequest).count(), 1)

    def test_fingerprint_migration_upgrade_and_downgrade(self):
        migration_path = Path(__file__).resolve().parents[2] / 'alembic/versions/20261031_0062_website_lead_fingerprint.py'
        spec = importlib.util.spec_from_file_location('website_fingerprint_migration', migration_path)
        migration = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(migration)
        engine = create_engine('sqlite://')
        try:
            with engine.begin() as connection:
                connection.exec_driver_sql('CREATE TABLE birthday_requests (id VARCHAR(32) PRIMARY KEY)')
                connection.exec_driver_sql("INSERT INTO birthday_requests (id) VALUES ('synthetic-existing')")
                with mock.patch.object(migration, 'op', Operations(MigrationContext.configure(connection))):
                    migration.upgrade()
                    columns = {column['name'] for column in inspect(connection).get_columns('birthday_requests')}
                    self.assertIn('website_input_fingerprint', columns)
                    self.assertIsNone(connection.exec_driver_sql('SELECT website_input_fingerprint FROM birthday_requests').scalar())
                    migration.downgrade()
                    columns = {column['name'] for column in inspect(connection).get_columns('birthday_requests')}
                    self.assertNotIn('website_input_fingerprint', columns)
        finally:
            engine.dispose()
