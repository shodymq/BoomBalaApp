from datetime import date, datetime, time, timedelta
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import Settings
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
                        booking_buffer_minutes=0,
                        gallery_image_urls=[], facilities=[], display_order=1, is_active=True,
                    ),
                    Branch(
                        id='branch-other', slug='branch-other', name='Other', city='Almaty',
                        address='Other', short_label='Other', working_hours='10:00-22:00',
                        description='Other', phone='+77070000001', whatsapp_phone='+77070000001',
                        booking_buffer_minutes=0,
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

    def _refund(self, amount=5000, key='refund-0001', *, request_id='request-one', **changes):
        payment_fact_id = changes.pop('paymentFactId', None)
        if payment_fact_id is None:
            with self.SessionLocal() as session:
                payment_fact_id = session.scalar(
                    select(BirthdayPaymentFact.id)
                    .where(
                        BirthdayPaymentFact.birthday_request_id == request_id,
                        BirthdayPaymentFact.source == 'manager_manual',
                    )
                    .order_by(BirthdayPaymentFact.payment_kind.desc(), BirthdayPaymentFact.created_at)
                    .limit(1)
                )
        payload = {
            'amountKzt': amount, 'method': 'cash', 'reason': '  Returned to parent  ',
            'idempotencyKey': key, **changes,
        }
        if payment_fact_id is not None:
            payload['paymentFactId'] = payment_fact_id
        return self.client.post(f'/api/v1/admin/birthday-requests/{request_id}/manual-refunds', json=payload)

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
        full = self._refund(5000, 'refund-full-0001', refundedAt='2026-10-30T15:00:00+05:00')
        self.assertEqual(full.status_code, 200, full.text)
        self.assertEqual(full.json()['refundedAt'], '2026-10-30T10:00:00Z')
        self.assertEqual(self._refund(5000, 'refund-full-0001', refundedAt='2026-10-30T10:00:00Z').json(), full.json())
        self.assertEqual(self._refund(1, 'refund-over-0001').status_code, 409)
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday')
        self.assertEqual(detail.status_code, 200, detail.text)
        self.assertEqual(detail.json()['manualPaymentFactAmountKzt'], 10000)
        self.assertEqual(detail.json()['manualRefundFactAmountKzt'], 10000)
        self.assertEqual(detail.json()['netManualPaymentAmountKzt'], 0)
        self.assertEqual(detail.json()['netInitialDepositKzt'], 0)
        self.assertEqual(detail.json()['manualPaymentFactStatus'], 'unpaid')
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
                source='provider_online', payment_kind='additional',
                idempotency_key='non-manual-refund-proof', request_hash='a' * 64,
            ))
            session.commit()
        self.assertEqual(self._refund().status_code, 422)
        self._record_deposit()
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

    def test_manual_refund_rejects_future_refunded_at(self) -> None:
        self._record_deposit()
        response = self._refund(
            1000, 'future-refund-0001', refundedAt='2099-01-01T10:00:00Z',
        )
        self.assertEqual(response.status_code, 422)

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

    def test_unbooked_initial_deposit_refund_blocks_confirmation_even_with_additional_payments(self):
        self._record_deposit()
        refund = self._refund(5000)
        self.assertEqual(refund.status_code, 200)
        self.assertEqual(self.client.get('/api/v1/admin/leads/request-one/birthday').json()['status'], 'new')
        self._record_additional(amount=10000, key='payment-additional-0001')
        confirm = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())
        self.assertEqual(confirm.status_code, 409, confirm.text)
        self.assertEqual(confirm.json()['error']['code'], 'birthday_prepayment_required')

    def test_refunding_additional_payment_keeps_initial_deposit_eligible(self):
        self._record_deposit(request_id='request-two')
        additional_id = self._record_additional(request_id='request-two', amount=5000)
        refund = self._refund(5000, 'refund-additional-0001', request_id='request-two', paymentFactId=additional_id)
        self.assertEqual(refund.status_code, 200, refund.text)
        confirm = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(request_id='request-two', key='confirm-request-two'),
        )
        self.assertEqual(confirm.status_code, 200, confirm.text)

    def test_initial_deposit_refund_requires_booking_to_be_released(self):
        deposit_id = self._record_deposit()
        additional_id = self._record_additional(amount=5000)
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )
        self.assertEqual(confirmed.status_code, 200, confirmed.text)
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday')
        self.assertEqual(detail.json()['bookingReservationState'], 'active')

        premature_refund = self._refund(
            10000, 'refund-before-cancel', paymentFactId=deposit_id,
        )
        self.assertEqual(premature_refund.status_code, 409)
        self.assertEqual(
            premature_refund.json()['error']['code'],
            'birthday_booking_cancellation_required',
        )
        additional_refund = self._refund(
            1000, 'additional-refund-before-cancel', paymentFactId=additional_id,
        )
        self.assertEqual(additional_refund.status_code, 200, additional_refund.text)
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday').json()
        self.assertEqual(detail['bookingReservationState'], 'active')
        self.assertEqual(detail['netInitialDepositKzt'], 10000)
        self.assertEqual(detail['manualRefundFactAmountKzt'], 1000)
        with self.SessionLocal() as session:
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdayRefundFact)), 1,
            )

        released = self.client.post(
            f"/api/v1/admin/birthday-reservations/{confirmed.json()['id']}/release",
            json={'idempotencyKey': 'release-before-refund-0001', 'reason': 'Customer cancellation'},
        )
        self.assertEqual(released.status_code, 200, released.text)
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday')
        self.assertEqual(detail.json()['bookingReservationState'], 'released')
        refund = self._refund(10000, 'refund-after-cancel', paymentFactId=deposit_id)
        self.assertEqual(refund.status_code, 200, refund.text)
        additional_refund = self._refund(
            4000, 'additional-refund-after-cancel', paymentFactId=additional_id,
        )
        self.assertEqual(additional_refund.status_code, 200, additional_refund.text)

    def test_completed_booking_can_record_refunds_after_room_is_released(self):
        deposit_id = self._record_deposit()
        additional_id = self._record_additional(amount=5000)
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )
        self.assertEqual(confirmed.status_code, 200, confirmed.text)
        completed = self.client.patch(
            '/api/v1/admin/leads/request-one/status', json={'status': 'completed'},
        )
        self.assertEqual(completed.status_code, 200, completed.text)

        released = self.client.post(
            f"/api/v1/admin/birthday-reservations/{confirmed.json()['id']}/release",
            json={'idempotencyKey': 'release-completed-booking-0001', 'reason': 'Event completed'},
        )
        self.assertEqual(released.status_code, 200, released.text)
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday')
        self.assertEqual(detail.json()['status'], 'completed')
        self.assertEqual(detail.json()['bookingReservationState'], 'released')

        refund = self._refund(5000, 'refund-completed-booking-0001', paymentFactId=deposit_id)
        self.assertEqual(refund.status_code, 200, refund.text)
        additional_refund = self._refund(
            1000, 'additional-refund-completed-booking-0001', paymentFactId=additional_id,
        )
        self.assertEqual(additional_refund.status_code, 200, additional_refund.text)
        self.assertEqual(
            self.client.get('/api/v1/admin/leads/request-one/birthday').json()['status'],
            'completed',
        )

    def test_additional_refund_can_be_recorded_during_booking_and_keeps_idempotent_replay(self):
        self._record_deposit()
        additional_id = self._record_additional(amount=7000)
        earlier_refund = self._refund(
            1000, 'refund-additional-before-booking', paymentFactId=additional_id,
        )
        self.assertEqual(earlier_refund.status_code, 200, earlier_refund.text)

        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )
        self.assertEqual(confirmed.status_code, 200, confirmed.text)

        replay = self._refund(
            1000, 'refund-additional-before-booking', paymentFactId=additional_id,
        )
        self.assertEqual(replay.status_code, 200, replay.text)
        self.assertEqual(replay.json(), earlier_refund.json())

        refund_during_booking = self._refund(
            1000, 'refund-additional-during-booking', paymentFactId=additional_id,
        )
        self.assertEqual(refund_during_booking.status_code, 200, refund_during_booking.text)
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday').json()
        self.assertEqual(detail['status'], 'booked')
        self.assertEqual(detail['netInitialDepositKzt'], 10000)
        self.assertEqual(detail['manualRefundFactAmountKzt'], 2000)
        with self.SessionLocal() as session:
            active_reservation_count = session.scalar(
                select(func.count()).select_from(BirthdaySlotReservation).where(
                    BirthdaySlotReservation.birthday_request_id == 'request-one',
                    BirthdaySlotReservation.kind == 'booking',
                    BirthdaySlotReservation.released_at.is_(None),
                )
            )
        self.assertEqual(active_reservation_count, 1)

        released = self.client.post(
            f"/api/v1/admin/birthday-reservations/{confirmed.json()['id']}/release",
            json={'idempotencyKey': 'release-additional-refund', 'reason': 'Customer cancellation'},
        )
        self.assertEqual(released.status_code, 200, released.text)
        refund_after_release = self._refund(
            5000, 'refund-additional-after-release', paymentFactId=additional_id,
        )
        self.assertEqual(refund_after_release.status_code, 200, refund_after_release.text)
        over_refund = self._refund(
            2000, 'refund-additional-over-balance', paymentFactId=additional_id,
        )
        self.assertEqual(over_refund.status_code, 409)
        self.assertEqual(over_refund.json()['error']['code'], 'birthday_refund_exceeds_paid')

    def test_legacy_paid_request_requires_cancellation_only_for_deposit_refund(self):
        deposit_id = self._record_deposit()
        additional_id = self._record_additional(amount=1000)
        with self.SessionLocal() as session:
            session.get(BirthdayRequest, 'request-one').status = 'paid'
            session.commit()

        blocked = self._refund(10000, 'refund-paid-before-cancel', paymentFactId=deposit_id)
        self.assertEqual(blocked.status_code, 409)
        self.assertEqual(
            blocked.json()['error']['code'],
            'birthday_booking_cancellation_required',
        )
        additional_refund = self._refund(
            1000, 'refund-additional-paid', paymentFactId=additional_id,
        )
        self.assertEqual(additional_refund.status_code, 200, additional_refund.text)
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday').json()
        self.assertEqual(detail['status'], 'paid')
        self.assertEqual(detail['netInitialDepositKzt'], 10000)

        cancelled = self.client.patch(
            '/api/v1/admin/leads/request-one/status', json={'status': 'cancelled'},
        )
        self.assertEqual(cancelled.status_code, 200, cancelled.text)
        refunded = self._refund(10000, 'refund-paid-after-cancel', paymentFactId=deposit_id)
        self.assertEqual(refunded.status_code, 200, refunded.text)
        additional_refunded = self._refund(
            1000, 'refund-additional-paid', paymentFactId=additional_id,
        )
        self.assertEqual(additional_refunded.status_code, 200, additional_refunded.text)

    def test_releasing_paid_booking_cancels_request_before_deposit_refund(self):
        deposit_id = self._record_deposit()
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )
        self.assertEqual(confirmed.status_code, 200, confirmed.text)
        with self.SessionLocal() as session:
            session.get(BirthdayRequest, 'request-one').status = 'paid'
            session.commit()

        cancel_before_release = self.client.patch(
            '/api/v1/admin/leads/request-one/status', json={'status': 'cancelled'},
        )
        self.assertEqual(cancel_before_release.status_code, 409)
        self.assertEqual(
            cancel_before_release.json()['error']['code'], 'booking_release_required',
        )

        released = self.client.post(
            f"/api/v1/admin/birthday-reservations/{confirmed.json()['id']}/release",
            json={'idempotencyKey': 'release-paid-before-refund', 'reason': 'Customer cancellation'},
        )
        self.assertEqual(released.status_code, 200, released.text)
        with self.SessionLocal() as session:
            self.assertEqual(session.get(BirthdayRequest, 'request-one').status, 'cancelled')
        refunded = self._refund(10000, 'refund-paid-after-release', paymentFactId=deposit_id)
        self.assertEqual(refunded.status_code, 200, refunded.text)

    def test_historical_booked_or_confirmed_request_without_reservation_can_be_cancelled(self):
        for request_id, status in (
            ('request-one', 'booked'),
            ('request-two', 'confirmed'),
        ):
            self._record_deposit(request_id=request_id, key=f'deposit-{status}')
            with self.SessionLocal() as session:
                session.get(BirthdayRequest, request_id).status = status
                session.commit()

            cancelled = self.client.patch(
                f'/api/v1/admin/leads/{request_id}/status', json={'status': 'cancelled'},
            )
            self.assertEqual(cancelled.status_code, 200, cancelled.text)
            self.assertEqual(cancelled.json()['status'], 'cancelled')
            self.assertEqual(
                self._refund(
                    10000, f'refund-after-{status}', request_id=request_id,
                ).status_code,
                200,
            )

    def test_release_works_when_production_operating_model_has_drifted(self):
        self._record_deposit()
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )
        self.assertEqual(confirmed.status_code, 200, confirmed.text)
        with self.SessionLocal() as session:
            session.get(Branch, 'branch-booking').is_active = False
            session.commit()

        with patch(
            'app.modules.birthday_bookings.service.get_settings',
            return_value=Settings(app_env='production', birthday_booking_enabled=True),
        ):
            released = self.client.post(
                f"/api/v1/admin/birthday-reservations/{confirmed.json()['id']}/release",
                json={'idempotencyKey': 'release-with-config-drift', 'reason': 'Customer cancellation'},
            )

        self.assertEqual(released.status_code, 200, released.text)
        self.assertEqual(released.json()['status'], 'released')
        with self.SessionLocal() as session:
            self.assertIsNotNone(
                session.get(BirthdaySlotReservation, confirmed.json()['id']).released_at,
            )
            self.assertEqual(session.get(BirthdayRequest, 'request-one').status, 'cancelled')

    def test_catalog_slot_must_be_four_hours(self):
        self._record_deposit()
        with self.SessionLocal() as session:
            session.get(BirthdayBookingSlot, 'slot-booking').ends_at = time(13)
            session.commit()

        response = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )
        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()['error']['code'], 'invalid_slot_duration')
        with self.SessionLocal() as session:
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 0,
            )

    def test_unclassified_payment_cannot_be_refunded_before_manual_reconciliation(self):
        payment_id = self._record_deposit()
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )
        self.assertEqual(confirmed.status_code, 200, confirmed.text)
        with self.SessionLocal() as session:
            payment = session.get(BirthdayPaymentFact, payment_id)
            payment.payment_kind = None
            session.commit()

        premature_refund = self._refund(
            10000, 'refund-unclassified-before-cancel', paymentFactId=payment_id,
        )
        self.assertEqual(premature_refund.status_code, 409)
        self.assertEqual(
            premature_refund.json()['error']['code'],
            'birthday_payment_reconciliation_required',
        )
        with self.SessionLocal() as session:
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdayRefundFact)), 0,
            )

        release = self.client.post(
            f"/api/v1/admin/birthday-reservations/{confirmed.json()['id']}/release",
            json={'idempotencyKey': 'release-unclassified-before-refund', 'reason': 'Customer cancellation'},
        )
        self.assertEqual(release.status_code, 200, release.text)
        still_unreconciled_refund = self._refund(
            10000, 'refund-unclassified-after-cancel', paymentFactId=payment_id,
        )
        self.assertEqual(still_unreconciled_refund.status_code, 409)
        self.assertEqual(
            still_unreconciled_refund.json()['error']['code'],
            'birthday_payment_reconciliation_required',
        )

    def test_unallocated_historical_refund_blocks_new_refunds_and_confirmation(self):
        payment_id = self._record_deposit()
        with self.SessionLocal() as session:
            session.add(BirthdayRefundFact(
                birthday_request_id='request-one', amount_kzt=1000, method='cash',
                refunded_at=datetime(2026, 10, 31, 10), recorded_by_admin_id='admin-booking',
                source='manager_manual', idempotency_key='old-unallocated-refund',
                request_hash='u' * 64, reason='Unreconciled legacy refund',
            ))
            session.commit()

        refund = self._refund(1000, 'new-refund-after-unknown', paymentFactId=payment_id)
        confirmation = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )
        self.assertEqual(refund.status_code, 409)
        self.assertEqual(refund.json()['error']['code'], 'birthday_refund_allocation_required')
        self.assertEqual(confirmation.status_code, 409)
        self.assertEqual(confirmation.json()['error']['code'], 'birthday_refund_allocation_required')
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday')
        self.assertEqual(detail.json()['manualRefundFacts'][0]['paymentFactId'], None)
        self.assertEqual(detail.json()['manualPaymentFactStatus'], 'unreconciled')

    def test_manual_refund_can_record_after_lead_lost(self):
        self._record_deposit()
        with self.SessionLocal() as session:
            session.get(BirthdayRequest, 'request-one').status = 'lost'
            session.commit()
        self.assertEqual(self._refund(10000).status_code, 200)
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

    def _record_payment(
        self, *, request_id='request-one', key='payment-for-request-one', amount=10000,
        payment_kind='initial_deposit',
    ) -> str:
        response = self.client.post(
            f'/api/v1/admin/birthday-requests/{request_id}/manual-payments',
            json={
                'amountKzt': amount,
                'paymentKind': payment_kind,
                'method': 'cash',
                'receivedAt': '2026-10-30T10:00:00Z',
                'idempotencyKey': key,
            },
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()['id']

    def _record_deposit(self, *, request_id='request-one', key='payment-for-request-one') -> str:
        return self._record_payment(request_id=request_id, key=key)

    def _record_additional(self, *, request_id='request-one', key='payment-additional-0001', amount=10000) -> str:
        return self._record_payment(
            request_id=request_id, key=key, amount=amount, payment_kind='additional',
        )

    def test_confirm_requires_positive_prepayment_fact(self) -> None:
        response = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json=self._confirm_payload(),
        )

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()['error']['code'], 'birthday_prepayment_required')
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 0)

    def test_zero_buffer_allows_exact_four_hour_booking(self) -> None:
        self._record_deposit()

        response = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())

        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()['endsAt'], '2099-05-15T14:00:00+05:00')
        with self.SessionLocal() as session:
            reservation = session.scalar(select(BirthdaySlotReservation))
            self.assertEqual(reservation.occupied_ends_at, reservation.ends_at)

    def test_free_time_booking_accepts_any_whole_hour_and_allows_exact_adjacency(self) -> None:
        self._record_deposit(request_id='request-one', key='hourly-deposit-one')
        first = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json={
                'requestId': 'request-one', 'bookingDate': '2099-05-15', 'roomId': 'room-booking',
                'startTime': '12:00', 'packageId': 'package-booking', 'agreedPriceKzt': 180000,
                'idempotencyKey': 'hourly-confirm-one',
            },
        )
        self.assertEqual(first.status_code, 200, first.text)
        self._record_deposit(request_id='request-two', key='hourly-deposit-two')
        second = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm',
            json={
                'requestId': 'request-two', 'bookingDate': '2099-05-15', 'roomId': 'room-booking',
                'startTime': '16:00', 'packageId': 'package-booking', 'agreedPriceKzt': 180000,
                'idempotencyKey': 'hourly-confirm-two',
            },
        )

        self.assertEqual(second.status_code, 200, second.text)
        self.assertEqual(first.json()['endsAt'], second.json()['startsAt'])
        with self.SessionLocal() as session:
            rows = session.scalars(
                select(BirthdaySlotReservation).order_by(BirthdaySlotReservation.starts_at)
            ).all()
            self.assertEqual([row.ends_at - row.starts_at for row in rows], [timedelta(hours=4)] * 2)
            self.assertEqual([row.occupied_ends_at for row in rows], [row.ends_at for row in rows])

    def test_free_time_booking_rejects_partial_hour_starts(self) -> None:
        self._record_deposit()
        for index, start_time in enumerate(('15:20', '15:30', '15:45')):
            with self.subTest(start_time=start_time):
                response = self.client.post(
                    '/api/v1/admin/birthday-bookings/confirm',
                    json={
                        'requestId': 'request-one', 'bookingDate': '2099-05-15', 'roomId': 'room-booking',
                        'startTime': start_time, 'packageId': 'package-booking', 'agreedPriceKzt': 180000,
                        'idempotencyKey': f'partial-hour-{index:02d}',
                    },
                )
                self.assertEqual(response.status_code, 422, response.text)
                self.assertEqual(response.json()['error']['code'], 'invalid_start_time')

    def test_rooms_can_be_booked_independently_at_the_same_time(self) -> None:
        self._record_deposit(request_id='request-one', key='independent-deposit-one')
        self._record_deposit(request_id='request-two', key='independent-deposit-two')
        with self.SessionLocal() as session:
            session.add(BirthdayBookingRoom(
                id='room-booking-two', branch_id='branch-booking', name='Room Two',
                display_order=2, is_active=True,
            ))
            session.commit()

        responses = [
            self.client.post(
                '/api/v1/admin/birthday-bookings/confirm',
                json={
                    'requestId': request_id, 'bookingDate': '2099-05-15', 'roomId': room_id,
                    'startTime': '13:00', 'packageId': 'package-booking', 'agreedPriceKzt': 180000,
                    'idempotencyKey': f'independent-confirm-{index}',
                },
            )
            for index, (request_id, room_id) in enumerate((
                ('request-one', 'room-booking'), ('request-two', 'room-booking-two'),
            ))
        ]

        self.assertEqual([response.status_code for response in responses], [200, 200])

    def test_booking_requires_branch_buffer_to_be_migrated_to_zero(self) -> None:
        self._record_deposit()
        with self.SessionLocal() as session:
            session.get(Branch, 'branch-booking').booking_buffer_minutes = 30
            session.commit()

        response = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload()
        )

        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()['error']['code'], 'booking_buffer_misconfigured')

    def test_confirm_stops_when_existing_reservations_need_zero_buffer_migration(self) -> None:
        self._record_deposit()
        with self.SessionLocal() as session:
            session.add(BirthdaySlotReservation(
                kind='booking', branch_id='branch-booking', booking_date=date(2099, 5, 15),
                room_id='room-booking', starts_at=datetime(2099, 5, 15, 10),
                ends_at=datetime(2099, 5, 15, 14), occupied_ends_at=datetime(2099, 5, 15, 14, 30),
                birthday_request_id='request-two', package_id='package-booking', price_kzt=180000,
                price_source='manager_agreed',
            ))
            session.commit()

        response = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()['error']['code'], 'booking_occupancy_reconciliation_required')

    def test_short_room_block_does_not_require_four_hour_booking_duration(self) -> None:
        self._record_deposit()
        with self.SessionLocal() as session:
            session.add(BirthdaySlotReservation(
                kind='block', branch_id='branch-booking', booking_date=date(2099, 5, 15),
                room_id='room-booking', starts_at=datetime(2099, 5, 15, 10),
                ends_at=datetime(2099, 5, 15, 12), occupied_ends_at=datetime(2099, 5, 15, 12),
                note='Synthetic short block',
            ))
            session.commit()

        payload = self._confirm_payload()
        payload.pop('slotId')
        payload['startTime'] = '13:00'
        response = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=payload)

        self.assertEqual(response.status_code, 200, response.text)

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
        self.assertEqual(response.json()['error']['code'], 'birthday_payment_reconciliation_required')

    def test_unclassified_old_manual_payment_does_not_qualify_as_deposit(self) -> None:
        with self.SessionLocal() as session:
            session.add(BirthdayPaymentFact(
                birthday_request_id='request-one', amount_kzt=10000, method='cash',
                received_at=datetime(2026, 10, 30), recorded_by_admin_id='admin-booking',
                source='manager_manual', idempotency_key='old-unclassified-payment',
                request_hash='h' * 64,
            ))
            session.commit()

        response = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())
        detail = self.client.get('/api/v1/admin/leads/request-one/birthday')
        new_deposit = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments',
            json={
                'amountKzt': 10000,
                'paymentKind': 'initial_deposit',
                'method': 'cash',
                'idempotencyKey': 'new-deposit-after-unknown',
            },
        )
        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.json()['error']['code'], 'birthday_payment_reconciliation_required')
        self.assertIsNone(detail.json()['manualPaymentFacts'][0]['paymentKind'])
        self.assertEqual(detail.json()['netInitialDepositKzt'], 0)
        self.assertEqual(detail.json()['manualPaymentFactStatus'], 'unreconciled')
        self.assertEqual(new_deposit.status_code, 409)
        self.assertEqual(new_deposit.json()['error']['code'], 'birthday_payment_reconciliation_required')

    def test_unclassified_imported_payment_blocks_initial_deposit_and_confirmation(self) -> None:
        with self.SessionLocal() as session:
            session.add(BirthdayPaymentFact(
                birthday_request_id='request-one', amount_kzt=10000, method='cash',
                received_at=datetime(2026, 10, 30), recorded_by_admin_id='admin-booking',
                source='legacy_import', idempotency_key='legacy-import-payment',
                request_hash='i' * 64,
            ))
            session.commit()

        detail = self.client.get('/api/v1/admin/leads/request-one/birthday')
        new_deposit = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments',
            json={
                'amountKzt': 10000,
                'paymentKind': 'initial_deposit',
                'method': 'cash',
                'idempotencyKey': 'deposit-after-imported-fact',
            },
        )
        confirmation = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload(),
        )
        self.assertEqual(detail.json()['manualPaymentFactStatus'], 'unreconciled')
        self.assertEqual(new_deposit.status_code, 409)
        self.assertEqual(new_deposit.json()['error']['code'], 'birthday_payment_reconciliation_required')
        self.assertEqual(confirmation.status_code, 409)
        self.assertEqual(confirmation.json()['error']['code'], 'birthday_payment_reconciliation_required')

    def test_manual_payment_rejects_future_received_at(self) -> None:
        response = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments',
            json={
                'amountKzt': 10000,
                'paymentKind': 'initial_deposit',
                'method': 'cash',
                'receivedAt': '2099-01-01T10:00:00Z',
                'idempotencyKey': 'future-deposit-0001',
            },
        )
        self.assertEqual(response.status_code, 422)

    def test_confirm_rejects_manual_payment_total_below_10000(self) -> None:
        self._record_additional(amount=4000)
        self._record_additional(amount=5999, key='payment-second')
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

    def test_confirm_requires_one_exact_initial_deposit(self) -> None:
        self._record_additional(amount=4000)
        self._record_additional(amount=6000, key='payment-second')
        blocked = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())
        self.assertEqual(blocked.status_code, 409)
        self.assertEqual(blocked.json()['error']['code'], 'birthday_prepayment_required')

        self._record_deposit()
        duplicate = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments',
            json={'amountKzt': 10000, 'paymentKind': 'initial_deposit', 'method': 'cash', 'idempotencyKey': 'deposit-duplicate'},
        )
        self.assertEqual(duplicate.status_code, 409)
        payload = self._confirm_payload()
        first = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=payload)
        retry = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=payload)
        self.assertEqual(first.status_code, 200, first.text)
        self.assertEqual(retry.status_code, 200, retry.text)
        self.assertEqual(retry.json(), first.json())
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 1)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayBookingCommand)), 1)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayBookingAudit)), 1)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayPaymentFact)), 3)
            self.assertEqual(session.get(BirthdayRequest, 'request-one').status, 'booked')

    def test_deposit_refund_cannot_be_replaced_by_additional_payment(self) -> None:
        self._record_deposit()
        self._refund(5000)
        self._record_additional(amount=10000)
        response = self.client.post('/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload())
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
                json={'amountKzt': 10000, 'paymentKind': 'initial_deposit', 'method': 'cash', 'idempotencyKey': 'operator-pay-0001'},
            )
            self.assertEqual(payment.status_code, 403, payment.text)
            confirmation = self.client.post(
                '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload()
            )
            self.assertEqual(confirmation.status_code, 403, confirmation.text)
        finally:
            type(self).access = original_access

    def test_staging_catalog_checks_global_branch_scope_before_filtering(self) -> None:
        with patch(
            'app.modules.birthday_bookings.service.get_settings',
            return_value=Settings(app_env='staging', birthday_booking_enabled=True),
        ):
            response = self.client.get(
                '/api/v1/admin/birthday-bookings/catalog', params={'branchId': 'branch-booking'}
            )

        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()['error']['code'], 'crm_branch_room_configuration_invalid')

    def test_staging_catalog_requires_one_branch_four_rooms_and_reports_zero_buffer(self) -> None:
        with self.SessionLocal() as session:
            session.get(Branch, 'branch-other').is_active = False
            session.add_all([
                BirthdayBookingRoom(
                    id=f'room-booking-{index}', branch_id='branch-booking', name=f'Room {index}',
                    display_order=index, is_active=True,
                )
                for index in range(2, 5)
            ])
            session.commit()

        with patch(
            'app.modules.birthday_bookings.service.get_settings',
            return_value=Settings(app_env='staging', birthday_booking_enabled=True),
        ):
            response = self.client.get('/api/v1/admin/birthday-bookings/catalog')

        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(len(response.json()['branches']), 1)
        self.assertEqual(len(response.json()['rooms']), 4)
        self.assertEqual(response.json()['branches'][0]['bufferMinutes'], 0)
        self.assertNotIn('bufferStatus', response.json()['branches'][0])

    def test_production_booking_is_not_gated_on_buffer_approval(self) -> None:
        with self.SessionLocal() as session:
            session.get(Branch, 'branch-other').is_active = False
            session.add_all([
                BirthdayBookingRoom(
                    id=f'room-booking-{index}', branch_id='branch-booking', name=f'Room {index}',
                    display_order=index, is_active=True,
                )
                for index in range(2, 5)
            ])
            session.commit()
        self._record_deposit()

        with patch(
            'app.modules.birthday_bookings.service.get_settings',
            return_value=Settings(app_env='production', birthday_booking_enabled=True),
        ):
            response = self.client.post(
                '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload()
            )
            catalog = self.client.get('/api/v1/admin/birthday-bookings/catalog')

        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(catalog.status_code, 200, catalog.text)
        self.assertEqual(catalog.json()['branches'][0]['bufferMinutes'], 0)
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 1)

    def test_timeline_exposes_buffer_actor_and_manual_payment_status(self) -> None:
        self._record_deposit()
        self._record_additional(amount=20000)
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
        self.assertEqual(timeline.json()['bufferMinutes'], 0)
        self.assertNotIn('bufferStatus', timeline.json())
        self.assertEqual(item['paymentStatus'], 'prepaid')
        self.assertEqual(item['paidKzt'], 10000)
        self.assertEqual(item['createdByName'], 'Booking Admin')
        self.assertTrue(item['occupiedEndsAt'].endswith('T14:00:00+05:00'))

    def test_timeline_marks_unclassified_payments_and_unallocated_refunds_unreconciled(self) -> None:
        payment_id = self._record_deposit()
        confirmed = self.client.post(
            '/api/v1/admin/birthday-bookings/confirm', json=self._confirm_payload()
        )
        self.assertEqual(confirmed.status_code, 200, confirmed.text)

        with self.SessionLocal() as session:
            session.get(BirthdayPaymentFact, payment_id).payment_kind = None
            session.commit()

        timeline = self.client.get(
            '/api/v1/admin/birthday-bookings/timeline',
            params={'branchId': 'branch-booking', 'date': '2099-05-15'},
        )
        item = timeline.json()['reservations'][0]
        self.assertEqual(item['paymentStatus'], 'unreconciled')
        self.assertEqual(item['paidKzt'], 0)

        with self.SessionLocal() as session:
            session.get(BirthdayPaymentFact, payment_id).payment_kind = 'initial_deposit'
            session.add(BirthdayRefundFact(
                birthday_request_id='request-one', amount_kzt=1000, method='cash',
                refunded_at=datetime(2026, 10, 31, 10), recorded_by_admin_id='admin-booking',
                source='manager_manual', idempotency_key='timeline-unallocated-refund',
                request_hash='t' * 64, reason='Unallocated historical refund',
            ))
            session.commit()

        timeline = self.client.get(
            '/api/v1/admin/birthday-bookings/timeline',
            params={'branchId': 'branch-booking', 'date': '2099-05-15'},
        )
        item = timeline.json()['reservations'][0]
        self.assertEqual(item['paymentStatus'], 'unreconciled')
        self.assertEqual(item['paidKzt'], 0)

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
                10000,
            )
        lead_detail = self.client.get('/api/v1/admin/leads/request-two/birthday')
        self.assertEqual(lead_detail.status_code, 200, lead_detail.text)
        self.assertEqual(lead_detail.json()['manualPaymentFactStatus'], 'prepaid')
        self.assertEqual(lead_detail.json()['manualPaymentFactAmountKzt'], 10000)
        self.assertEqual(lead_detail.json()['netInitialDepositKzt'], 10000)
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
            'paymentKind': 'additional',
            'method': 'cash',
            'receivedAt': '2026-10-30T10:00:00Z',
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
        self.assertEqual(payment['paymentKind'], 'additional')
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
            'paymentKind': 'additional',
            'method': 'cash',
            'idempotencyKey': 'payment-0002',
        }
        first = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments', json=payload
        )
        retry = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments', json=payload
        )
        conflict = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments',
            json={**payload, 'amountKzt': 30000},
        )
        self.assertEqual(first.status_code, 200)
        self.assertEqual(retry.status_code, 200)
        self.assertEqual(first.json(), retry.json())
        self.assertEqual(conflict.status_code, 409)
        self.assertEqual(conflict.json()['error']['code'], 'idempotency_conflict')
        with self.SessionLocal() as session:
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdayPaymentFact)), 1
            )

    def test_new_manual_payment_requires_fixed_ten_thousand_tenge(self) -> None:
        response = self.client.post(
            '/api/v1/admin/birthday-requests/request-one/manual-payments',
            json={
                'amountKzt': 20000,
                'paymentKind': 'initial_deposit',
                'method': 'cash',
                'idempotencyKey': 'payment-wrong-fixed-amount',
            },
        )

        self.assertEqual(response.status_code, 422)
        with self.SessionLocal() as session:
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayPaymentFact)), 0)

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
