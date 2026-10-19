from __future__ import annotations

from datetime import date, timedelta
import unittest
from uuid import uuid4

from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.exceptions.http import DomainHTTPException
from app.db.models import Base
from app.db.models.birthday_booking import BirthdayBooking, BirthdaySlotBlock
from app.db.models.birthday_request import BirthdayRequest
from app.db.models.branch import Branch
from app.modules.admin_auth.schemas import AdminCurrentUserResponse
from app.modules.admin_leads.branch_scope import AdminLeadAccess
from app.modules.birthday_bookings.schemas import BirthdayBookingConfirmRequest, BirthdaySlotBlockRequest
from app.modules.birthday_bookings.service import BirthdayBookingService


BOOKING_DATE = date(2027, 5, 15)


def make_branch(branch_id: str) -> Branch:
    return Branch(
        id=branch_id,
        slug=branch_id,
        name=branch_id,
        city='Almaty',
        address='Test',
        short_label=branch_id,
        working_hours='10:00 - 22:00',
        description='Test branch',
        phone='+77070000000',
        whatsapp_phone='+77070000000',
        hero_image_url=None,
        gallery_image_urls=[],
        facilities=[],
        display_order=1,
        is_active=True,
    )


class BirthdayBookingServiceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.engine = create_engine(
            'sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool
        )
        cls.SessionLocal = sessionmaker(bind=cls.engine, class_=Session, expire_on_commit=False)
        Base.metadata.create_all(cls.engine)

    @classmethod
    def tearDownClass(cls) -> None:
        Base.metadata.drop_all(cls.engine)

    def setUp(self) -> None:
        with self.SessionLocal() as session:
            session.query(BirthdaySlotBlock).delete()
            session.query(BirthdayBooking).delete()
            session.query(BirthdayRequest).delete()
            session.query(Branch).delete()
            session.add_all([make_branch('branch-main'), make_branch('branch-other')])
            session.commit()

    def _access(self, role: str = 'super_admin', branch_id: str | None = None) -> AdminLeadAccess:
        return AdminLeadAccess(
            admin_user=AdminCurrentUserResponse(
                id='admin-' + uuid4().hex[:20],
                email='admin@example.com',
                full_name='Admin',
                role=role,
                branch_id=branch_id,
            ),
            branch_id=branch_id if role == 'operator' else None,
        )

    def _request(self, session: Session, branch_id: str, *, status: str = 'new') -> BirthdayRequest:
        request = BirthdayRequest(
            id=uuid4().hex,
            branch_id=branch_id,
            customer_name='Айжан',
            phone='+77070000000',
            status=status,
            source='test',
        )
        session.add(request)
        session.commit()
        return request

    def _confirm(self, request_id: str, room_id: int, slot_code: str, access: AdminLeadAccess | None = None):
        with self.SessionLocal() as session:
            service = BirthdayBookingService(session=session)
            return service.confirm(
                BirthdayBookingConfirmRequest(
                    requestId=request_id,
                    bookingDate=BOOKING_DATE,
                    roomId=room_id,
                    slotCode=slot_code,
                ),
                access=access or self._access(),
            )

    def test_twelve_slots_per_branch_and_adjacent_slots_are_independent(self) -> None:
        with self.SessionLocal() as session:
            requests = [self._request(session, 'branch-main') for _ in range(12)]
        for index, request in enumerate(requests):
            self._confirm(request.id, (index % 4) + 1, ('10_14', '14_18', '18_22')[index // 4])
        with self.SessionLocal() as session:
            self.assertEqual(session.query(BirthdayBooking).count(), 12)
            service = BirthdayBookingService(session=session)
            availability = service.availability(
                branch_id='branch-main', booking_date=BOOKING_DATE, access=self._access()
            )
            self.assertTrue(all(not item.available for item in availability.items))

            adjacent = self._request(session, 'branch-main')
            adjacent_two = self._request(session, 'branch-main')
        with self.SessionLocal() as session:
            service = BirthdayBookingService(session=session)
            service.confirm(
                BirthdayBookingConfirmRequest(
                    requestId=adjacent.id, bookingDate=BOOKING_DATE + timedelta(days=1),
                    roomId=1, slotCode='10_14',
                ),
                access=self._access(),
            )
            service.confirm(
                BirthdayBookingConfirmRequest(
                    requestId=adjacent_two.id, bookingDate=BOOKING_DATE + timedelta(days=1),
                    roomId=1, slotCode='14_18',
                ),
                access=self._access(),
            )
            self.assertEqual(session.query(BirthdayBooking).count(), 14)

    def test_confirmed_crm_status_does_not_occupy_until_booking_created(self) -> None:
        with self.SessionLocal() as session:
            request = self._request(session, 'branch-main', status='confirmed')
            service = BirthdayBookingService(session=session)
            availability = service.availability(
                branch_id='branch-main', booking_date=BOOKING_DATE, access=self._access()
            )
            self.assertTrue(availability.items[0].available)
        booking = self._confirm(request.id, 1, '10_14')
        self.assertEqual(booking.requestId, request.id)

    def test_manual_block_and_booking_are_independent_and_cancellation_keeps_block(self) -> None:
        with self.SessionLocal() as session:
            request = self._request(session, 'branch-main')
            service = BirthdayBookingService(session=session)
            booking = service.confirm(
                BirthdayBookingConfirmRequest(
                    requestId=request.id, bookingDate=BOOKING_DATE, roomId=1, slotCode='10_14'
                ),
                access=self._access(),
            )
            block = service.block_slot(
                BirthdaySlotBlockRequest(
                    branchId='branch-main', bookingDate=BOOKING_DATE, roomId=1,
                    slotCode='10_14', reason='Maintenance',
                ),
                access=self._access(),
            )
            service.cancel(booking.id, access=self._access())
            self.assertIsNotNone(session.get(BirthdaySlotBlock, block.id))
            session.commit()

        with self.SessionLocal() as session:
            another = self._request(session, 'branch-main')
        with self.assertRaises(DomainHTTPException) as context:
            self._confirm(another.id, 1, '10_14')
        self.assertEqual(context.exception.status_code, 409)
        self.assertEqual(context.exception.code, 'birthday_slot_blocked')

    def test_repeated_confirmation_is_idempotent_and_changed_slot_conflicts(self) -> None:
        with self.SessionLocal() as session:
            request = self._request(session, 'branch-main')
        first = self._confirm(request.id, 2, '14_18')
        retry = self._confirm(request.id, 2, '14_18')
        self.assertEqual(first.id, retry.id)
        with self.assertRaises(DomainHTTPException) as context:
            self._confirm(request.id, 2, '18_22')
        self.assertEqual(context.exception.status_code, 409)

    def test_operator_cannot_cross_branch(self) -> None:
        with self.SessionLocal() as session:
            request = self._request(session, 'branch-other')
        operator = self._access(role='operator', branch_id='branch-main')
        with self.assertRaises(DomainHTTPException) as context:
            self._confirm(request.id, 1, '10_14', access=operator)
        self.assertEqual(context.exception.status_code, 403)
        self.assertEqual(context.exception.code, 'branch_access_denied')

        with self.SessionLocal() as session:
            service = BirthdayBookingService(session=session)
            with self.assertRaises(DomainHTTPException) as availability_context:
                service.availability(
                    branch_id='branch-other', booking_date=BOOKING_DATE, access=operator
                )
        self.assertEqual(availability_context.exception.status_code, 403)

    def test_content_manager_cannot_confirm_or_block(self) -> None:
        with self.SessionLocal() as session:
            request = self._request(session, 'branch-main')
            service = BirthdayBookingService(session=session)
            with self.assertRaises(DomainHTTPException) as confirm_context:
                service.confirm(
                    BirthdayBookingConfirmRequest(
                        requestId=request.id, bookingDate=BOOKING_DATE, roomId=1, slotCode='10_14'
                    ),
                    access=self._access(role='content_manager'),
                )
        self.assertEqual(confirm_context.exception.status_code, 403)
