from __future__ import annotations

from datetime import UTC, date, datetime, time, timedelta
from math import ceil
from statistics import median
from typing import Callable

from sqlalchemy import select

from ...db.models.admin_user import AdminUser
from ...db.models.birthday_payment_fact import BirthdayPaymentFact
from ...db.models.birthday_refund_fact import BirthdayRefundFact
from ...db.models.birthday_slot_reservation import BirthdaySlotReservation
from ...db.models.birthday_request import BirthdayRequest
from ...db.models.birthday_request_audit import BirthdayRequestAudit
from ...db.models.branch import Branch
from ..birthday_bookings.payment_schemas import BirthdayManualPaymentFactResponse
from ..birthday_bookings.service import BirthdayBookingService
from ...core.time.business_time import BUSINESS_TIMEZONE
from ...core.exceptions.http import DomainHTTPException, NotFoundException
from ...db.repositories.lead_inbox_repository import LeadInboxRecord, LeadInboxRepository
from ..leads.constants import LEAD_TYPE_BIRTHDAY_REQUEST, LEAD_TYPE_CONTACT, LOST_REASONS
from .branch_scope import AdminLeadAccess
from .schemas import (
    AdminLeadBaseResponse,
    AdminLeadBranchSummary,
    AdminLeadDetailResponse,
    AdminBirthdayLeadDetailResponse,
    AdminLeadListQuery,
    AdminLeadListResponse,
    AdminLeadPackageSummary,
    AdminLeadStatusUpdateRequest,
    AdminBirthdayOperationsSummaryResponse,
    LeadInboxStatus,
    OwnerDashboardPeriod,
)

LEAD_STATUS_TRANSITIONS: dict[LeadInboxStatus, set[LeadInboxStatus]] = {
    'new': {'new', 'in_progress', 'closed'},
    'in_progress': {'in_progress', 'closed'},
    'closed': {'closed'},
}

BIRTHDAY_STATUS_TRANSITIONS: dict[LeadInboxStatus, set[LeadInboxStatus]] = {
    'new': {'new', 'contacted', 'lost'},
    'contacted': {'contacted', 'qualified', 'lost'},
    'qualified': {'qualified', 'lost'},
    'booked': {'booked', 'completed', 'cancelled'},
    # Legacy paid requests can be cancelled after manual review.
    'paid': {'paid', 'completed', 'cancelled'},
    'completed': {'completed'},
    'confirmed': {'confirmed', 'completed', 'cancelled'},
    'cancelled': {'cancelled'},
    # A lost lead can be reopened when the parent comes back. Historical
    # lost_at remains an audit timestamp; current lost_reason is cleared.
    'lost': {'lost', 'contacted', 'qualified'},
    # Legacy values remain readable and safely terminal/forward-compatible.
    'in_progress': {'in_progress', 'contacted', 'qualified', 'lost'},
    'closed': {'closed'},
}


