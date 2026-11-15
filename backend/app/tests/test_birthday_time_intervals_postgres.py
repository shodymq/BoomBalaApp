"""Free-time birthday windows on real PostgreSQL: the room exclusion constraint is the authority.

Run against a disposable database:
    DATABASE_URL=... alembic upgrade head
    BIRTHDAY_INTERVAL_POSTGRES_URL=postgresql+psycopg://... python -m unittest app.tests.test_birthday_time_intervals_postgres
"""

from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, date, datetime, time, timedelta
import os
import unittest
from zoneinfo import ZoneInfo

from sqlalchemy import create_engine, select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, sessionmaker

from app.db.models.admin_user import AdminUser
from app.db.models.birthday_booking_room import BirthdayBookingRoom
from app.db.models.birthday_booking_slot import BirthdayBookingSlot
from app.db.models.birthday_package import BirthdayPackage
from app.db.models.birthday_payment_fact import BirthdayPaymentFact
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.birthday_slot_reservation import BirthdaySlotReservation
from app.db.models.branch import Branch
from app.modules.admin_auth.schemas import AdminCurrentUserResponse
from app.modules.admin_leads.branch_scope import AdminLeadAccess
from app.modules.birthday_bookings.schemas import (
    BirthdayBookingConfirmRequest,
    BirthdayReservationRescheduleRequest,
    BirthdayReservationReleaseRequest,
)
from app.modules.birthday_bookings.payment_schemas import BirthdayManualPaymentRequest
from app.modules.birthday_bookings.schemas import BirthdayStaffRequestCreate, BirthdaySlotBlockRequest
from app.modules.birthday_bookings.service import BirthdayBookingService


POSTGRES_URL = os.getenv('BIRTHDAY_INTERVAL_POSTGRES_URL')
ACCESS = AdminLeadAccess(
    admin_user=AdminCurrentUserResponse(
        id='iv-admin', email='iv-booking@example.com', full_name='IV Admin', role='super_admin',
    ),
    branch_id=None,
)
BOOKING_DAY = date(2099, 5, 15)
REQUEST_COUNT = 40


