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
from app.db.models.birthday_refund_fact import BirthdayRefundFact
from app.db.models.birthday_refund_audit import BirthdayRefundAudit
from app.db.models.birthday_request_audit import BirthdayRequestAudit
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
                BirthdayRefundAudit,
                BirthdayRefundFact,
                BirthdayRequestAudit,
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
                        booking_buffer_minutes=30,
                        gallery_image_urls=[], facilities=[], display_order=1, is_active=True,
                    ),
                    Branch(
                        id='branch-other', slug='branch-other', name='Other', city='Almaty',
                        address='Other', short_label='Other', working_hours='10:00-22:00',
                        description='Other', phone='+77070000001', whatsapp_phone='+77070000001',
                        booking_buffer_minutes=30,
                        gallery_image_urls=[], facilities=[], display_order=2, is_active=True,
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
                    BirthdayPackage(
                        id='package-other', branch_id='branch-other', slug='package-other',
                        name='Other Party', price_from=65000, price_label='from 65 000',
                        guest_capacity_label='up to 10', description='Other', highlights=[],
                        is_featured=False, is_active=True, display_order=1,
                    ),
                    BirthdayBookingRoom(
                        id='room-booking', branch_id='branch-booking', name='Room',
                        display_order=1, is_active=True,
                    ),
                    BirthdayBookingRoom(
                        id='room-other', branch_id='branch-other', name='Other Room',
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

    def _refund(self, amount=5000, key='refund-0001', **changes):
        return self.client.post('/api/v1/admin/birthday-requests/request-one/manual-refunds', json={
            'amountKzt': amount, 'method': 'cash', 'reason': '  Returned to parent  ',
            'idempotencyKey': key, **changes,
        })

    def test_manual_refund_partial_full_retry_and_audit(self):
        self._record_deposit()
        first = self._refund()
        self.assertEqual(first.status_code, 200, first.text)
        self.assertEqual(first.json()['reason'], 'Returned to parent')
        self.assertEqual(first.json()['recordedByAdminId'], 'admin-booking')
        self.assertTrue(first.json()['refundedAt'].endswith('Z'))
        self.assertEqual(self._refund().json(), first.json())
        for changes in ({'amountKzt': 5001}, {'reason': 'Different reason'}, {'method': 'bank_transfer'},
                        {'refundedAt': '2026-10-30T10:00:00Z'}):
            self.assertEqual(self._refund(**changes).status_code, 409)
        full = self._refund(15000, 'refund-full-0001', refundedAt='2026-10-30T15:00:00+05:00')
        self.assertEqual(full.status_code, 200, full.text)
        self.assertEqual(full.json()['refundedAt'], '2026-10-30T10:00:00Z')
        self.assertEqual(self._refund(15000, 'refund-full-0001', refundedAt='2026-10-30T10:00:00Z').json(), full.json())
        self.assertEqual(self._refund(1, 'refund-over-0001').status_code, 409)
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday')
        self.assertEqual(detail.status_code, 200, detail.text)
        self.assertEqual(detail.json()['manualPaymentFactAmountKzt'], 20000)
        self.assertEqual(detail.json()['manualRefundFactAmountKzt'], 20000)
        self.assertEqual(detail.json()['netManualPaymentAmountKzt'], 0)
        self.assertEqual(len(detail.json()['manualRefundFacts']), 2)
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayRefundFact)), 2)
            audits = list(session.scalars(select(BirthdayRefundAudit)))
            self.assertEqual(len(audits), 2)
            self.assertEqual(audits[0].admin_user_id, 'admin-booking')
            self.assertIsNotNone(audits[0].created_at)
            self.assertEqual(audits[0].after_json['reason'], 'Returned to parent')
            self.assertEqual(session.get(BirthdayRequest, 'request-one').status, 'new')
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 0)

    def test_manual_refund_rejects_over_refund_and_legacy_paid_amount(self):
        with self.SessionLocal() as session:
            session.get(BirthdayRequest, 'request-one').paid_amount_tenge = 500000
            session.add(BirthdayPaymentFact(
                birthday_request_id='request-one', amount_kzt=500000, method='cash',
                received_at=datetime(2026, 10, 30), recorded_by_admin_id='admin-booking',
                source='provider_online', idempotency_key='non-manual-refund-proof', request_hash='a' * 64,
            ))
            session.commit()
        self.assertEqual(self._refund().status_code, 409)
        self._record_deposit(amount=10000)
        self.assertEqual(self._refund(10001).status_code, 409)
        self.assertEqual(self._refund(6000).status_code, 200)
        self.assertEqual(self._refund(4001, 'refund-over-0002').status_code, 409)
        self.assertEqual(self._refund(4000, 'refund-exact-0002').status_code, 200)

    def test_manual_refund_validates_reason_method_amount_and_actor(self):
        self._record_deposit()
        for changes in ({'reason': ''}, {'reason': '   '}, {'reason': 'a' * 301},
                        {'method': 'online'}, {'amountKzt': 0}, {'amountKzt': -1},
                        {'recordedByAdminId': 'forged'}, {'actor': 'forged'}):
            with self.subTest(changes=changes):
                self.assertEqual(self._refund(**changes).status_code, 422)
        self.assertEqual(self._refund(reason=' ' + 'a' * 300 + ' ').status_code, 200)

    def test_manual_refund_denies_wrong_branch_and_role(self):
        self._record_deposit()
        original = type(self).access
        try:
            type(self).access = AdminLeadAccess(admin_user=original.admin_user.model_copy(update={'role': 'operator'}), branch_id='branch-booking')
            self.assertEqual(self._refund().status_code, 403)
            type(self).access = AdminLeadAccess(admin_user=original.admin_user.model_copy(update={'role': 'cashier'}), branch_id=None)
            self.assertEqual(self._refund().status_code, 403)
        finally:
            type(self).access = original
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayRefundFact)), 0)

    def test_manual_refund_net_confirmation_and_timeline_no_release(self):
        self._record_deposit()
        self.assertEqual(self._refund(10001).status_code, 200)
        confirm = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())
        self.assertEqual(confirm.status_code, 409, confirm.text)
        self._record_deposit(key='payment-additional-0001', amount=1)
        confirm = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())
        self.assertEqual(confirm.status_code, 200, confirm.text)
        self.assertEqual(self._refund(10000, 'refund-remaining-0001').status_code, 200)
        timeline = self.client.get('/api/v1/admin/birthday-bookings/timeline', params={'branchId': 'branch-booking', 'date': '2099-05-15'})
        self.assertEqual(timeline.status_code, 200, timeline.text)
        item = timeline.json()['reservations'][0]
        self.assertEqual(item['paidKzt'], 0)
        self.assertEqual(item['paymentStatus'], 'unpaid')
        self.assertEqual(item['status'], 'confirmed')
        with self.SessionLocal() as session:
            self.assertIsNone(session.get(BirthdaySlotReservation, item['id']).released_at)
            self.assertEqual(session.get(BirthdayRequest, 'request-one').status, 'booked')

    def test_manual_refund_can_record_after_lead_lost(self):
        self._record_deposit()
        with self.SessionLocal() as session:
            session.get(BirthdayRequest, 'request-one').status = 'lost'
            session.commit()
        self.assertEqual(self._refund(20000).status_code, 200)
        with self.SessionLocal() as session:
            self.assertEqual(session.get(BirthdayRequest, 'request-one').status, 'lost')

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

    def _record_deposit(self, *, request_id='request-one', key='payment-for-request-one', amount=20000) -> None:
        response = self.client.post(
            f'/api/v1/admin/birthday-requests/{request_id}/manual-payments',
            json={
                'amountKzt': amount,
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

    def test_confirm_requires_a_configured_cleaning_buffer(self) -> None:
        self._record_deposit()
        with self.SessionLocal() as session:
            session.get(Branch, 'branch-booking').booking_buffer_minutes = 0
            session.commit()

        response = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()['error']['code'], 'booking_buffer_required')
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 0)

    def test_confirm_stops_when_existing_reservations_do_not_include_the_buffer(self) -> None:
        self._record_deposit()
        with self.SessionLocal() as session:
            session.add(BirthdaySlotReservation(
                kind='booking', branch_id='branch-booking', booking_date=date(2099, 5, 15),
                room_id='room-booking', starts_at=datetime(2099, 5, 15, 10),
                ends_at=datetime(2099, 5, 15, 14), occupied_ends_at=datetime(2099, 5, 15, 14),
                birthday_request_id='request-two', package_id='package-booking', price_kzt=180000,
                price_source='manager_agreed',
            ))
            session.commit()

        response = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()['error']['code'], 'booking_buffer_reconciliation_required')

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

    def test_confirm_rejects_manual_payment_total_below_10000(self) -> None:
        self._record_deposit(amount=4000)
        self._record_deposit(amount=5999, key='payment-second')
        self._record_deposit(request_id='request-two', key='payment-other-request')
        with self.SessionLocal() as session:
            request = session.get(BirthdayRequest, 'request-one')
            request.paid_amount_tenge = 100000
            request.admin_note = 'Prepayment 100,000 KZT received'
            session.commit()

        response = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()['error']['code'], 'birthday_prepayment_required')
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 0)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayBookingCommand)), 0)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayBookingAudit)), 0)
            self.assertEqual(session.get(BirthdayRequest, 'request-one').status, 'new')

    def test_confirm_accepts_manual_payment_total_exactly_10000_idempotently(self) -> None:
        self._record_deposit(amount=4000)
        self._record_deposit(amount=6000, key='payment-second')
        with self.SessionLocal() as session:
            request = session.get(BirthdayRequest, 'request-one')
            request.paid_amount_tenge = 0
            session.commit()

        payload = self._confirm_payload()
        first = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=payload)
        retry = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=payload)

        self.assertEqual(first.status_code, 200, first.text)
        self.assertEqual(retry.status_code, 200, retry.text)
        self.assertEqual(first.json()['status'], 'confirmed')
        self.assertEqual(retry.json(), first.json())
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 1)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayBookingCommand)), 1)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayBookingAudit)), 1)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayPaymentFact)), 2)
            self.assertEqual(session.get(BirthdayRequest, 'request-one').status, 'booked')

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

    def test_booking_catalog_is_read_only_and_scoped_to_booking_access(self) -> None:
        response = self.client.get('/api/v1/admin/birthday-bookings/catalog')
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        self.assertEqual({branch['id'] for branch in body['branches']}, {'branch-booking', 'branch-other'})
        self.assertEqual({room['id'] for room in body['rooms']}, {'room-booking', 'room-other'})
        self.assertEqual({package['id'] for package in body['packages']}, {'package-booking', 'package-other'})
        self.assertEqual(body['packages'][0]['priceFrom'], 55000)

        original_access = type(self).access
        try:
            type(self).access = AdminLeadAccess(
                admin_user=AdminCurrentUserResponse(
                    id='admin-sales', email='sales@example.com', full_name='Sales', role='sales_manager'
                ),
                branch_id=None,
            )
            sales_response = self.client.get(
                '/api/v1/admin/birthday-bookings/catalog', params={'branchId': 'branch-other'}
            )
            self.assertEqual(sales_response.status_code, 200, sales_response.text)
            self.assertEqual([branch['id'] for branch in sales_response.json()['branches']], ['branch-other'])

            type(self).access = AdminLeadAccess(
                admin_user=AdminCurrentUserResponse(
                    id='admin-operator', email='operator@example.com', full_name='Operator', role='operator',
                    branch_id='branch-booking',
                ),
                branch_id='branch-booking',
            )
            operator_response = self.client.get('/api/v1/admin/birthday-bookings/catalog')
            self.assertEqual(operator_response.status_code, 403, operator_response.text)
            blocked = self.client.post('/api/v1/admin/birthday-slots/block', json={
                'branchId': 'branch-booking', 'bookingDate': '2099-05-16',
                'roomId': 'room-booking', 'slotId': 'slot-block', 'reason': 'maintenance',
                'idempotencyKey': 'operator-block-0001',
            })
            self.assertEqual(blocked.status_code, 403, blocked.text)
            payment = self.client.post(
                '/api/v1/admin/birthday-requests/request-one/manual-payments',
                json={'amountKzt': 10000, 'method': 'cash', 'idempotencyKey': 'operator-pay-0001'},
            )
            self.assertEqual(payment.status_code, 403, payment.text)
            confirmation = self.client.post(
                '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload()
            )
            self.assertEqual(confirmation.status_code, 403, confirmation.text)
        finally:
            type(self).access = original_access

    def test_timeline_exposes_buffer_actor_and_manual_payment_status(self) -> None:
        with self.SessionLocal() as session:
            session.get(Branch, 'branch-booking').booking_buffer_minutes = 30
            session.commit()
        self._record_deposit()
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload()
        )
        self.assertEqual(confirmed.status_code, 200, confirmed.text)

        timeline = self.client.get(
            '/api/v1/admin/birthday-bookings/timeline',
            params={'branchId': 'branch-booking', 'date': '2099-05-15'},
        )
        self.assertEqual(timeline.status_code, 200, timeline.text)
        item = timeline.json()['reservations'][0]
        self.assertEqual(timeline.json()['bufferMinutes'], 30)
        self.assertEqual(item['paymentStatus'], 'prepaid')
        self.assertEqual(item['paidKzt'], 20000)
        self.assertEqual(item['createdByName'], 'Booking Admin')
        self.assertTrue(item['occupiedEndsAt'].endswith('T14:30:00+05:00'))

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
        with self.SessionLocal() as session:
            request = session.get(BirthdayRequest, 'request-two')
            self.assertEqual(request.status, 'new')
            self.assertEqual(
                session.scalar(
                    select(func.sum(BirthdayPaymentFact.amount_kzt)).where(
                        BirthdayPaymentFact.birthday_request_id == 'request-two',
                        BirthdayPaymentFact.source == 'manager_manual',
                    )
                ),
                20000,
            )
        lead_detail = self.client.get('/api/v1/admin/leads/request-two/birthday')
        self.assertEqual(lead_detail.status_code, 200, lead_detail.text)
        self.assertEqual(lead_detail.json()['manualPaymentFactStatus'], 'prepaid')
        self.assertEqual(lead_detail.json()['manualPaymentFactAmountKzt'], 20000)
        retry_on_other_slot = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(request_id='request-two', key='confirm-0002-retry', slot_id='slot-block'),
        )
        self.assertEqual(retry_on_other_slot.status_code, 200, retry_on_other_slot.text)
        self.assertEqual(retry_on_other_slot.json()['status'], 'confirmed')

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
            request = session.get(BirthdayRequest, 'request-one')
            self.assertEqual(request.status, 'cancelled')
            self.assertIsNotNone(request.closed_at)
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdayBookingAudit)), 3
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

    def test_sales_manager_can_block_but_content_manager_cannot(self) -> None:
        original_access = type(self).access
        try:
            type(self).access = AdminLeadAccess(
                admin_user=original_access.admin_user.model_copy(update={'role': 'sales_manager'}),
                branch_id='branch-booking',
            )
            allowed = self.client.post(
                '/api/v1/admin/birthday-slots/block',
                json={
                    'branchId': 'branch-booking',
                    'bookingDate': '2099-05-16',
                    'roomId': 'room-booking',
                    'slotId': 'slot-block',
                    'reason': 'maintenance',
                    'idempotencyKey': 'manager-block-0001',
                },
            )
            self.assertEqual(allowed.status_code, 200, allowed.text)

            type(self).access = AdminLeadAccess(
                admin_user=original_access.admin_user.model_copy(update={'role': 'content_manager'}),
                branch_id='branch-booking',
            )
            denied = self.client.post(
                '/api/v1/admin/birthday-slots/block',
                json={
                    'branchId': 'branch-booking',
                    'bookingDate': '2099-05-17',
                    'roomId': 'room-booking',
                    'slotId': 'slot-block',
                    'reason': 'maintenance',
                    'idempotencyKey': 'content-block-0001',
                },
            )
            self.assertEqual(denied.status_code, 403, denied.text)
        finally:
            type(self).access = original_access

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

        detail = self.client.get('/api/v1/admin/leads/request-one/birthday')
        self.assertEqual(detail.status_code, 200, detail.text)
        self.assertEqual(len(detail.json()['manualPaymentFacts']), 1)
        payment = detail.json()['manualPaymentFacts'][0]
        self.assertEqual(payment['amountKzt'], 20000)
        self.assertEqual(payment['recordedByAdminName'], 'Booking Admin')
        self.assertEqual(payment['note'], 'receipt 123')
        self.assertNotIn('idempotencyKey', payment)

    def test_crm_audit_lists_booking_payment_refund_events_without_keys(self) -> None:
        status_update = self.client.patch(
            '/api/v1/admin/leads/request-one/status',
            json={'status': 'contacted', 'adminNote': 'Parent called back.'},
        )
        self.assertEqual(status_update.status_code, 200, status_update.text)
        note_update = self.client.patch(
            '/api/v1/admin/leads/request-one/status',
            json={'status': 'contacted', 'adminNote': 'Parent will call tomorrow.'},
        )
        self.assertEqual(note_update.status_code, 200, note_update.text)
        self._record_deposit()
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload()
        )
        self.assertEqual(confirmed.status_code, 200, confirmed.text)
        released = self.client.post(
            f"/api/v1/admin/birthday-reservations/{confirmed.json()['id']}/release",
            json={'idempotencyKey': 'release-audit-0001'},
        )
        self.assertEqual(released.status_code, 200, released.text)
        blocked = self.client.post(
            '/api/v1/admin/birthday-slots/block',
            json={
                'branchId': 'branch-booking', 'bookingDate': '2099-05-15',
                'roomId': 'room-booking', 'slotId': 'slot-block',
                'reason': 'maintenance', 'idempotencyKey': 'block-audit-0001',
            },
        )
        self.assertEqual(blocked.status_code, 200, blocked.text)
        self.assertEqual(self._refund(5000, 'refund-audit-0001').status_code, 200)

        response = self.client.get('/api/v1/admin/birthday-bookings/audit')
        self.assertEqual(response.status_code, 200, response.text)
        events = response.json()
        actions = {event['action'] for event in events}
        self.assertTrue({
            'booking.confirmed', 'booking.released', 'booking.blocked',
            'payment.recorded', 'refund.recorded', 'lead.status_changed', 'lead.note_changed',
        }.issubset(actions))
        self.assertTrue(all(event['actorName'] == 'Booking Admin' for event in events))
        self.assertTrue(all(event['branchId'] == 'branch-booking' for event in events))
        self.assertNotIn('idempotencyKey', str(events))
        self.assertTrue(any(event['requestId'] == 'request-one' for event in events))
        request_event = next(event for event in events if event['action'] == 'lead.status_changed')
        self.assertEqual(request_event['entityType'], 'lead')
        self.assertEqual(request_event['before'], {'status': 'new'})
        self.assertEqual(request_event['after'], {'status': 'contacted', 'adminNoteChanged': True})
        self.assertNotIn('Parent One', str(request_event))
        self.assertNotIn('+77070000001', str(request_event))
        self.assertNotIn('Parent called back.', str(request_event))
        self.assertNotIn('Parent will call tomorrow.', str(events))

        original_access = type(self).access
        try:
            type(self).access = AdminLeadAccess(
                admin_user=original_access.admin_user.model_copy(update={'role': 'sales_manager'}),
                branch_id=None,
            )
            denied = self.client.get('/api/v1/admin/birthday-bookings/audit')
            self.assertEqual(denied.status_code, 403)
        finally:
            type(self).access = original_access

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
