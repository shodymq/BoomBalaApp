from sqlalchemy import select

from ...modules.leads.outbox import enqueue_event

from ..models.birthday_request import BirthdayRequest
from ..models.contact_lead import ContactLead
from .base import Repository


class LeadRepository(Repository):
    def list_birthday_leads_for_user(self, mobile_user_id: str) -> list[BirthdayRequest]:
        return list(
            self.db.scalars(
                select(BirthdayRequest)
                .where(BirthdayRequest.mobile_user_id == mobile_user_id)
                .order_by(BirthdayRequest.created_at.desc())
            )
        )

    def get_birthday_lead_for_user(self, lead_id: str, mobile_user_id: str) -> BirthdayRequest | None:
        return self.db.scalar(
            select(BirthdayRequest).where(
                BirthdayRequest.id == lead_id,
                BirthdayRequest.mobile_user_id == mobile_user_id,
            )
        )

    def get_birthday_lead_by_idempotency_key(
        self, *, mobile_user_id: str | None, idempotency_key: str
    ) -> BirthdayRequest | None:
        owner_filter = (
            BirthdayRequest.mobile_user_id.is_(None)
            if mobile_user_id is None
            else BirthdayRequest.mobile_user_id == mobile_user_id
        )
        return self.db.scalar(
            select(BirthdayRequest).where(
                owner_filter,
                BirthdayRequest.idempotency_key == idempotency_key,
            )
        )

    def create_contact_lead(self, payload: dict[str, object]) -> ContactLead:
        lead = ContactLead(
            mobile_user_id=payload.get('mobile_user_id'),
            customer_name=payload['customer_name'],
            phone=payload['phone'],
            email=payload.get('email'),
            message=payload.get('message'),
        )
        self.db.add(lead)
        self.db.flush()
        enqueue_event(
            self.db,
            lead_type='contact',
            lead_id=lead.id,
            event='created',
            payload={
                'source': 'mobile_app',
                'customerName': lead.customer_name,
                'phone': lead.phone,
                'email': lead.email,
                'message': lead.message,
            },
        )
        self.db.commit()
        self.db.refresh(lead)
        return lead

    def create_birthday_lead(self, payload: dict[str, object]) -> BirthdayRequest:
        request = BirthdayRequest(
            mobile_user_id=payload.get('mobile_user_id'),
            branch_id=payload['branch_id'],
            birthday_package_id=payload.get('birthday_package_id'),
            customer_name=payload['customer_name'],
            phone=payload['phone'],
            requested_date=payload.get('requested_date'),
            preferred_room_id=payload.get('preferred_room_id'),
            preferred_slot_id=payload.get('preferred_slot_id'),
            guest_count=payload.get('guest_count'),
            notes=payload.get('notes'),
            child_id=payload.get('child_id'),
            birthday_cycle_id=payload.get('birthday_cycle_id'),
            source_campaign_id=payload.get('source_campaign_id'),
            source=payload.get('source', 'mobile_app'),
            contact_method=payload.get('contact_method', 'phone'),
            source_conversation_id=payload.get('source_conversation_id'),
            source_page=payload.get('source_page'),
            source_referrer=payload.get('source_referrer'),
            utm_source=payload.get('utm_source'),
            utm_medium=payload.get('utm_medium'),
            utm_campaign=payload.get('utm_campaign'),
            consent_document_kind=payload.get('consent_document_kind'),
            consent_document_version=payload.get('consent_document_version'),
            consent_method=payload.get('consent_method'),
            consent_at=payload.get('consent_at'),
            idempotency_key=payload.get('idempotency_key'),
            child_name_snapshot=payload.get('child_name_snapshot'),
            child_birth_date_snapshot=payload.get('child_birth_date_snapshot'),
            package_name_snapshot=payload.get('package_name_snapshot'),
            package_price_snapshot=payload.get('package_price_snapshot'),
        )
        self.db.add(request)
        self.db.flush()
        if request.source == 'mobile_app':
            enqueue_event(
                self.db,
                lead_type='birthday',
                lead_id=request.id,
                event='created',
                payload={
                    'source': 'mobile_app',
                    'customerName': request.customer_name,
                    'phone': request.phone,
                    'branchId': request.branch_id,
                    'preferredDate': request.requested_date.isoformat() if request.requested_date else None,
                    'guestCount': request.guest_count,
                    'comment': request.notes,
                    'packageName': request.package_name_snapshot,
                    'childName': request.child_name_snapshot,
                    'childBirthDate': request.child_birth_date_snapshot.isoformat()
                    if request.child_birth_date_snapshot
                    else None,
                    'consentVersion': request.consent_document_version,
                },
            )
        self.db.commit()
        self.db.refresh(request)
        return request
