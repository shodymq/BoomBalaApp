from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from datetime import date
import os
import threading
import unittest
from uuid import uuid4

from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker

from app.core.exceptions.http import DomainHTTPException
from app.db.models.birthday_booking import BirthdayBooking, BirthdaySlotBlock
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.branch import Branch
from app.db.models.admin_user import AdminUser
from app.modules.admin_auth.schemas import AdminCurrentUserResponse
from app.modules.admin_leads.branch_scope import AdminLeadAccess
from app.modules.birthday_bookings.schemas import BirthdayBookingConfirmRequest, BirthdaySlotBlockRequest
from app.modules.birthday_bookings.service import BirthdayBookingService


POSTGRES_URL = os.getenv('BIRTHDAY_BOOKING_POSTGRES_URL')


@unittest.skipUnless(POSTGRES_URL, 'set BIRTHDAY_BOOKING_POSTGRES_URL for PostgreSQL booking proof')
class BirthdayBookingPostgresConcurrencyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(POSTGRES_URL, pool_size=4, max_overflow=0, pool_pre_ping=True)
        cls.SessionLocal = sessionmaker(bind=cls.engine, class_=Session, expire_on_commit=False)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.engine.dispose()

    def setUp(self) -> None:
        with self.SessionLocal() as session:
            session.query(BirthdaySlotBlock).delete()
            session.query(BirthdayBooking).delete()
            session.query(BirthdayRequest).delete()
            session.query(AdminUser).delete()
            session.query(Branch).delete()
            session.add(
                Branch(
                    id='pg-branch-main', slug='pg-branch-main', name='PG Main', city='Almaty',
                    address='Test', short_label='PG', working_hours='10:00 - 22:00',
                    description='Test', phone='+77070000000', whatsapp_phone='+77070000000',
                    hero_image_url=None, gallery_image_urls=[], facilities=[], display_order=1,
                    is_active=True,
                )
            )
            session.add(
                AdminUser(
                    id='pg-admin', email='pg@example.com', full_name='PG Admin',
                    password_hash='test-hash', role='super_admin', branch_id=None, is_active=True,
                )
            )
            session.commit()

    def _access(self) -> AdminLeadAccess:
        return AdminLeadAccess(
            admin_user=AdminCurrentUserResponse(
                id='pg-admin', email='pg@example.com', full_name='PG Admin', role='super_admin'
            ),
            branch_id=None,
        )

    def _request(self, session: Session) -> BirthdayRequest:
        request = BirthdayRequest(
            id=uuid4().hex,
            branch_id='pg-branch-main', customer_name='PG', phone='+77070000000',
            status='new', source='postgres-test',
        )
        session.add(request)
        session.commit()
        return request

    def test_concurrent_confirmation_same_slot_is_one_success_and_one_conflict(self) -> None:
        with self.SessionLocal() as session:
            first = self._request(session)
            second = self._request(session)
        barrier = threading.Barrier(2)

        def confirm(request_id: str) -> str:
            with self.SessionLocal() as session:
                barrier.wait(timeout=10)
                try:
                    BirthdayBookingService(session=session).confirm(
                        BirthdayBookingConfirmRequest(
                            requestId=request_id,
                            bookingDate=date(2027, 5, 15),
                            roomId=1,
                            slotCode='10_14',
                        ),
                        access=self._access(),
                    )
                    return 'success'
                except DomainHTTPException as exc:
                    return f'{exc.status_code}:{exc.code}'

        with ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(confirm, (first.id, second.id)))
        self.assertEqual(results.count('success'), 1)
        self.assertEqual(sum(result.startswith('409:') for result in results), 1)
        with self.SessionLocal() as session:
            self.assertEqual(session.query(BirthdayBooking).count(), 1)

    def test_postgres_constraint_supports_all_twelve_daily_slots_and_separate_block(self) -> None:
        with self.SessionLocal() as session:
            requests = [self._request(session) for _ in range(12)]
        for index, request in enumerate(requests):
            with self.SessionLocal() as session:
                BirthdayBookingService(session=session).confirm(
                    BirthdayBookingConfirmRequest(
                        requestId=request.id,
                        bookingDate=date(2027, 5, 15),
                        roomId=(index % 4) + 1,
                        slotCode=('10_14', '14_18', '18_22')[index // 4],
                    ),
                    access=self._access(),
                )
        with self.SessionLocal() as session:
            service = BirthdayBookingService(session=session)
            block = service.block_slot(
                BirthdaySlotBlockRequest(
                    branchId='pg-branch-main', bookingDate=date(2027, 5, 15),
                    roomId=1, slotCode='10_14', reason='Maintenance',
                ),
                access=self._access(),
            )
            self.assertIsNotNone(session.get(BirthdaySlotBlock, block.id))
            self.assertEqual(session.query(BirthdayBooking).count(), 12)

    def test_concurrent_confirmation_and_manual_block_both_remain_auditable(self) -> None:
        """The branch lock serializes the race without losing either fact."""
        with self.SessionLocal() as session:
            request = self._request(session)
        barrier = threading.Barrier(2)

        def confirm() -> str:
            with self.SessionLocal() as session:
                barrier.wait(timeout=10)
                try:
                    BirthdayBookingService(session=session).confirm(
                        BirthdayBookingConfirmRequest(
                            requestId=request.id,
                            bookingDate=date(2027, 5, 15),
                            roomId=2,
                            slotCode='14_18',
                        ),
                        access=self._access(),
                    )
                    return 'booking'
                except DomainHTTPException as exc:
                    return f'{exc.status_code}:{exc.code}'

        def block() -> str:
            with self.SessionLocal() as session:
                barrier.wait(timeout=10)
                try:
                    BirthdayBookingService(session=session).block_slot(
                        BirthdaySlotBlockRequest(
                            branchId='pg-branch-main',
                            bookingDate=date(2027, 5, 15),
                            roomId=2,
                            slotCode='14_18',
                            reason='Maintenance',
                        ),
                        access=self._access(),
                    )
                    return 'block'
                except DomainHTTPException as exc:
                    return f'{exc.status_code}:{exc.code}'

        with ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(lambda fn: fn(), (confirm, block)))
        self.assertIn(
            sorted(results),
            [
                ['409:birthday_slot_blocked', 'block'],
                ['block', 'booking'],
            ],
        )
        with self.SessionLocal() as session:
            self.assertEqual(session.query(BirthdaySlotBlock).count(), 1)
            self.assertLessEqual(session.query(BirthdayBooking).count(), 1)