@unittest.skipUnless(POSTGRES_URL, 'BIRTHDAY_INTERVAL_POSTGRES_URL is not set')
class BirthdayTimeIntervalPostgresTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(POSTGRES_URL, pool_size=24, max_overflow=8, pool_pre_ping=True)
        cls.SessionLocal = sessionmaker(
            bind=cls.engine, autoflush=False, autocommit=False, expire_on_commit=False, class_=Session,
        )
        cls._clear()
        cls._seed()

    @classmethod
    def _seed(cls) -> None:
            with cls.SessionLocal() as session:
                session.add(Branch(
                    id='iv-branch', slug='iv-branch', name='IV', city='Almaty', address='Test',
                    short_label='IV', working_hours='10:00-22:00', description='Test', phone='+77070000000',
                    whatsapp_phone='+77070000000', gallery_image_urls=[], facilities=[], display_order=1,
                    is_active=True,
                ))
                session.commit()
                session.add_all([
                    AdminUser(id='iv-admin', email='iv-booking@example.com', full_name='IV Admin',
                              password_hash='test', role='super_admin', is_active=True),
                    AdminUser(id='iv-manager-a', email='manager-a@iv.example', full_name='Manager A',
                              password_hash='test', role='sales_manager', branch_id=None, is_active=True),
                    AdminUser(id='iv-manager-b', email='manager-b@iv.example', full_name='Manager B',
                              password_hash='test', role='sales_manager', branch_id=None, is_active=True),
                    BirthdayPackage(id='iv-package', branch_id='iv-branch', slug='iv-package', name='IV',
                                    price_from=55000, price_label='test', guest_capacity_label='test',
                                    description='Test', highlights=[], is_featured=False, is_active=True,
                                    display_order=1),
                    BirthdayBookingRoom(id='iv-room-a', branch_id='iv-branch', name='Room A',
                                        display_order=1, is_active=True),
                    BirthdayBookingRoom(id='iv-room-b', branch_id='iv-branch', name='Room B',
                                        display_order=2, is_active=True),
                    # Catalog slots must satisfy the same four-hour, whole-hour invariant as free-time starts.
                    BirthdayBookingSlot(id='iv-slot', code='iv-slot', starts_at=time(10), ends_at=time(14),
                                        is_active=True),
                    BirthdayBookingSlot(id='iv-slot-quarter', code='iv-slot-quarter', starts_at=time(14, 15), ends_at=time(18, 15),
                                        is_active=True),
                    BirthdayBookingSlot(id='iv-slot-long', code='iv-slot-long', starts_at=time(10), ends_at=time(15),
                                        is_active=True),
                ])
                session.flush()
                session.add_all([
                    BirthdayRequest(id=f'iv-request-{index}', branch_id='iv-branch',
                                    birthday_package_id='iv-package', customer_name=f'Parent {index}',
                                    phone=f'+77071{index:05d}', status='new', source='test')
                    for index in range(REQUEST_COUNT)
                ])
                session.flush()
                session.add_all([
                    BirthdayPaymentFact(
                        birthday_request_id=f'iv-request-{index}', amount_kzt=20000, method='cash',
                        received_at=datetime(2099, 1, 1, 10, tzinfo=UTC), recorded_by_admin_id='iv-admin',
                        source='manager_manual', idempotency_key=f'iv-payment-{index:03d}',
                        request_hash='b' * 64,
                    )
                    for index in range(REQUEST_COUNT)
                ])
                session.commit()

    @classmethod
    def tearDownClass(cls) -> None:
        cls._clear()
        cls.engine.dispose()

    @classmethod
    def _clear(cls) -> None:
        with cls.SessionLocal() as session:
            session.execute(text(
                'TRUNCATE TABLE birthday_booking_audit, birthday_booking_commands, '
                'birthday_slot_reservations, birthday_payment_facts, birthday_requests, '
                'birthday_booking_rooms, birthday_booking_slots, birthday_packages, admin_users, '
                'branches CASCADE'
            ))
            session.commit()

    def _confirm(self, request_index: int, *, room: str = 'iv-room-a', start: str = '13:00',
                 key: str | None = None):
        with self.SessionLocal() as session:
            try:
                result = BirthdayBookingService(session).confirm(
                    BirthdayBookingConfirmRequest(
                        requestId=f'iv-request-{request_index}',
                        bookingDate=BOOKING_DAY.isoformat(),
                        roomId=room,
                        startTime=start,
                        packageId='iv-package',
                        agreedPriceKzt=180000,
                        idempotencyKey=key or f'iv-confirm-{request_index:03d}-{start}-{room}',
                    ),
                    access=ACCESS,
                )
                return ('ok', result)
            except Exception as exc:  # the domain code is what the test asserts
                return (getattr(exc, 'code', 'unexpected'), getattr(exc, 'status_code', None))

    def _confirm_slot(self, request_index: int, slot_id: str, *, key: str | None = None):
        with self.SessionLocal() as session:
            try:
                result = BirthdayBookingService(session).confirm(
                    BirthdayBookingConfirmRequest(
                        requestId=f'iv-request-{request_index}',
                        bookingDate=BOOKING_DAY.isoformat(),
                        roomId='iv-room-a',
                        slotId=slot_id,
                        packageId='iv-package',
                        agreedPriceKzt=180000,
                        idempotencyKey=key or f'iv-confirm-slot-{request_index:03d}-{slot_id}',
                    ),
                    access=ACCESS,
                )
                return ('ok', result)
            except Exception as exc:
                return (getattr(exc, 'code', 'unexpected'), getattr(exc, 'status_code', None))

    def _reservations(self, room: str) -> list[BirthdaySlotReservation]:
        with self.SessionLocal() as session:
            return list(session.scalars(
                select(BirthdaySlotReservation).where(
                    BirthdaySlotReservation.room_id == room,
                    BirthdaySlotReservation.released_at.is_(None),
                )
            ).all())

    def _clear_reservations(self) -> None:
        with self.SessionLocal() as session:
            session.execute(text('DELETE FROM birthday_slot_reservations'))
            session.commit()

    def setUp(self) -> None:
        # Each test starts from a fresh seed: confirmed requests and their idempotent commands must not leak across tests.
        self._clear()
        self._seed()

    def test_one_four_hour_window_is_stored_with_business_timezone(self) -> None:
        outcome, _ = self._confirm(0, start='13:00')
        self.assertEqual(outcome, 'ok')
        (row,) = self._reservations('iv-room-a')
        self.assertEqual(row.starts_at.astimezone(UTC), datetime(2099, 5, 15, 8, 0, tzinfo=UTC))
        self.assertEqual(row.ends_at - row.starts_at, timedelta(hours=4))
        self.assertIsNone(row.slot_id)

    def test_identical_partial_and_containing_windows_are_refused(self) -> None:
        self.assertEqual(self._confirm(0, start='13:00')[0], 'ok')  # occupies 13:00-17:00
        for index, start in [(1, '13:00'), (2, '12:00'), (3, '15:00'), (4, '16:00')]:
            with self.subTest(start=start):
                outcome, status = self._confirm(index, start=start)
                self.assertEqual((outcome, status), ('time_conflict', 409))

    def test_adjacent_window_without_buffer_is_allowed(self) -> None:
        self.assertEqual(self._confirm(0, start='10:00')[0], 'ok')  # 10:00-14:00
        self.assertEqual(self._confirm(1, start='14:00')[0], 'ok')  # 14:00-18:00 touches, no overlap

    def test_different_rooms_run_at_the_same_time(self) -> None:
        self.assertEqual(self._confirm(0, room='iv-room-a', start='13:00')[0], 'ok')
        self.assertEqual(self._confirm(1, room='iv-room-b', start='13:00')[0], 'ok')

    def test_outside_working_hours_and_bad_steps_are_refused(self) -> None:
        self.assertEqual(self._confirm(0, start='21:00'), ('outside_working_hours', 409))
        self.assertEqual(self._confirm(1, start='09:00'), ('outside_working_hours', 409))
        self.assertEqual(self._confirm(2, start='10:07')[0], 'invalid_start_time')
        self.assertEqual(self._confirm(3, start='14:15')[0], 'invalid_start_time')
        self.assertEqual(self._confirm(4, start='14:30')[0], 'invalid_start_time')

    def test_slot_id_cannot_bypass_whole_hour_or_duration_validation(self) -> None:
        self.assertEqual(self._confirm_slot(0, 'iv-slot-quarter')[0], 'invalid_start_time')
        self.assertEqual(self._confirm_slot(1, 'iv-slot-long')[0], 'invalid_booking_duration')
        block = BirthdaySlotBlockRequest(
            branchId='iv-branch', bookingDate=BOOKING_DAY, roomId='iv-room-a',
            slotId='iv-slot-quarter', reason='invalid slot proof', idempotencyKey='iv-block-quarter',
        )
        with self.SessionLocal() as session:
            with self.assertRaises(Exception) as refused:
                BirthdayBookingService(session).block(block, access=ACCESS)
        self.assertEqual(getattr(refused.exception, 'code', None), 'invalid_start_time')

    def test_twenty_parallel_attempts_leave_one_occupant(self) -> None:
        with ThreadPoolExecutor(max_workers=20) as executor:
            results = list(executor.map(lambda i: self._confirm(i, start='14:00'), range(20)))
        outcomes = [outcome for outcome, _ in results]
        self.assertEqual(outcomes.count('ok'), 1, outcomes)
        self.assertEqual(outcomes.count('time_conflict'), 19, outcomes)
        self.assertEqual(len(self._reservations('iv-room-a')), 1)

    def test_database_constraint_refuses_overlap_even_without_the_service(self) -> None:
        self.assertEqual(self._confirm(0, start='13:00')[0], 'ok')
        with self.SessionLocal() as session:
            session.add(BirthdaySlotReservation(
                kind='block', branch_id='iv-branch', booking_date=BOOKING_DAY, room_id='iv-room-a',
                starts_at=datetime(2099, 5, 15, 14, 0, tzinfo=ZoneInfo('Asia/Almaty')), ends_at=datetime(2099, 5, 15, 15, 0, tzinfo=ZoneInfo('Asia/Almaty')), occupied_ends_at=datetime(2099, 5, 15, 15, 0, tzinfo=ZoneInfo('Asia/Almaty')),
                note='raw insert',
            ))
            with self.assertRaises(IntegrityError):
                session.commit()
            session.rollback()

    def test_cancel_frees_the_time_and_keeps_history(self) -> None:
        outcome, reservation = self._confirm(0, start='13:00')
        self.assertEqual(outcome, 'ok')
        self.assertEqual(self._confirm(1, start='13:00')[0], 'time_conflict')
        with self.SessionLocal() as session:
            BirthdayBookingService(session).release(
                reservation.id,
                BirthdayReservationReleaseRequest(idempotencyKey='iv-release-000001'),
                access=ACCESS,
            )
        self.assertEqual(self._confirm(1, start='13:00')[0], 'ok')
        with self.SessionLocal() as session:
            kept = session.scalar(select(BirthdaySlotReservation).where(BirthdaySlotReservation.id == reservation.id))
            self.assertIsNotNone(kept, 'released rows are kept as history')
            self.assertIsNotNone(kept.released_at)

    def _reschedule(self, reservation_id: str, start: str, key: str, *, room: str | None = None):
        with self.SessionLocal() as session:
            try:
                result = BirthdayBookingService(session).reschedule(
                    reservation_id,
                    BirthdayReservationRescheduleRequest(idempotencyKey=key, startTime=start, roomId=room),
                    access=ACCESS,
                )
                return ('ok', result)
            except Exception as exc:
                return (getattr(exc, 'code', 'unexpected'), getattr(exc, 'status_code', None))

    def test_reschedule_frees_the_old_window_and_may_overlap_itself(self) -> None:
        outcome, reservation = self._confirm(0, start='13:00')
        self.assertEqual(outcome, 'ok')
        # Shift by one hour: overlaps its own old window, which must not count as a conflict.
        self.assertEqual(self._reschedule(reservation.id, '14:00', 'iv-move-000001')[0], 'ok')
        (row,) = self._reservations('iv-room-a')
        self.assertEqual(row.starts_at.astimezone(UTC), datetime(2099, 5, 15, 9, 0, tzinfo=UTC))
        # 10:00-14:00 only touches the moved 14:00-18:00 window, so it is allowed; a 13:00 start overlaps it.
        self.assertEqual(self._confirm(1, start='13:00')[0], 'time_conflict')
        self.assertEqual(self._confirm(2, start='10:00')[0], 'ok')

    def test_reschedule_into_another_booking_is_refused(self) -> None:
        self.assertEqual(self._confirm(0, start='10:00')[0], 'ok')   # 10:00-14:00
        outcome, moved = self._confirm(1, start='15:00')             # 15:00-19:00
        self.assertEqual(outcome, 'ok')
        self.assertEqual(self._reschedule(moved.id, '13:00', 'iv-move-000002')[0], 'time_conflict')

    def test_reschedule_replay_with_the_same_key_changes_nothing_twice(self) -> None:
        outcome, reservation = self._confirm(0, start='13:00')
        self.assertEqual(outcome, 'ok')
        first = self._reschedule(reservation.id, '14:00', 'iv-move-000003')
        second = self._reschedule(reservation.id, '14:00', 'iv-move-000003')
        self.assertEqual((first[0], second[0]), ('ok', 'ok'))
        self.assertEqual(first[1].startsAt, second[1].startsAt)
        self.assertEqual(len(self._reservations('iv-room-a')), 1)

    def test_timeline_shows_intervals_and_hides_client_contacts_from_operators(self) -> None:
        self.assertEqual(self._confirm(0, start='14:00')[0], 'ok')
        operator = AdminLeadAccess(
            admin_user=AdminCurrentUserResponse(
                id='iv-operator', email='iv-operator@example.com', full_name='Operator',
                role='operator', branch_id='iv-branch',
            ),
            branch_id='iv-branch',
        )
        with self.SessionLocal() as session:
            view = BirthdayBookingService(session).timeline(
                branch_id='iv-branch', booking_date=BOOKING_DAY, access=operator,
            )
        booked = [item for item in view.reservations if item.roomId == 'iv-room-a']
        self.assertEqual(len(booked), 1)
        self.assertEqual(booked[0].startsAt.astimezone(UTC), datetime(2099, 5, 15, 9, 0, tzinfo=UTC))
        self.assertEqual(booked[0].endsAt - booked[0].startsAt, timedelta(hours=4))
        self.assertIsNone(booked[0].customerPhone)
        self.assertIsNone(booked[0].customerName)

    def _manager(self, staff_id: str, email: str) -> AdminLeadAccess:
        return AdminLeadAccess(
            admin_user=AdminCurrentUserResponse(
                id=staff_id, email=email, full_name=staff_id, role='sales_manager',
            ),
            branch_id=None,
        )

    def _new_request(self, staff: AdminLeadAccess, phone: str) -> str:
        with self.SessionLocal() as session:
            created = BirthdayBookingService(session).create_staff_request(
                BirthdayStaffRequestCreate(
                    branchId='iv-branch', packageId='iv-package', customerName='Client',
                    phone=phone, guestCount=20, idempotencyKey=f'iv-create-{phone}',
                ),
                access=staff,
            )
        return created.id

    def _prepay(self, staff: AdminLeadAccess, request_id: str, key: str) -> None:
        with self.SessionLocal() as session:
            BirthdayBookingService(session).record_manual_payment(
                request_id,
                BirthdayManualPaymentRequest(amountKzt=20000, method='cash', idempotencyKey=key),
                access=staff,
            )

    def _confirm_as(self, staff: AdminLeadAccess, request_id: str, start: str, key: str):
        with self.SessionLocal() as session:
            try:
                result = BirthdayBookingService(session).confirm(
                    BirthdayBookingConfirmRequest(
                        requestId=request_id, bookingDate=BOOKING_DAY.isoformat(), roomId='iv-room-a',
                        startTime=start, packageId='iv-package', agreedPriceKzt=180000, idempotencyKey=key,
                    ),
                    access=staff,
                )
                return ('ok', result)
            except Exception as exc:
                return (getattr(exc, 'code', 'unexpected'), getattr(exc, 'status_code', None))

    def test_two_managers_scenario_prepayment_then_conflict_then_cancel(self) -> None:
        manager_a = self._manager('iv-manager-a', 'manager-a@iv.example')
        manager_b = self._manager('iv-manager-b', 'manager-b@iv.example')
        request_a = self._new_request(manager_a, '+77071000001')
        request_b = self._new_request(manager_b, '+77071000002')

        # No prepayment, no confirmation: the booking must not be created.
        self.assertEqual(self._confirm_as(manager_a, request_a, '14:00', 'iv-scn-a-000001')[0], 'birthday_prepayment_required')

        self._prepay(manager_a, request_a, 'iv-pay-a-000001')
        outcome, booking = self._confirm_as(manager_a, request_a, '14:00', 'iv-scn-a-000002')
        self.assertEqual(outcome, 'ok')

        self._prepay(manager_b, request_b, 'iv-pay-b-000001')
        self.assertEqual(self._confirm_as(manager_b, request_b, '16:00', 'iv-scn-b-000001'), ('time_conflict', 409))

        # Manager A cancels; the room is free for manager B's 16:00-20:00.
        with self.SessionLocal() as session:
            BirthdayBookingService(session).release(
                booking.id, BirthdayReservationReleaseRequest(idempotencyKey='iv-scn-release-1'), access=manager_a,
            )
        self.assertEqual(self._confirm_as(manager_b, request_b, '16:00', 'iv-scn-b-000002')[0], 'ok')

    def test_free_time_block_is_refused_over_a_booking(self) -> None:
        manager_a = self._manager('iv-manager-a', 'manager-a@iv.example')
        request_a = self._new_request(manager_a, '+77071000003')
        self._prepay(manager_a, request_a, 'iv-pay-a-000002')
        self.assertEqual(self._confirm_as(manager_a, request_a, '13:00', 'iv-scn-a-000003')[0], 'ok')
        block = BirthdaySlotBlockRequest(
            branchId='iv-branch', bookingDate=BOOKING_DAY, roomId='iv-room-a',
            startTime='15:00', reason='maintenance', idempotencyKey='iv-block-000001',
        )
        # Sales managers may not block rooms at all (BLOCK_ROLES); the refusal is the authorization error.
        with self.SessionLocal() as session:
            with self.assertRaises(Exception) as refused:
                BirthdayBookingService(session).block(block, access=manager_a)
            self.assertEqual(getattr(refused.exception, 'code', None), 'authorization_required')
        with self.SessionLocal() as session:
            try:
                BirthdayBookingService(session).block(block, access=ACCESS)
                outcome = 'ok'
            except Exception as exc:
                outcome = getattr(exc, 'code', 'unexpected')
        self.assertEqual(outcome, 'time_conflict')

    def test_nonzero_buffer_is_rejected_for_current_release(self) -> None:
        with self.SessionLocal() as session:
            session.execute(text("UPDATE branches SET booking_buffer_minutes = 30 WHERE id = 'iv-branch'"))
            session.commit()
        self.assertEqual(self._confirm(0, start='10:00')[0], 'booking_buffer_not_supported')
