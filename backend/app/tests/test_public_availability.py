from datetime import date, time
import unittest
from unittest.mock import Mock

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.exc import IntegrityError, OperationalError
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.database.session import get_db_session
from app.core.exceptions.http import DomainHTTPException
from app.db.models import Base
from app.db.models.birthday_booking_room import BirthdayBookingRoom
from app.db.models.birthday_booking_slot import BirthdayBookingSlot
from app.db.models.birthday_package import BirthdayPackage
from app.db.models.birthday_slot_reservation import BirthdaySlotReservation
from app.db.models.branch import Branch
from app.main import app
from app.modules.public_availability.service import PublicAvailabilityService


class PublicAvailabilityEndpointTests(unittest.TestCase):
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
        with self.SessionLocal() as session:
            session.query(BirthdaySlotReservation).delete()
            session.query(BirthdayBookingRoom).delete()
            session.query(BirthdayBookingSlot).delete()
            session.query(BirthdayPackage).delete()
            session.query(Branch).delete()
            session.add_all(
                [
                    Branch(
                        id='branch-main', slug='branch-main', name='Main', city='Almaty',
                        address='Test', short_label='Main', working_hours='10:00-22:00',
                        description='Test', phone='+77070000000', whatsapp_phone='+77070000000',
                        hero_image_url=None, gallery_image_urls=[], facilities=[], display_order=1,
                        is_active=True,
                    ),
                    Branch(
                        id='branch-other', slug='branch-other', name='Other', city='Almaty',
                        address='Test', short_label='Other', working_hours='10:00-22:00',
                        description='Test', phone='+77070000001', whatsapp_phone='+77070000001',
                        hero_image_url=None, gallery_image_urls=[], facilities=[], display_order=2,
                        is_active=True,
                    ),
                    BirthdayPackage(
                        id='package-main', branch_id='branch-main', slug='package-main',
                        name='Party', price_from=55000, price_label='от 55 000 ₸',
                        guest_capacity_label='до 10 детей', description='Test', highlights=[],
                        image_url=None, is_featured=False, is_active=True, display_order=1,
                    ),
                    BirthdayPackage(
                        id='package-other', branch_id='branch-other', slug='package-other',
                        name='Other party', price_from=85000, price_label='от 85 000 ₸',
                        guest_capacity_label='до 10 детей', description='Test', highlights=[],
                        image_url=None, is_featured=False, is_active=True, display_order=1,
                    ),
                    BirthdayPackage(
                        id='package-unpriced', branch_id='branch-main', slug='package-unpriced',
                        name='Not priced', price_from=0, price_label='уточняется',
                        guest_capacity_label='уточняется', description='Test', highlights=[],
                        image_url=None, is_featured=False, is_active=True, display_order=2,
                    ),
                    BirthdayBookingRoom(
                        id='room-main-a', branch_id='branch-main', name='Room A', display_order=1,
                        is_active=True,
                    ),
                    BirthdayBookingRoom(
                        id='room-main-b', branch_id='branch-main', name='Room B', display_order=2,
                        is_active=True,
                    ),
                    BirthdayBookingRoom(
                        id='room-other', branch_id='branch-other', name='Other room', display_order=1,
                        is_active=True,
                    ),
                    BirthdayBookingSlot(
                        id='slot-morning', code='morning', starts_at=time(10), ends_at=time(14),
                        is_active=True,
                    ),
                    BirthdayBookingSlot(
                        id='slot-evening', code='evening', starts_at=time(18), ends_at=time(22),
                        is_active=True,
                    ),
                ]
            )
            session.commit()

    def test_date_contract_is_branch_scoped_and_contains_no_pii(self) -> None:
        with self.SessionLocal() as session:
            session.add_all(
                [
                    BirthdaySlotReservation(
                        id='reservation-booked', kind='booking', branch_id='branch-main',
                        booking_date=date(2099, 5, 15), room_id='room-main-a', slot_id='slot-morning',
                        package_id='package-main', price_kzt=55000, price_source='catalog_base',
                    ),
                    BirthdaySlotReservation(
                        id='reservation-blocked', kind='block', branch_id='branch-main',
                        booking_date=date(2099, 5, 15), room_id='room-main-b', slot_id='slot-evening',
                        note='Maintenance',
                    ),
                ]
            )
            session.commit()

        response = self.client.get(
            '/api/v1/public/availability',
            params={'branchId': 'branch-main', 'date': '2099-05-15'},
            headers={'X-Request-ID': 'availability-test-1'},
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.headers['X-Request-ID'], 'availability-test-1')
        body = response.json()
        self.assertEqual(body['branchId'], 'branch-main')
        self.assertEqual(body['date'], '2099-05-15')
        self.assertEqual(
            {(item['roomId'], item['slotId']): item['status'] for item in body['availability']},
            {
                ('room-main-a', 'slot-morning'): 'busy',
                ('room-main-a', 'slot-evening'): 'free',
                ('room-main-b', 'slot-morning'): 'free',
                ('room-main-b', 'slot-evening'): 'busy',
            },
        )
        self.assertEqual(
            [package['id'] for package in body['packages']],
            ['package-main', 'package-unpriced'],
        )
        self.assertEqual(body['packages'][0]['priceKzt'], 55000)
        self.assertEqual(body['packages'][0]['priceSource'], 'base')
        self.assertEqual(body['packages'][1]['priceKzt'], None)
        self.assertEqual(body['packages'][1]['priceSource'], None)
        self.assertNotIn('phone', response.text.lower())
        self.assertNotIn('customer', response.text.lower())
        self.assertNotIn('reservation', response.text.lower())

    def test_month_and_filters_are_supported(self) -> None:
        response = self.client.get(
            '/api/v1/public/availability',
            params=[
                ('branchId', 'branch-main'),
                ('month', '2099-05'),
                ('roomId', 'room-main-a'),
                ('slotId', 'slot-morning'),
                ('packageId', 'package-main'),
            ],
        )

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body['month'], '2099-05')
        self.assertIsNone(body['date'])
        self.assertEqual([room['id'] for room in body['rooms']], ['room-main-a'])
        self.assertEqual([slot['id'] for slot in body['slots']], ['slot-morning'])
        self.assertEqual(len(body['availability']), 31)

        unpriced = self.client.get(
            '/api/v1/public/availability',
            params={'branchId': 'branch-main', 'date': '2099-05-15', 'packageId': 'package-unpriced'},
        )
        self.assertEqual(unpriced.status_code, 200)
        self.assertEqual(unpriced.json()['packages'], [
            {'id': 'package-unpriced', 'name': 'Not priced', 'priceKzt': None, 'priceSource': None},
        ])

    def test_exactly_one_range_parameter_is_required(self) -> None:
        response = self.client.get('/api/v1/public/availability', params={'branchId': 'branch-main'})

        self.assertEqual(response.status_code, 422)
        self.assertEqual(response.json()['error']['code'], 'validation_error')

    def test_unconfigured_catalog_fails_closed(self) -> None:
        with self.SessionLocal() as session:
            session.query(BirthdayBookingRoom).delete()
            session.commit()

        response = self.client.get(
            '/api/v1/public/availability',
            params={'branchId': 'branch-main', 'date': '2099-05-15'},
        )

        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()['error']['code'], 'availability_unavailable')

    def test_active_cell_index_rejects_two_occupants(self) -> None:
        with self.SessionLocal() as session:
            session.add(
                BirthdaySlotReservation(
                    id='reservation-one', kind='block', branch_id='branch-main',
                    booking_date=date(2099, 5, 15), room_id='room-main-a', slot_id='slot-morning',
                )
            )
            session.commit()
            session.add(
                BirthdaySlotReservation(
                    id='reservation-two', kind='block', branch_id='branch-main',
                    booking_date=date(2099, 5, 15), room_id='room-main-a', slot_id='slot-morning',
                )
            )
            with self.assertRaises(IntegrityError):
                session.commit()
            session.rollback()


class PublicAvailabilityFailureTests(unittest.TestCase):
    def test_database_error_is_not_reported_as_free(self) -> None:
        session = Mock()
        session.scalar.side_effect = OperationalError('select', {}, RuntimeError('db down'))

        with self.assertRaises(DomainHTTPException) as context:
            PublicAvailabilityService(session).get(
                branch_id='branch-main',
                requested_date=date(2099, 5, 15),
                requested_month=None,
                room_ids=(),
                slot_ids=(),
                package_ids=(),
            )

        self.assertEqual(context.exception.status_code, 503)
        self.assertEqual(context.exception.code, 'availability_unavailable')
