from datetime import date, datetime, time
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.database.session import get_db_session
from app.db.models import Base
from app.db.models.admin_user import AdminUser
from app.db.models.birthday_booking_audit import BirthdayBookingAudit
from app.db.models.birthday_booking_command import BirthdayBookingCommand
from app.db.models.birthday_booking_room import BirthdayBookingRoom
from app.db.models.birthday_booking_slot import BirthdayBookingSlot
from app.db.models.birthday_package import BirthdayPackage
from app.db.models.birthday_payment_fact import BirthdayPaymentFact
from app.db.models.birthday_payment_audit import BirthdayPaymentAudit
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.birthday_slot_reservation import BirthdaySlotReservation
from app.db.models.branch import Branch
from app.main import app
from app.modules.admin_leads.branch_scope import AdminLeadAccess, get_admin_lead_access
from app.modules.admin_auth.schemas import AdminCurrentUserResponse


class BirthdayBookingEndpointTests(unittest.TestCase):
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
        cls.access = AdminLeadAccess(
            admin_user=AdminCurrentUserResponse(
                id='admin-booking',
                email='booking@example.com',
                full_name='Booking Admin',
                role='super_admin',
            ),
            branch_id=None,
        )

        def override_get_db_session():
            session = cls.SessionLocal()
            try:
                yield session
            finally:
                session.close()

        def override_get_admin_lead_access():
            return cls.access

        app.dependency_overrides[get_db_session] = override_get_db_session
        app.dependency_overrides[get_admin_lead_access] = override_get_admin_lead_access
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        app.dependency_overrides.clear()
        Base.metadata.drop_all(cls.engine)

    def setUp(self) -> None:
        with self.SessionLocal() as session:
            for model in (
                BirthdayBookingAudit,
                BirthdayPaymentAudit,
                BirthdayBookingCommand,
                BirthdayPaymentFact,
                BirthdaySlotReservation,
                BirthdayRequest,
                BirthdayBookingRoom,
                BirthdayBookingSlot,
                BirthdayPackage,
                AdminUser,
                Branch,
            ):
                session.query(model).delete()
            session.add_all(
                [
                    Branch(
                        id='branch-booking', slug='branch-booking', name='Booking', city='Almaty',
                        address='Test', short_label='Booking', working_hours='10:00-22:00',
                        description='Test', phone='+77070000000', whatsapp_phone='+77070000000',
                        gallery_image_urls=[], facilities=[], display_order=1, is_active=True,
                    ),
                    AdminUser(
                        id='admin-booking', email='booking@example.com', full_name='Booking Admin',
                        password_hash='test', role='super_admin', is_active=True,
                    ),
                    BirthdayPackage(
                        id='package-booking', branch_id='branch-booking', slug='package-booking',
                        name='Party', price_from=55000, price_label='test',
                        guest_capacity_label='test', description='Test', highlights=[],
                        is_featured=False, is_active=True, display_order=1,
                    ),
                    BirthdayBookingRoom(
                        id='room-booking', branch_id='branch-booking', name='Room',
                        display_order=1, is_active=True,
                    ),
                    BirthdayBookingSlot(
                        id='slot-booking', code='booking-slot', starts_at=time(10),
                        ends_at=time(14), is_active=True,
                    ),
                    BirthdayBookingSlot(
                        id='slot-block', code='block-slot', starts_at=time(18),
                        ends_at=time(22), is_active=True,
                    ),
                    BirthdayRequest(
                        id='request-one', branch_id='branch-booking',
                        birthday_package_id='package-booking', customer_name='Parent One',
                        phone='+77070000001', status='new', source='test',
                    ),
                    BirthdayRequest(
                        id='request-two', branch_id='branch-booking',
                        birthday_package_id='package-booking', customer_name='Parent Two',
                        phone='+77070000002', status='new', source='test',
                    ),
                ]
            )
            session.commit()

    def _confirm_payload(self, *, request_id='request-one', key='confirm-0001', slot_id='slot-booking'):
        return {
            'requestId': request_id,
            'bookingDate': '2099-05-15',
            'roomId': 'room-booking',
            'slotId': slot_id,
            'packageId': 'package-booking',
            'agreedPriceKzt': 180000,
            'idempotencyKey': key,
        }

    def _record_deposit(self, *, request_id='request-one', key='payment-for-request-one') -> None:
        response = self.client.post(
            f'/api/v1/admin/birthday-requests/{request_id}/manual-payments',
            json={
                'amountKzt': 20000,
                'method': 'cash',
                'receivedAt': '2099-01-01T10:00:00Z',
                'idempotencyKey': key,
            },
        )
        self.assertEqual(response.status_code, 200, response.text)

    def test_confirm_requires_positive_prepayment_fact(self) -> None:
        response = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(),
        )

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()['error']['code'], 'birthday_prepayment_required')
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 0)

    def test_confirm_rejects_non_manual_payment_provenance(self) -> None:
        with self.SessionLocal() as session:
            session.add(
                BirthdayPaymentFact(
                    id='legacy-payment-fact',
                    birthday_request_id='request-one',
                    amount_kzt=20000,
                    method='cash',
                    received_at=datetime(2099, 1, 1),
                    recorded_by_admin_id='admin-booking',
                    source='legacy_import',
                    idempotency_key='legacy-payment-key',
                    request_hash='legacy-payment-hash',
                )
            )
            session.commit()

        response = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(),
        )

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()['error']['code'], 'birthday_prepayment_required')

    def test_booking_past_date_uses_almaty_business_day(self) -> None:
        self._record_deposit()
        with patch(
            'app.modules.birthday_bookings.service.business_today',
            return_value=date(2099, 5, 16),
        ):
            response = self.client.post(
                '/api/v1/admin/birthday-bookings/confirm',
                json=self._confirm_payload(),
            )

        self.assertEqual(response.status_code, 422)
        self.assertEqual(response.json()['error']['code'], 'booking_date_in_past')

    def test_confirm_is_idempotent_and_snapshots_price(self) -> None:
        self._record_deposit()
        payload = self._confirm_payload()
        first = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=payload)
        second = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=payload)

        self.assertEqual(first.status_code, 200)
        self.assertEqual(second.status_code, 200)
        self.assertEqual(first.json(), second.json())
        self.assertEqual(first.json()['status'], 'confirmed')
        self.assertEqual(first.json()['priceKzt'], 180000)
        self.assertEqual(first.json()['priceSource'], 'manager_agreed')
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 1)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayBookingAudit)), 1)
            request = session.get(BirthdayRequest, 'request-one')
            self.assertEqual(request.status, 'booked')
            self.assertEqual(request.package_price_snapshot, None)
            self.assertEqual(request.agreed_amount_tenge, 180000)
            self.assertEqual(request.expected_amount_tenge, 180000)

    def test_conflicting_writer_gets_slot_taken_and_release_keeps_history(self) -> None:
        self._record_deposit()
        self._record_deposit(request_id='request-two', key='payment-for-request-two')
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(),
        )
        self.assertEqual(confirmed.status_code, 200)

        conflict = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(request_id='request-two', key='confirm-0002'),
        )
        self.assertEqual(conflict.status_code, 409)
        self.assertEqual(conflict.json()['error']['code'], 'time_conflict')

        released = self.client.post(
            f"/api/v1/admin/birthday-reservations/{confirmed.json()['id']}/release",
            json={'idempotencyKey': 'release-0001', 'reason': 'customer requested'},
        )
        self.assertEqual(released.status_code, 200)
        self.assertEqual(released.json()['status'], 'released')
        with self.SessionLocal() as session:
            reservation = session.get(BirthdaySlotReservation, confirmed.json()['id'])
            self.assertIsNotNone(reservation)
            self.assertIsNotNone(reservation.released_at)
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdayBookingAudit)), 2
            )

    def test_confirm_retry_returns_saved_response_after_release(self) -> None:
        self._record_deposit()
        payload = self._confirm_payload()
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=payload,
        )
        self.assertEqual(confirmed.status_code, 200)

        released = self.client.post(
            f"/api/v1/admin/birthday-reservations/{confirmed.json()['id']}/release",
            json={'idempotencyKey': 'release-after-confirm-0001'},
        )
        self.assertEqual(released.status_code, 200)

        retry = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=payload,
        )
        self.assertEqual(retry.status_code, 200)
        self.assertEqual(retry.json(), confirmed.json())

    def test_manual_block_uses_same_occupancy_constraint(self) -> None:
        blocked = self.client.post(
            '/api/v1/admin/birthday-slots/block',
            json={
                'branchId': 'branch-booking',
                'bookingDate': '2099-05-15',
                'roomId': 'room-booking',
                'slotId': 'slot-block',
                'reason': 'maintenance',
                'idempotencyKey': 'block-0001',
            },
        )
        duplicate = self.client.post(
            '/api/v1/admin/birthday-slots/block',
            json={
                'branchId': 'branch-booking',
                'bookingDate': '2099-05-15',
                'roomId': 'room-booking',
                'slotId': 'slot-block',
                'reason': 'maintenance again',
                'idempotencyKey': 'block-0002',
            },
        )
        self.assertEqual(blocked.status_code, 200)
        self.assertEqual(blocked.json()['kind'], 'block')
        self.assertEqual(duplicate.status_code, 409)
        self.assertEqual(duplicate.json()['error']['code'], 'time_conflict')

    def test_catalog_from_price_is_not_used_as_final_price(self) -> None:
        self._record_deposit()
        with self.SessionLocal() as session:
            package = session.get(BirthdayPackage, 'package-booking')
            package.price_from = 0
            session.commit()

        response = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(),
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['priceKzt'], 180000)
        self.assertEqual(response.json()['priceSource'], 'manager_agreed')

    def test_missing_agreed_price_is_rejected_before_booking(self) -> None:
        payload = self._confirm_payload()
        del payload['agreedPriceKzt']
        response = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=payload,
        )
        self.assertEqual(response.status_code, 422)
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 0)

    def test_manual_payment_is_idempotent_and_does_not_confirm_request(self) -> None:
        payload = {
            'amountKzt': 20000,
            'method': 'cash',
            'receivedAt': '2099-01-01T10:00:00Z',
            'idempotencyKey': 'payment-0001',
            'note': 'receipt 123',
        }
        first = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments', json=payload
        )
        second = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments', json=payload
        )
        self.assertEqual(first.status_code, 200)
        self.assertEqual(second.status_code, 200)
        self.assertEqual(first.json(), second.json())
        self.assertEqual(first.json()['source'], 'manager_manual')
        with self.SessionLocal() as session:
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdayPaymentFact)), 1
            )
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdayPaymentAudit)), 1
            )
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 0
            )
            request = session.get(BirthdayRequest, 'request-one')
            self.assertEqual(request.status, 'new')
            self.assertIsNone(request.deposit_amount_tenge)

    def test_manual_payment_reuses_key_only_for_same_fact(self) -> None:
        payload = {
            'amountKzt': 20000,
            'method': 'cash',
            'idempotencyKey': 'payment-0002',
        }
        first = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments', json=payload
        )
        conflict = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments',
            json={**payload, 'amountKzt': 30000},
        )
        self.assertEqual(first.status_code, 200)
        self.assertEqual(conflict.status_code, 409)
        self.assertEqual(conflict.json()['error']['code'], 'idempotency_conflict')

    def test_pending_lead_does_not_occupy_public_slot(self) -> None:
        response = self.client.get(
            '/api/v1/public/availability',
            params={'branchId': 'branch-booking', 'date': '2099-05-15'},
        )

        self.assertEqual(response.status_code, 200)
        cells = {
            (item['roomId'], item['slotId']): item['status']
            for item in response.json()['availability']
        }
        self.assertEqual(cells[('room-booking', 'slot-booking')], 'free')
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 0)

    def test_same_idempotency_key_with_different_body_is_rejected(self) -> None:
        self._record_deposit()
        first = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(),
        )
        self.assertEqual(first.status_code, 200)
        conflict = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(slot_id='slot-block'),
        )
        self.assertEqual(conflict.status_code, 409)
        self.assertEqual(conflict.json()['error']['code'], 'idempotency_conflict')


if __name__ == '__main__':
    unittest.main()
