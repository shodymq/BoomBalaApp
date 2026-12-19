from __future__ import annotations

from datetime import UTC, date, datetime
import unittest

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.database.session import get_db_session
from app.core.security.passwords import hash_password
from app.db.models import Base
from app.db.models.admin_session import AdminSession
from app.db.models.admin_user import AdminUser
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.branch import Branch
from app.main import app


class BirthdaySalesFunnelV3Tests(unittest.TestCase):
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

        def override_get_db_session():
            session = cls.SessionLocal()
            try:
                yield session
            finally:
                session.close()

        Base.metadata.create_all(cls.engine)
        app.dependency_overrides[get_db_session] = override_get_db_session
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        app.dependency_overrides.clear()
        Base.metadata.drop_all(cls.engine)

    def setUp(self) -> None:
        with self.SessionLocal() as session:
            session.query(AdminSession).delete()
            session.query(BirthdayRequest).delete()
            session.query(AdminUser).delete()
            session.query(Branch).delete()
            session.add(
                Branch(
                    id='branch-main',
                    slug='main',
                    name='Boom Bala Main',
                    city='Almaty',
                    address='Abay 1',
                    short_label='Main',
                    working_hours='10:00-22:00',
                    description='Main',
                    phone='+77070000000',
                    whatsapp_phone='+77070000000',
                    hero_image_url=None,
                    gallery_image_urls=[],
                    facilities=[],
                    display_order=1,
                    is_active=True,
                )
            )
            session.add(
                AdminUser(
                    id='admin-super',
                    email='admin@example.com',
                    full_name='Platform Admin',
                    password_hash=hash_password('StrongPass123!'),
                    role='super_admin',
                    is_active=True,
                )
            )
            session.add(
                BirthdayRequest(
                    id='lead-v3',
                    branch_id='branch-main',
                    customer_name='Amina',
                    phone='+77070000000',
                    child_name_snapshot='Aлина',
                    requested_date=date(2026, 10, 10),
                    guest_count=10,
                    contact_method='phone',
                    source='mobile_app',
                    status='new',
                    created_at=datetime(2026, 9, 8, 8, 0, tzinfo=UTC),
                )
            )
            session.commit()

    def test_status_update_cannot_create_booking_or_change_payment(self) -> None:
        headers = self._auth_headers()

        for status, expected_field in (
            ('contacted', 'contacted_at'),
            ('qualified', 'qualified_at'),
        ):
            response = self.client.patch(
                '/api/v1/admin/leads/lead-v3/status',
                headers=headers,
                json={'status': status},
            )
            self.assertEqual(response.status_code, 200, response.text)
            with self.SessionLocal() as session:
                lead = session.scalar(select(BirthdayRequest).where(BirthdayRequest.id == 'lead-v3'))
                self.assertEqual(lead.status, status)
                self.assertIsNotNone(getattr(lead, expected_field))

        booked = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'booked'},
        )
        self.assertEqual(booked.status_code, 422, booked.text)

        paid = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'paid', 'paidAmountTenge': 180000},
        )
        self.assertEqual(paid.status_code, 422, paid.text)

        cancelled = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'cancelled'},
        )
        self.assertEqual(cancelled.status_code, 422, cancelled.text)

        with self.SessionLocal() as session:
            lead = session.scalar(select(BirthdayRequest).where(BirthdayRequest.id == 'lead-v3'))
            self.assertEqual(lead.status, 'qualified')
            self.assertIsNone(lead.booked_at)
            self.assertIsNone(lead.paid_amount_tenge)

    def test_lost_requires_structured_reason(self) -> None:
        headers = self._auth_headers()

        missing_reason = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'lost'},
        )
        self.assertEqual(missing_reason.status_code, 422)
        self.assertEqual(missing_reason.json()['error']['code'], 'lost_reason_required')

        invalid_reason = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'lost', 'lostReason': 'made_up'},
        )
        self.assertEqual(invalid_reason.status_code, 422)

        valid = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={
                'status': 'lost',
                'lostReason': 'too_expensive',
            },
        )
        self.assertEqual(valid.status_code, 200, valid.text)
        with self.SessionLocal() as session:
            lead = session.scalar(select(BirthdayRequest).where(BirthdayRequest.id == 'lead-v3'))
            self.assertEqual(lead.status, 'lost')
            self.assertEqual(lead.lost_reason, 'too_expensive')
            self.assertIsNone(lead.agreed_amount_tenge)
            self.assertIsNotNone(lead.lost_at)
            self.assertIsNotNone(lead.closed_at)

    def test_completed_lead_cannot_regress_and_repeated_status_keeps_first_timestamp(self) -> None:
        headers = self._auth_headers()
        contacted = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'contacted'},
        )
        self.assertEqual(contacted.status_code, 200, contacted.text)
        with self.SessionLocal() as session:
            first_contacted_at = session.scalar(
                select(BirthdayRequest.contacted_at).where(BirthdayRequest.id == 'lead-v3')
            )

        repeated = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'contacted'},
        )
        self.assertEqual(repeated.status_code, 200, repeated.text)
        with self.SessionLocal() as session:
            self.assertEqual(
                session.scalar(select(BirthdayRequest.contacted_at).where(BirthdayRequest.id == 'lead-v3')),
                first_contacted_at,
            )

        with self.SessionLocal() as session:
            lead = session.scalar(select(BirthdayRequest).where(BirthdayRequest.id == 'lead-v3'))
            lead.status = 'booked'
            lead.booked_at = first_contacted_at
            session.commit()

        completed = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'completed'},
        )
        self.assertEqual(completed.status_code, 200, completed.text)

        regress = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'new'},
        )
        self.assertEqual(regress.status_code, 422)
        self.assertEqual(regress.json()['error']['code'], 'invalid_lead_status_transition')

    def test_lost_lead_can_be_reopened_without_current_loss_reason(self) -> None:
        headers = self._auth_headers()
        lost = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'lost', 'lostReason': 'duplicate'},
        )
        self.assertEqual(lost.status_code, 200, lost.text)

        reopened = self.client.patch(
            '/api/v1/admin/leads/lead-v3/status',
            headers=headers,
            json={'status': 'contacted'},
        )
        self.assertEqual(reopened.status_code, 200, reopened.text)
        with self.SessionLocal() as session:
            lead = session.scalar(select(BirthdayRequest).where(BirthdayRequest.id == 'lead-v3'))
            self.assertEqual(lead.status, 'contacted')
            self.assertIsNone(lead.lost_reason)
            self.assertIsNotNone(lead.lost_at)

    def _auth_headers(self) -> dict[str, str]:
        response = self.client.post(
            '/api/v1/admin/auth/login',
            json={'email': 'admin@example.com', 'password': 'StrongPass123!'},
        )
        self.assertEqual(response.status_code, 200, response.text)
        return {'Authorization': f"Bearer {response.json()['access_token']}"}