class AdminLeadInboxService:
    def __init__(
        self,
        *,
        repository: LeadInboxRepository | None = None,
        now_provider: Callable[[], datetime] | None = None,
    ) -> None:
        self.repository = repository or LeadInboxRepository()
        self.now_provider = now_provider or (lambda: datetime.now(UTC))

    def list_leads(
        self,
        filters: AdminLeadListQuery,
        *,
        access: AdminLeadAccess,
    ) -> AdminLeadListResponse:
        self._validate_filters(filters)
        branch_id = access.resolve_requested_branch(filters.branchId)
        records = self.repository.list_records(
            q=filters.q,
            branch_id=branch_id,
            status=filters.status,
            created_from=filters.createdFrom,
            created_to=filters.createdTo,
            awaiting_contact=filters.awaitingContact,
            sort=filters.sort,
            include_contact_leads=access.is_global and branch_id is None,
        )
        return AdminLeadListResponse(
            items=[self._serialize_list_item(record) for record in records],
            total=len(records),
        )

    def get_lead(
        self,
        lead_id: str,
        *,
        access: AdminLeadAccess,
    ) -> AdminLeadDetailResponse:
        record = self.repository.get_record(
            lead_id,
            branch_id=access.branch_id,
            include_contact_leads=access.is_global,
        )
        if record is None:
            raise NotFoundException(
                code='lead_not_found',
                message='Lead was not found.',
            )
        return self._serialize_detail(record)

    def get_birthday_lead_detail(
        self,
        lead_id: str,
        *,
        access: AdminLeadAccess,
    ) -> AdminBirthdayLeadDetailResponse:
        record = self.repository.get_record(
            lead_id,
            branch_id=access.branch_id,
            include_contact_leads=False,
        )
        if record is None or record.type != LEAD_TYPE_BIRTHDAY_REQUEST:
            raise NotFoundException(code='birthday_lead_not_found', message='Birthday request was not found.')
        reservation_states = self.repository.db.scalars(
            select(BirthdaySlotReservation.released_at).where(
                BirthdaySlotReservation.birthday_request_id == record.id,
                BirthdaySlotReservation.kind == 'booking',
            )
        ).all()
        booking_reservation_state = 'none'
        if reservation_states:
            booking_reservation_state = 'released'
            if any(released_at is None for released_at in reservation_states):
                booking_reservation_state = 'active'
        manual_payment_amount, _ = self.repository.get_manager_manual_payment_summary(record.id)
        payments = list(self.repository.db.execute(
            select(BirthdayPaymentFact, AdminUser.full_name)
            .join(AdminUser, AdminUser.id == BirthdayPaymentFact.recorded_by_admin_id)
            .where(
                BirthdayPaymentFact.birthday_request_id == record.id,
                BirthdayPaymentFact.source == 'manager_manual',
            )
            .order_by(BirthdayPaymentFact.created_at, BirthdayPaymentFact.id)
        ))
        refunds = list(self.repository.db.scalars(select(BirthdayRefundFact).where(
            BirthdayRefundFact.birthday_request_id == record.id,
        ).order_by(BirthdayRefundFact.created_at, BirthdayRefundFact.id)))
        refund_total = sum(fact.amount_kzt for fact in refunds)
        initial_deposit_ids = {
            fact.id for fact, _ in payments if fact.payment_kind == 'initial_deposit'
        }
        initial_deposit_amount = sum(
            fact.amount_kzt for fact, _ in payments if fact.id in initial_deposit_ids
        )
        initial_deposit_refunds = sum(
            fact.amount_kzt for fact in refunds if fact.payment_fact_id in initial_deposit_ids
        )
        net_initial_deposit = max(0, initial_deposit_amount - initial_deposit_refunds)
        has_unreconciled_payment = self.repository.db.scalar(
            select(BirthdayPaymentFact.id).where(
                BirthdayPaymentFact.birthday_request_id == record.id,
                BirthdayPaymentFact.payment_kind.is_(None),
            ).limit(1)
        ) is not None
        has_unallocated_refund = any(fact.payment_fact_id is None for fact in refunds)
        payment_status = (
            'unreconciled'
            if has_unreconciled_payment or has_unallocated_refund
            else 'prepaid' if net_initial_deposit >= 10000 else 'unpaid'
        )
        return AdminBirthdayLeadDetailResponse(
            id=record.id,
            status=record.status,
            source=record.source,
            customerName=record.customer_name,
            phone=record.phone,
            contactMethod=record.contact_method,
            childId=record.child_id,
            childName=record.child_name,
            childBirthDate=record.child_birth_date,
            roomId=record.preferred_room_id,
            slotId=record.preferred_slot_id,
            bookingReservationState=booking_reservation_state,
            requestedDate=record.requested_date,
            guestCount=record.guest_count,
            branch=self._serialize_branch(record),
            package=self._serialize_package(record),
            packageNameSnapshot=(
                record.birthday_package_snapshot_name
                if record.birthday_package_snapshot_name is not None
                else record.birthday_package_name
            ),
            packagePriceSnapshot=(
                record.birthday_package_snapshot_price
                if record.birthday_package_snapshot_price is not None
                else record.birthday_package_price
            ),
            agreedAmountTenge=record.agreed_amount_tenge,
            expectedAmountTenge=record.expected_amount_tenge,
            depositAmountTenge=record.deposit_amount_tenge,
            paidAmountTenge=record.paid_amount_tenge,
            manualPaymentFacts=[
                BirthdayManualPaymentFactResponse(
                    id=fact.id,
                    amountKzt=fact.amount_kzt,
                    paymentKind=fact.payment_kind,
                    method=fact.method,
                    receivedAt=fact.received_at,
                    recordedByAdminId=fact.recorded_by_admin_id,
                    recordedByAdminName=actor_name,
                    note=fact.note,
                    source='manager_manual',
                    createdAt=fact.created_at,
                )
                for fact, actor_name in payments
            ],
            manualRefundFacts=[BirthdayBookingService._manual_refund_response(fact) for fact in refunds],
            manualRefundFactAmountKzt=refund_total,
            netManualPaymentAmountKzt=manual_payment_amount - refund_total,
            netInitialDepositKzt=net_initial_deposit,
            manualPaymentFactAmountKzt=manual_payment_amount,
            manualPaymentFactStatus=payment_status,
            lostReason=record.lost_reason,
            comment=record.notes,
            adminNote=record.admin_note,
            createdAt=record.created_at,
            waitingForContactMinutes=self._waiting_for_contact_minutes(record),
            firstContactMinutes=self._first_contact_minutes(record),
            updatedAt=record.updated_at,
            contactedAt=record.contacted_at,
            qualifiedAt=record.qualified_at,
            bookedAt=record.booked_at,
            completedAt=record.completed_at,
            lostAt=record.lost_at,
            closedAt=record.closed_at,
            paidAt=record.paid_at,
            birthdayCycleId=record.birthday_cycle_id,
            sourceCampaignId=record.source_campaign_id,
            sourceConversationId=record.source_conversation_id,
        )

    def get_birthday_operations_summary(
        self,
        period: OwnerDashboardPeriod,
        *,
        access: AdminLeadAccess,
    ) -> AdminBirthdayOperationsSummaryResponse:
        now = self._normalize_now(self.now_provider())
        period_start = self._period_start(period, now)
        waiting_count, oldest_waiting_created_at, period_rows = self.repository.list_birthday_operations_rows(
            period_start=period_start.astimezone(UTC),
            period_end=now,
            branch_id=access.branch_id,
        )
        contacted_period_rows = [
            (created_at, contacted_at)
            for created_at, contacted_at in period_rows
            if contacted_at is not None
            and self._normalize_now(contacted_at) >= self._normalize_now(created_at)
        ]
        response_minutes = [
            self._elapsed_minutes(created_at, contacted_at)
            for created_at, contacted_at in contacted_period_rows
        ]
        return AdminBirthdayOperationsSummaryResponse(
            period=period,
            periodStart=period_start,
            periodEnd=now,
            timezone=BUSINESS_TIMEZONE.key,
            newAwaitingContact=waiting_count,
            oldestWaitingMinutes=(
                self._elapsed_minutes(oldest_waiting_created_at, now)
                if oldest_waiting_created_at is not None
                else None
            ),
            leadsCreated=len(period_rows),
            contactedFromCreatedLeads=len(response_minutes),
            medianFirstContactMinutes=(int(median(response_minutes)) if response_minutes else None),
            p90FirstContactMinutes=self._p90(response_minutes),
        )

    def update_lead_status(
        self,
        lead_id: str,
        payload: AdminLeadStatusUpdateRequest,
        *,
        access: AdminLeadAccess,
    ) -> AdminLeadDetailResponse:
        birthday_request = self._birthday_request_for_update(lead_id, access.branch_id)
        contact_lead = None
        if birthday_request is None and access.is_global:
            contact_lead = self.repository.get_contact_lead_entity(lead_id)
        if birthday_request is None and contact_lead is None:
            raise NotFoundException(
                code='lead_not_found',
                message='Lead was not found.',
            )

        current_status = birthday_request.status if birthday_request is not None else contact_lead.status
        transitions = BIRTHDAY_STATUS_TRANSITIONS if birthday_request is not None else LEAD_STATUS_TRANSITIONS
        if current_status not in transitions:
            raise DomainHTTPException(
                code='unsupported_lead_status',
                message='Lead status is not supported.',
                status_code=422,
                details=[
                    {
                        'field': 'status',
                        'message': 'Current lead status is not supported.',
                    }
                ],
            )

        if payload.status not in transitions[current_status]:
            raise DomainHTTPException(
                code='invalid_lead_status_transition',
                message='Lead status transition is not allowed.',
                status_code=422,
                details=[
                    {
                        'field': 'status',
                        'message': (
                            f'Cannot change lead status from {current_status} '
                            f'to {payload.status}.'
                        ),
                    }
                ],
            )

        if birthday_request is not None and payload.status == 'cancelled':
            active_booking_id = self.repository.db.scalar(
                select(BirthdaySlotReservation.id).where(
                    BirthdaySlotReservation.birthday_request_id == birthday_request.id,
                    BirthdaySlotReservation.kind == 'booking',
                    BirthdaySlotReservation.released_at.is_(None),
                ).limit(1)
            )
            if active_booking_id is not None:
                raise DomainHTTPException(
                    code='booking_release_required',
                    message='Release the active booking before cancelling the request.',
                    status_code=409,
                )

        if birthday_request is not None:
            previous_status = birthday_request.status
            previous_lost_reason = birthday_request.lost_reason
            previous_admin_note = birthday_request.admin_note
            if payload.status == 'lost':
                reason = payload.lostReason or birthday_request.lost_reason
                if reason not in LOST_REASONS:
                    raise DomainHTTPException(
                        code='lost_reason_required',
                        message='Select a reason for the lost lead.',
                        status_code=422,
                        details=[
                            {
                                'field': 'lostReason',
                                'message': 'A valid lost reason is required.',
                            }
                        ],
                    )
            elif payload.lostReason is not None:
                raise DomainHTTPException(
                    code='lost_reason_only_for_lost',
                    message='Lost reason can only be set for a lost lead.',
                    status_code=422,
                    details=[{'field': 'lostReason', 'message': 'Use lost status first.'}],
                )

        if payload.status != current_status:
            if birthday_request is not None:
                self.repository.update_birthday_request_status(
                    birthday_request,
                    status=payload.status,
                    lost_reason=payload.lostReason,
                )
            else:
                self.repository.update_contact_lead_status(
                    contact_lead,
                    status=payload.status,
                )
        elif (
            birthday_request is not None
            and payload.lostReason is not None
            and payload.lostReason != birthday_request.lost_reason
        ):
            self.repository.update_birthday_request_status(
                birthday_request,
                status=current_status,
                lost_reason=payload.lostReason,
            )

        if birthday_request is not None and payload.adminNote is not None:
            admin_note = payload.adminNote.strip() or None
            if admin_note != previous_admin_note:
                self.repository.update_birthday_request_note(birthday_request, admin_note=admin_note)
        if birthday_request is not None:
            status_changed = birthday_request.status != previous_status
            reason_changed = birthday_request.lost_reason != previous_lost_reason
            note_changed = birthday_request.admin_note != previous_admin_note
            if status_changed or reason_changed or note_changed:
                before: dict[str, object] = {}
                after: dict[str, object] = {}
                if status_changed:
                    before['status'] = previous_status
                    after['status'] = birthday_request.status
                if reason_changed:
                    before['reason'] = previous_lost_reason
                    after['reason'] = birthday_request.lost_reason
                if note_changed:
                    after['adminNoteChanged'] = True
                audit = BirthdayRequestAudit(
                    birthday_request_id=birthday_request.id,
                    branch_id=birthday_request.branch_id,
                    admin_user_id=access.admin_user.id,
                    action=(
                        'lead.status_changed' if status_changed
                        else 'lead.loss_reason_changed' if reason_changed
                        else 'lead.note_changed'
                    ),
                    before_json=before or None,
                    after_json=after,
                )
                self.repository.commit_birthday_request_update(
                    birthday_request,
                    audit=audit,
                )

        return self.get_lead(lead_id, access=access)

    def _birthday_request_for_update(
        self, lead_id: str, branch_id: str | None,
    ) -> BirthdayRequest | None:
        session = self.repository.db
        branch_query = select(BirthdayRequest.branch_id).where(BirthdayRequest.id == lead_id)
        if branch_id is not None:
            branch_query = branch_query.where(BirthdayRequest.branch_id == branch_id)
        request_branch_id = session.scalar(branch_query)
        if request_branch_id is None:
            return None

        locked_branch_id = session.scalar(
            select(Branch.id)
            .where(Branch.id == request_branch_id)
            .with_for_update()
        )
        if locked_branch_id is None:
            raise NotFoundException(
                code='lead_not_found',
                message='Lead was not found.',
            )

        request = session.scalar(
            select(BirthdayRequest)
            .where(BirthdayRequest.id == lead_id)
            .with_for_update()
            .execution_options(populate_existing=True)
        )
        if request is None:
            return None
        if request.branch_id != locked_branch_id:
            raise DomainHTTPException(
                code='birthday_request_branch_changed',
                message='The birthday request branch changed during the operation.',
                status_code=409,
            )
        if branch_id is not None and request.branch_id != branch_id:
            return None
        return request

    def _validate_filters(self, filters: AdminLeadListQuery) -> None:
        if (
            filters.createdFrom is not None
            and filters.createdTo is not None
            and filters.createdFrom > filters.createdTo
        ):
            raise DomainHTTPException(
                code='invalid_filter_range',
                message='createdFrom must be earlier than or equal to createdTo.',
                status_code=422,
                details=[
                    {
                        'field': 'createdFrom',
                        'message': 'createdFrom must be earlier than or equal to createdTo.',
                    }
                ],
            )

    def _serialize_list_item(self, record: LeadInboxRecord) -> AdminLeadBaseResponse:
        return AdminLeadBaseResponse(
            id=record.id,
            type=record.type,
            summary=self._build_summary(record),
            status=record.status,
            source=record.source,
            customerName=record.customer_name,
            phone=record.phone,
            guestCount=record.guest_count,
            requestedDate=record.requested_date,
            createdAt=record.created_at,
            waitingForContactMinutes=self._waiting_for_contact_minutes(record),
            firstContactMinutes=self._first_contact_minutes(record),
            branch=self._serialize_branch(record),
            package=self._serialize_package(record),
        )

    def _waiting_for_contact_minutes(self, record: LeadInboxRecord) -> int | None:
        if (
            record.type != LEAD_TYPE_BIRTHDAY_REQUEST
            or record.status != 'new'
            or record.contacted_at is not None
        ):
            return None
        return self._elapsed_minutes(record.created_at, self._normalize_now(self.now_provider()))

    def _first_contact_minutes(self, record: LeadInboxRecord) -> int | None:
        if record.type != LEAD_TYPE_BIRTHDAY_REQUEST or record.contacted_at is None:
            return None
        return self._elapsed_minutes(record.created_at, record.contacted_at)

    @staticmethod
    def _period_start(period: OwnerDashboardPeriod, now: datetime) -> datetime:
        days_back = {
            OwnerDashboardPeriod.TODAY: 0,
            OwnerDashboardPeriod.SEVEN_DAYS: 6,
            OwnerDashboardPeriod.THIRTY_DAYS: 29,
        }[period]
        local_today = now.astimezone(BUSINESS_TIMEZONE).date()
        return datetime.combine(
            local_today - timedelta(days=days_back),
            time.min,
            tzinfo=BUSINESS_TIMEZONE,
        )

    @staticmethod
    def _normalize_now(value: datetime) -> datetime:
        if value.tzinfo is None:
            return value.replace(tzinfo=UTC)
        return value.astimezone(UTC)

    @classmethod
    def _elapsed_minutes(cls, start: datetime, end: datetime) -> int:
        start_utc = cls._normalize_now(start)
        end_utc = cls._normalize_now(end)
        return max(0, int((end_utc - start_utc).total_seconds() // 60))

    @staticmethod
    def _p90(values: list[int]) -> int | None:
        if not values:
            return None
        ordered = sorted(values)
        index = max(0, min(len(ordered) - 1, ceil(len(ordered) * 0.9) - 1))
        return ordered[index]

    def _serialize_detail(self, record: LeadInboxRecord) -> AdminLeadDetailResponse:
        return AdminLeadDetailResponse(
            **self._serialize_list_item(record).model_dump(),
            email=record.email,
            notes=record.notes,
            contactMethod=record.contact_method,
        )

    def _serialize_branch(self, record: LeadInboxRecord) -> AdminLeadBranchSummary | None:
        if (
            record.branch_id is None
            or record.branch_name is None
            or record.branch_short_label is None
        ):
            return None
        return AdminLeadBranchSummary(
            id=record.branch_id,
            name=record.branch_name,
            shortLabel=record.branch_short_label,
        )

    def _serialize_package(
        self,
        record: LeadInboxRecord,
    ) -> AdminLeadPackageSummary | None:
        if record.birthday_package_id is None or record.birthday_package_name is None:
            return None
        return AdminLeadPackageSummary(
            id=record.birthday_package_id,
            name=record.birthday_package_name,
        )

    def _build_summary(self, record: LeadInboxRecord) -> str:
        if record.type == LEAD_TYPE_BIRTHDAY_REQUEST:
            parts = ['Заявка на день рождения']
            branch_label = record.branch_short_label or record.branch_name
            if branch_label is not None:
                parts.append(branch_label)
            if record.birthday_package_name is not None:
                parts.append(record.birthday_package_name)
            if record.requested_date is not None:
                parts.append(self._format_requested_date(record.requested_date))
            if record.guest_count is not None:
                parts.append(self._format_guest_count(record.guest_count))
            return ' · '.join(parts)

        parts = ['Связь с менеджером']
        context = self._build_contact_context(record)
        if context is not None:
            parts.append(context)
        return ' · '.join(parts)

    def _build_contact_context(self, record: LeadInboxRecord) -> str | None:
        if record.type != LEAD_TYPE_CONTACT:
            return None

        if record.notes is not None:
            normalized_notes = ' '.join(record.notes.split())
            if normalized_notes:
                if len(normalized_notes) <= 96:
                    return normalized_notes
                return f'{normalized_notes[:93].rstrip()}...'

        if record.email is not None:
            normalized_email = record.email.strip()
            if normalized_email:
                return normalized_email

        normalized_phone = record.phone.strip()
        if normalized_phone:
            return normalized_phone

        normalized_name = record.customer_name.strip()
        if normalized_name:
            return normalized_name

        return 'Без дополнительного контекста'

    def _format_requested_date(self, value: date) -> str:
        return value.strftime('%d.%m.%Y')

    def _format_guest_count(self, value: int) -> str:
        if value % 10 == 1 and value % 100 != 11:
            return f'{value} гость'
        if value % 10 in {2, 3, 4} and value % 100 not in {12, 13, 14}:
            return f'{value} гостя'
        return f'{value} гостей'
