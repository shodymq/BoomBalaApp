import os
import unittest
from unittest import mock

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import get_settings
from app.core.database.session import get_db_session
from app.core.rate_limit.service import reset_rate_limit_state
from app.db.models import Base
from app.db.models.birthday_package import BirthdayPackage
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.branch import Branch
from app.main import app


SERVICE_TOKEN = 'w' * 40
PATH = '/api/v1/partner/whatsapp/leads/birthday'


class _FixedClientAddress:
    def __init__(self, wrapped, address: tuple[str, int]) -> None:
        self.wrapped = wrapped
        self.address = address

    async def __call__(self, scope, receive, send):
        if scope['type'] == 'http':
            scope = {**scope, 'client': self.address}
        await self.wrapped(scope, receive, send)


class WhatsAppContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(
            'sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool,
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
        cls.client = TestClient(_FixedClientAddress(app, ('127.0.0.1', 51000)))

    @classmethod
    def tearDownClass(cls) -> None:
        app.dependency_overrides.clear()
        cls.engine.dispose()

    def setUp(self) -> None:
        reset_rate_limit_state()
        with self.SessionLocal() as session:
            session.query(BirthdayRequest).delete()
            session.query(BirthdayPackage).delete()
            session.query(Branch).delete()
            session.add(Branch(
                id='wa-branch', slug='wa-branch', name='WhatsApp branch', city='Almaty',
                address='Test', short_label='WA', working_hours='10:00-22:00',
                description='Test', phone='+77070000000', whatsapp_phone='+77070000000',
                gallery_image_urls=[], facilities=[], is_active=True,
            ))
            session.add(BirthdayPackage(
                id='wa-package', branch_id='wa-branch', slug='wa-package', name='Package',
                price_from=50000, price_label='from', guest_capacity_label='20',
                description='Test', highlights=[], is_featured=False, is_active=True,
                display_order=1,
            ))
            session.commit()
        self.env = mock.patch.dict(os.environ, {'WHATSAPP_SERVICE_TOKEN': SERVICE_TOKEN})
        self.env.start()
        get_settings.cache_clear()

    def tearDown(self) -> None:
        self.env.stop()
        get_settings.cache_clear()

    def _payload(self, key: str = 'wa-idem-000001') -> dict[str, object]:
        return {
            'name': 'Parent',
            'phone': '+77071234567',
            'branchId': 'wa-branch',
            'packageId': 'wa-package',
            'preferredDate': '2099-05-15',
            'guestCount': 12,
            'comment': 'Please call back',
            'idempotencyKey': key,
            'source': 'whatsapp',
            'conversationId': 'conversation-123',
        }

    def _post(self, payload: dict[str, object], token: str | None = SERVICE_TOKEN):
        headers = {'X-WhatsApp-Service-Token': token} if token is not None else {}
        return self.client.post(PATH, json=payload, headers=headers)

    def test_missing_or_invalid_service_auth_is_rejected(self) -> None:
        self.assertEqual(self._post(self._payload(), None).status_code, 401)
        response = self._post(self._payload(), 'x' * 40)
        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.json()['error']['code'], 'whatsapp_service_invalid')

    def test_whatsapp_lead_is_anonymous_idempotent_and_provenanced(self) -> None:
        first = self._post(self._payload())
        second = self._post(self._payload())
        self.assertEqual(first.status_code, 201, first.text)
        self.assertEqual(second.status_code, 201, second.text)
        self.assertEqual(first.json()['requestId'], second.json()['requestId'])
        with self.SessionLocal() as session:
            rows = session.query(BirthdayRequest).all()
            self.assertEqual(len(rows), 1)
            self.assertIsNone(rows[0].mobile_user_id)
            self.assertEqual(rows[0].source, 'whatsapp')
            self.assertEqual(rows[0].contact_method, 'whatsapp')
            self.assertEqual(rows[0].source_conversation_id, 'conversation-123')

    def test_public_mobile_route_cannot_claim_whatsapp_provenance(self) -> None:
        response = self.client.post(
            '/api/v1/mobile/leads/birthday',
            json=self._payload('wa-public-0001'),
        )
        self.assertEqual(response.status_code, 403)
        self.assertEqual(response.json()['message'], 'Validation error')

    def test_source_cannot_be_spoofed_as_website(self) -> None:
        payload = self._payload()
        payload['source'] = 'website'
        response = self._post(payload)
        self.assertEqual(response.status_code, 422)

    def test_rate_limit_is_enforced(self) -> None:
        # RateLimitService rejects when the post-consume count reaches the
        # configured limit, so 2 permits one request and rejects the second.
        with mock.patch.dict(os.environ, {'WHATSAPP_RATE_LIMIT_PER_MINUTE': '2'}):
            get_settings.cache_clear()
            self.assertEqual(self._post(self._payload('wa-limit-0001')).status_code, 201)
            response = self._post(self._payload('wa-limit-0002'))
        self.assertEqual(response.status_code, 429)
        self.assertEqual(response.json()['error']['code'], 'whatsapp_rate_limited')
