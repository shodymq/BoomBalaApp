"""The server, not the app, decides whether mobile requests are accepted.

MOBILE_REQUEST_FORMS_ENABLED in the app only hides the form; anyone can call the
API directly. MOBILE_LEAD_INTAKE_ENABLED is the control, and in staging and
production it is off until it is set explicitly (after the CRM receiver is
accepted). Website and WhatsApp sources share the router and stay unaffected.
"""

from datetime import date
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.time.business_time import business_today
from app.core.config.settings import Settings, get_settings
from app.core.database.session import get_db_session
from app.db.models import Base
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.branch import Branch
from app.db.models.contact_lead import ContactLead
from app.main import app


class MobileLeadIntakeDefaultTests(unittest.TestCase):
    def _settings(self, **values) -> Settings:
        return Settings(_env_file=None, **values)

    def test_unset_is_on_only_in_development_and_test(self) -> None:
        self.assertTrue(self._settings(app_env='development').mobile_lead_intake_is_enabled)
        self.assertTrue(self._settings(app_env='test').mobile_lead_intake_is_enabled)
        self.assertFalse(self._settings(app_env='staging').mobile_lead_intake_is_enabled)
        self.assertFalse(self._settings(app_env='production').mobile_lead_intake_is_enabled)

    def test_explicit_value_wins(self) -> None:
        self.assertTrue(
            self._settings(app_env='production', mobile_lead_intake_enabled=True).mobile_lead_intake_is_enabled
        )
        self.assertFalse(
            self._settings(app_env='development', mobile_lead_intake_enabled=False).mobile_lead_intake_is_enabled
        )


class MobileLeadIntakeGateEndpointTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(
            'sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool
        )
        cls.SessionLocal = sessionmaker(
            bind=cls.engine, autoflush=False, autocommit=False, expire_on_commit=False, class_=Session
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
        with self.SessionLocal() as session:
            session.query(BirthdayRequest).delete()
            session.query(ContactLead).delete()
            session.query(Branch).delete()
            session.add(
                Branch(
                    id='branch-main', slug='branch-main', name='Boom Bala Main',
                    city='Shymkent', address='Al-Farabi', short_label='Main',
                    working_hours='11:00 - 23:00', description='Main branch',
                    phone='+77070000000', whatsapp_phone='+77070000000',
                    gallery_image_urls=[], facilities=[], display_order=1, is_active=True,
                )
            )
            session.commit()
        settings = get_settings()
        patcher = patch.object(settings, 'mobile_lead_intake_enabled', False)
        patcher.start()
        self.addCleanup(patcher.stop)

    def _count(self, model) -> int:
        with self.SessionLocal() as session:
            return session.scalar(select(func.count()).select_from(model))

    def test_mobile_birthday_request_is_refused_and_not_stored(self) -> None:
        response = self.client.post(
            '/api/v1/mobile/leads/birthday',
            json={
                'name': 'Amina', 'phone': '+77070000000', 'branchId': 'branch-main',
                'preferredDate': str(business_today()),
            },
        )
        self.assertEqual(response.status_code, 503)
        # The birthday route keeps its fixed frontend error shape for every domain error.
        self.assertNotIn('requestId', response.json())
        self.assertEqual(self._count(BirthdayRequest), 0)

    def test_mobile_contact_request_is_refused_and_not_stored(self) -> None:
        response = self.client.post(
            '/api/v1/mobile/leads/contact',
            json={'name': 'Amina', 'phone': '+77070000000', 'message': 'Перезвоните, пожалуйста'},
        )
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()['error']['code'], 'lead_intake_disabled')
        self.assertEqual(self._count(ContactLead), 0)

    def test_website_birthday_request_is_not_affected(self) -> None:
        response = self.client.post(
            '/api/v1/mobile/leads/birthday',
            json={
                'name': 'Amina', 'phone': '+77070000000', 'branchId': 'branch-main',
                'source': 'website', 'consent': True,
                'consentDocumentKind': 'personal_data_consent',
                'consentDocumentVersion': 3, 'consentMethod': 'web_checkbox',
            },
        )
        self.assertEqual(response.status_code, 201, response.text)
        self.assertEqual(self._count(BirthdayRequest), 1)


if __name__ == '__main__':
    unittest.main()
