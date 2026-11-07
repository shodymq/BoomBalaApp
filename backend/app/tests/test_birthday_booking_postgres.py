"""Concurrency proof for the canonical booking writer.

Run against a disposable PostgreSQL database with:
    DATABASE_URL=postgresql+psycopg://... alembic upgrade head
    BIRTHDAY_BOOKING_POSTGRES_URL=postgresql+psycopg://... python -m unittest ...
"""

from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, time
import os
import unittest

from sqlalchemy import create_engine, event, func, select, text
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.exc import DBAPIError
from sqlalchemy.engine import make_url
from threading import Barrier

from app.core.exceptions.http import DomainHTTPException
from app.db.models.birthday_refund_fact import BirthdayRefundFact
from app.db.models.birthday_refund_audit import BirthdayRefundAudit
from app.modules.birthday_bookings.payment_schemas import BirthdayManualRefundRequest

from app.db.models.admin_user import AdminUser
from app.db.models.birthday_booking_audit import BirthdayBookingAudit
from app.db.models.birthday_booking_command import BirthdayBookingCommand
from app.db.models.birthday_booking_room import BirthdayBookingRoom
from app.db.models.birthday_booking_slot import BirthdayBookingSlot
from app.db.models.birthday_package import BirthdayPackage
from app.db.models.birthday_payment_fact import BirthdayPaymentFact
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.birthday_slot_reservation import BirthdaySlotReservation
from app.db.models.branch import Branch
from app.db.repositories.lead_inbox_repository import LeadInboxRepository
from app.modules.admin_auth.schemas import AdminCurrentUserResponse
from app.modules.admin_leads.branch_scope import AdminLeadAccess
from app.modules.admin_leads.schemas import AdminLeadStatusUpdateRequest
from app.modules.admin_leads.service import AdminLeadInboxService
from app.modules.birthday_bookings.schemas import (
    BirthdayBookingConfirmRequest,
    BirthdayReservationReleaseRequest,
    BirthdaySlotBlockRequest,
)
from app.modules.birthday_bookings.service import BirthdayBookingService


POSTGRES_URL = os.getenv('BIRTHDAY_BOOKING_POSTGRES_URL')


