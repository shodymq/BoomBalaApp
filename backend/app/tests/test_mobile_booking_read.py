from datetime import date, datetime, time
import unittest
from zoneinfo import ZoneInfo

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.database.session import get_db_session
from app.db.models import Base
from app.db.models.admin_user import AdminUser
from app.db.models.birthday_booking_room import BirthdayBookingRoom
from app.db.models.birthday_booking_slot import BirthdayBookingSlot
from app.db.models.birthday_package import BirthdayPackage
from app.db.models.birthday_payment_fact import BirthdayPaymentFact
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.birthday_slot_reservation import BirthdaySlotReservation
from app.db.models.branch import Branch
from app.db.models.mobile_user import MobileUser
from app.main import app
from app.modules.mobile_auth.dependencies import get_current_mobile_user
from app.modules.mobile_auth.schemas import MobileCurrentUserResponse


def _almaty(day, hour):
    """Interval endpoints for seeded reservations: the same wall-clock hours the seeded slots use."""
    return datetime.combine(day, time(hour), tzinfo=ZoneInfo('Asia/Almaty'))


class MobileBookingReadTests(unittest.TestCase):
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

        cls.current_user = MobileCurrentUserResponse(
            id='mobile-parent-one', phone='+77070000001', email=None,
        )

        def override_get_current_mobile_user():
            return cls.current_user

        app.dependency_overrides[get_db_session] = override_get_db_session
        app.dependency_overrides[get_current_mobile_user] = override_get_current_mobile_user
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        app.dependency_overrides.clear()
        Base.metadata.drop_all(cls.engine)

    def setUp(self) -> None:
        with self.SessionLocal() as session:
            for model in (
                BirthdayPaymentFact, BirthdaySlotReservation, BirthdayRequest,
                BirthdayBookingRoom, BirthdayBookingSlot, BirthdayPackage,
                MobileUser, AdminUser, Branch,
            ):
                session.query(model).delete()
            session.add_all([
                Branch(
                    id='branch-parent', slug='branch-parent', name='Parent Branch', city='Almaty',
                    address='Test', short_label='Parent', working_hours='10:00-22:00',
                    description='Test', phone='+77070000000', whatsapp_phone='+77070000000',
                    gallery_image_urls=[], facilities=[], display_order=1, is_active=True,
                ),
                MobileUser(
                    id='mobile-parent-one', phone='+77070000001', is_active=True,
                ),
                MobileUser(
                    id='mobile-parent-two', phone='+77070000002', is_active=True,
                ),
                AdminUser(
                    id='admin-parent', email='parent-admin@example.com',
                    full_name='Parent Admin', password_hash='test', role='super_admin',
                    is_active=True,
                ),
                BirthdayPackage(
                    id='package-parent', branch_id='branch-parent', slug='package-parent',
                    name='Party', price_from=50000, price_label='test',
                    guest_capacity_label='test', description='Test', highlights=[],
                    is_featured=False, is_active=True, display_order=1,
                ),
                BirthdayBookingRoom(
                    id='room-parent', branch_id='branch-parent', name='Room',
                    display_order=1, is_active=True,
                ),
                BirthdayBookingSlot(
                    id='slot-parent', code='parent-slot', starts_at=time(10),
                    ends_at=time(14), is_active=True,
                ),
                BirthdayRequest(
                    id='request-parent-one', mobile_user_id='mobile-parent-one',
                    branch_id='branch-parent', birthday_package_id='package-parent',
                    customer_name='Parent One', phone='+77070000001', status='booked', source='test',
                ),
                BirthdayRequest(
                    id='request-parent-two', mobile_user_id='mobile-parent-two',
                    branch_id='branch-parent', birthday_package_id='package-parent',
                    customer_name='Parent Two', phone='+77070000002', status='booked', source='test',
                ),
                BirthdaySlotReservation(
                    id='reservation-parent-one', kind='booking', branch_id='branch-parent',
                    booking_date=date(2099, 5, 15), room_id='room-parent', slot_id='slot-parent', starts_at=_almaty(date(2099, 5, 15), 10), ends_at=_almaty(date(2099, 5, 15), 14), occupied_ends_at=_almaty(date(2099, 5, 15), 14),
                    birthday_request_id='request-parent-one', package_id='package-parent',
                    price_kzt=180000, price_source='manager_agreed',
                    created_at=datetime(2099, 1, 1),
                ),
            ])
            session.commit()
            session.add(BirthdayPaymentFact(
                id='payment-parent-one', birthday_request_id='request-parent-one',
                amount_kzt=20000, method='cash', received_at=datetime(2099, 1, 1),
                recorded_by_admin_id='admin-parent', source='manager_manual',
                idempotency_key='parent-payment-1', request_hash='x' * 64,
                created_at=datetime(2099, 1, 1),
            ))
            session.commit()

    def test_parent_sees_only_own_booking_and_manual_deposit_balance(self) -> None:
        response = self.client.get('/api/v1/mobile/me/bookings')
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body['total'], 1)
        self.assertEqual(body['items'][0]['bookingId'], 'reservation-parent-one')
        self.assertEqual(body['items'][0]['confirmedDepositAmountKzt'], 20000)
        self.assertEqual(body['items'][0]['balanceDueKzt'], 160000)
        self.assertEqual(body['items'][0]['status'], 'confirmed')

    def test_pending_lead_without_reservation_is_not_a_booking(self) -> None:
        with self.SessionLocal() as session:
            session.add(BirthdayRequest(
                id='request-pending', mobile_user_id='mobile-parent-one',
                branch_id='branch-parent', customer_name='Pending',
                phone='+77070000001', status='new', source='test',
            ))
            session.commit()
        response = self.client.get('/api/v1/mobile/me/bookings')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['total'], 1)

    def test_other_mobile_user_cannot_see_the_booking(self) -> None:
        self.__class__.current_user = MobileCurrentUserResponse(
            id='mobile-parent-two', phone='+77070000002', email=None,
        )
        response = self.client.get('/api/v1/mobile/me/bookings')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {'items': [], 'total': 0})
        self.__class__.current_user = MobileCurrentUserResponse(
            id='mobile-parent-one', phone='+77070000001', email=None,
        )
