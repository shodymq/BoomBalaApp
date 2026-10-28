"""Concurrency proof for the canonical booking writer.

Run against a disposable PostgreSQL database with:
    DATABASE_URL=postgresql+psycopg://... alembic upgrade head
    BIRTHDAY_BOOKING_POSTGRES_URL=postgresql+psycopg://... python -m unittest ...
"""

from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, time
import os
import unittest

from sqlalchemy import create_engine, func, select, text
from sqlalchemy.orm import Session, sessionmaker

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
from app.modules.admin_auth.schemas import AdminCurrentUserResponse
from app.modules.admin_leads.branch_scope import AdminLeadAccess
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
                        amount_kzt=20000,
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
                        requestId='pg-request-1', bookingDate='2099-05-15', roomId='pg-room',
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
                    requestId='pg-request-1', bookingDate='2099-05-15', roomId='pg-room',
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