@unittest.skipUnless(
    POSTGRES_URL,
    'set BIRTHDAY_BOOKING_POSTGRES_URL to run the PostgreSQL race test',
)
class BirthdayBookingPostgresRaceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        target = make_url(POSTGRES_URL)
        if target.database != 'birthday_booking_lockproof' or target.host not in {'localhost', '127.0.0.1', '::1'}:
            raise RuntimeError(
                'PostgreSQL booking race tests only run against the local birthday_booking_lockproof database'
            )
        cls.engine = create_engine(POSTGRES_URL, pool_size=12, max_overflow=4, pool_pre_ping=True)
        cls.SessionLocal = sessionmaker(
            bind=cls.engine,
            autoflush=False,
            autocommit=False,
            expire_on_commit=False,
            class_=Session,
        )
        cls._clear()
        with cls.SessionLocal() as session:
            session.add(
                Branch(
                    id='pg-branch', slug='pg-branch', name='PG', city='Almaty',
                    address='Test', short_label='PG', working_hours='10:00-22:00',
                    description='Test', phone='+77070000000', whatsapp_phone='+77070000000',
                    gallery_image_urls=[], facilities=[], display_order=1, is_active=True,
                    booking_buffer_minutes=30,
                )
            )
            session.commit()
            session.add_all(
                [
                    AdminUser(
                        id='pg-admin', email='pg-booking@example.com', full_name='PG Admin',
                        password_hash='test', role='super_admin', is_active=True,
                    ),
                    BirthdayPackage(
                        id='pg-package', branch_id='pg-branch', slug='pg-package', name='PG',
                        price_from=55000, price_label='test', guest_capacity_label='test',
                        description='Test', highlights=[], is_featured=False, is_active=True,
                        display_order=1,
                    ),
                    BirthdayBookingRoom(
                        id='pg-room', branch_id='pg-branch', name='PG room',
                        display_order=1, is_active=True,
                    ),
                    BirthdayBookingSlot(
                        id='pg-slot', code='pg-slot', starts_at=time(10), ends_at=time(14),
                        is_active=True,
                    ),
                ]
            )
            session.flush()
            session.add_all(
                [
                    BirthdayRequest(
                        id=f'pg-request-{index}', branch_id='pg-branch',
                        birthday_package_id='pg-package', customer_name=f'Parent {index}',
                        phone=f'+77070000{index:03d}', status='new', source='test',
                    )
                    for index in range(10)
                ]
            )
            session.flush()
            session.add_all(
                [
                    BirthdayPaymentFact(
                        birthday_request_id=f'pg-request-{index}',
                        amount_kzt=10000,
                        payment_kind='initial_deposit',
                        method='cash',
                        received_at=datetime(2099, 1, 1, 10, tzinfo=UTC),
                        recorded_by_admin_id='pg-admin',
                        source='manager_manual',
                        idempotency_key=f'pg-payment-{index:02d}',
                        request_hash='a' * 64,
                    )
                    for index in range(10)
                ]
            )
            session.commit()

    @classmethod
    def tearDownClass(cls) -> None:
        cls._clear()
        cls.engine.dispose()

    @classmethod
    def _clear(cls) -> None:
        with cls.SessionLocal() as session:
            # The proof database is disposable. TRUNCATE bypasses row-level
            # append-only triggers while preserving those triggers for the
            # actual booking/payment assertions.
            session.execute(text(
                'TRUNCATE TABLE '
                'birthday_booking_audit, birthday_booking_commands, '
                'birthday_slot_reservations, birthday_payment_facts, '
                'birthday_requests, birthday_booking_rooms, birthday_booking_slots, '
                'birthday_packages, admin_users, branches CASCADE'
            ))
            session.commit()

    def test_admin_status_update_locks_branch_before_request(self) -> None:
        statements: list[str] = []

        def collect_locks(connection, cursor, statement, parameters, context, executemany):
            if 'for update' in statement.lower():
                statements.append(statement.lower())

        event.listen(self.engine, 'before_cursor_execute', collect_locks)
        access = AdminLeadAccess(
            admin_user=AdminCurrentUserResponse(
                id='pg-admin', email='pg-booking@example.com', full_name='PG Admin',
                role='super_admin',
            ),
            branch_id=None,
        )
        try:
            with self.SessionLocal() as session:
                response = AdminLeadInboxService(
                    repository=LeadInboxRepository(session),
                ).update_lead_status(
                    'pg-request-0', AdminLeadStatusUpdateRequest(status='contacted'),
                    access=access,
                )
                self.assertEqual(response.status, 'contacted')
        finally:
            event.remove(self.engine, 'before_cursor_execute', collect_locks)

        branch_lock_index = next(
            index for index, statement in enumerate(statements)
            if 'from branches' in statement
        )
        request_lock_index = next(
            index for index, statement in enumerate(statements)
            if 'from birthday_requests' in statement
        )
        self.assertLess(branch_lock_index, request_lock_index, statements)

    def test_concurrent_refunds_cannot_exceed_paid_and_are_immutable(self) -> None:
        access = AdminLeadAccess(admin_user=AdminCurrentUserResponse(
            id='pg-admin', email='pg-booking@example.com', full_name='PG Admin', role='super_admin',
        ), branch_id=None)
        with self.SessionLocal() as session:
            session.add(BirthdayRequest(
                id='pg-refund-request', branch_id='pg-branch', birthday_package_id='pg-package',
                customer_name='Refund Parent', phone='+77070000999', status='lost', source='test',
            ))
            session.flush()
            session.add(BirthdayPaymentFact(
                id='pg-refund-payment', birthday_request_id='pg-refund-request', amount_kzt=10000,
                payment_kind='initial_deposit', method='cash',
                received_at=datetime.now(UTC), recorded_by_admin_id='pg-admin',
                source='manager_manual', idempotency_key='pg-refund-payment', request_hash='a' * 64,
            ))
            session.commit()
        barrier = Barrier(2)

        def attempt(index):
            with self.SessionLocal() as session:
                barrier.wait(timeout=10)
                try:
                    return BirthdayBookingService(session).record_manual_refund(
                        'pg-refund-request', BirthdayManualRefundRequest(
                            amountKzt=6000, paymentFactId='pg-refund-payment', method='cash', reason='Already refunded',
                            idempotencyKey=f'pg-refund-race-{index}',
                        ), access=access,
                    ).id
                except DomainHTTPException as exc:
                    session.rollback()
                    return exc.code

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(attempt, range(2)))
        self.assertEqual(results.count('birthday_refund_exceeds_paid'), 1)
        with self.SessionLocal() as session:
            total = session.scalar(select(func.sum(BirthdayRefundFact.amount_kzt)).where(
                BirthdayRefundFact.birthday_request_id == 'pg-refund-request'))
            self.assertEqual(total, 6000)
            self.assertEqual(session.scalar(select(func.count()).select_from(BirthdayRefundAudit).where(
                BirthdayRefundAudit.birthday_request_id == 'pg-refund-request')), 1)
        for table in ('birthday_refund_facts', 'birthday_refund_audit'):
            for statement in (f"UPDATE {table} SET id = id", f"DELETE FROM {table}"):
                with self.SessionLocal() as session:
                    with self.assertRaises(DBAPIError) as failure:
                        session.execute(text(statement))
                    self.assertIn('append-only', str(failure.exception))
                    session.rollback()

    def test_z_release_and_confirm_race_uses_branch_first_locks(self) -> None:
        access = AdminLeadAccess(admin_user=AdminCurrentUserResponse(
            id='pg-admin', email='pg-booking@example.com', full_name='PG Admin', role='super_admin',
        ), branch_id=None)
        with self.SessionLocal() as session:
            session.add(BirthdayRequest(
                id='pg-release-confirm-request', branch_id='pg-branch',
                birthday_package_id='pg-package', customer_name='Race Parent',
                phone='+77070000888', status='new', source='test',
            ))
            session.flush()
            session.add(BirthdayPaymentFact(
                id='pg-release-confirm-payment', birthday_request_id='pg-release-confirm-request',
                amount_kzt=10000, payment_kind='initial_deposit', method='cash',
                received_at=datetime.now(UTC), recorded_by_admin_id='pg-admin',
                source='manager_manual', idempotency_key='pg-release-confirm-payment',
                request_hash='d' * 64,
            ))
            session.commit()
            booking = BirthdayBookingService(session).confirm(
                BirthdayBookingConfirmRequest(
                    requestId='pg-release-confirm-request', bookingDate='2099-05-16', roomId='pg-room',
                    slotId='pg-slot', packageId='pg-package', agreedPriceKzt=180000,
                    idempotencyKey='pg-release-confirm-seed',
                ),
                access=access,
            )
        barrier = Barrier(2)

        def release() -> str:
            with self.SessionLocal() as session:
                session.execute(text("SET statement_timeout = '5s'"))
                session.commit()
                barrier.wait(timeout=5)
                return BirthdayBookingService(session).release(
                    booking.id,
                    BirthdayReservationReleaseRequest(
                        idempotencyKey='pg-release-confirm-race', reason='race proof',
                    ),
                    access=access,
                ).status

        def confirm() -> str:
            with self.SessionLocal() as session:
                session.execute(text("SET statement_timeout = '5s'"))
                session.commit()
                barrier.wait(timeout=5)
                try:
                    return BirthdayBookingService(session).confirm(
                        BirthdayBookingConfirmRequest(
                            requestId='pg-release-confirm-request', bookingDate='2099-05-16', roomId='pg-room',
                            slotId='pg-slot', packageId='pg-package', agreedPriceKzt=180000,
                            idempotencyKey='pg-release-confirm-race-confirm',
                        ),
                        access=access,
                    ).status
                except DomainHTTPException as error:
                    session.rollback()
                    return error.code

        with ThreadPoolExecutor(max_workers=2) as executor:
            release_future = executor.submit(release)
            confirm_future = executor.submit(confirm)
            release_result = release_future.result(timeout=10)
            confirm_result = confirm_future.result(timeout=10)

        self.assertEqual(release_result, 'released')
        self.assertIn(confirm_result, {'request_already_booked', 'birthday_request_not_bookable'})

    def test_refund_cannot_reference_payment_from_another_request(self) -> None:
        with self.SessionLocal() as session:
            payment_id = session.scalar(select(BirthdayPaymentFact.id).where(
                BirthdayPaymentFact.idempotency_key == 'pg-payment-00'))
            session.add(BirthdayRefundFact(
                birthday_request_id='pg-request-1',
                payment_fact_id=payment_id,
                amount_kzt=1000,
                method='cash',
                refunded_at=datetime.now(UTC),
                recorded_by_admin_id='pg-admin',
                source='manager_manual',
                idempotency_key='pg-mismatched-refund',
                request_hash='c' * 64,
                reason='Constraint check',
            ))
            with self.assertRaises(DBAPIError):
                session.flush()
            session.rollback()

    def test_ten_concurrent_confirmations_leave_one_occupant(self) -> None:
        access = AdminLeadAccess(
            admin_user=AdminCurrentUserResponse(
                id='pg-admin', email='pg-booking@example.com', full_name='PG Admin',
                role='super_admin',
            ),
            branch_id=None,
        )

        def attempt(index: int) -> str:
            with self.SessionLocal() as session:
                try:
                    result = BirthdayBookingService(session).confirm(
                        BirthdayBookingConfirmRequest(
                            requestId=f'pg-request-{index}',
                            bookingDate='2099-05-15',
                            roomId='pg-room',
                            slotId='pg-slot',
                            packageId='pg-package',
                            agreedPriceKzt=180000,
                            idempotencyKey=f'pg-confirm-{index:02d}',
                        ),
                        access=access,
                    )
                    return result.status
                except Exception as exc:  # assertion below records exact domain result
                    return f'{getattr(exc, "code", "unexpected")}:{getattr(exc, "status_code", "unknown")}'

        with ThreadPoolExecutor(max_workers=10) as executor:
            results = list(executor.map(attempt, range(10)))

        self.assertEqual(results.count('confirmed'), 1, results)
        self.assertEqual(results.count('time_conflict:409'), 9, results)
        successful_index = results.index('confirmed')
        conflict_index = (successful_index + 1) % 10
        retry_payload = BirthdayBookingConfirmRequest(
            requestId=f'pg-request-{successful_index}',
            bookingDate='2099-05-15',
            roomId='pg-room',
            slotId='pg-slot',
            packageId='pg-package',
            agreedPriceKzt=180000,
            idempotencyKey=f'pg-confirm-{successful_index:02d}',
        )
        with self.SessionLocal() as session:
            retry = BirthdayBookingService(session).confirm(retry_payload, access=access)
            self.assertEqual(retry.status, 'confirmed')

            released = BirthdayBookingService(session).release(
                retry.id,
                BirthdayReservationReleaseRequest(
                    idempotencyKey='pg-release-01', reason='retry proof'
                ),
                access=access,
            )
            self.assertEqual(released.status, 'released')

            blocked = BirthdayBookingService(session).block(
                BirthdaySlotBlockRequest(
                    branchId='pg-branch', bookingDate='2099-05-15', roomId='pg-room',
                    slotId='pg-slot', reason='manual block proof', idempotencyKey='pg-block-01',
                ),
                access=access,
            )
            self.assertEqual(blocked.status, 'blocked')

            with self.assertRaises(Exception) as conflict:
                BirthdayBookingService(session).confirm(
                    BirthdayBookingConfirmRequest(
                        requestId=f'pg-request-{conflict_index}', bookingDate='2099-05-15', roomId='pg-room',
                        slotId='pg-slot', packageId='pg-package', agreedPriceKzt=180000,
                        idempotencyKey='pg-confirm-after-block',
                    ),
                    access=access,
                )
            self.assertEqual(getattr(conflict.exception, 'code', None), 'time_conflict')

            BirthdayBookingService(session).release(
                blocked.id,
                BirthdayReservationReleaseRequest(
                    idempotencyKey='pg-release-02', reason='block removed'
                ),
                access=access,
            )
            rebooked = BirthdayBookingService(session).confirm(
                BirthdayBookingConfirmRequest(
                    requestId=f'pg-request-{conflict_index}', bookingDate='2099-05-15', roomId='pg-room',
                    slotId='pg-slot', packageId='pg-package', agreedPriceKzt=180000,
                    idempotencyKey='pg-confirm-rebook',
                ),
                access=access,
            )
            self.assertEqual(rebooked.status, 'confirmed')

        with self.SessionLocal() as session:
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdaySlotReservation)), 3
            )
            self.assertEqual(
                session.scalar(select(func.count()).select_from(BirthdayBookingAudit)), 5
            )


if __name__ == '__main__':
    unittest.main()
