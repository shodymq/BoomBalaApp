from .account_deletion_request import AccountDeletionRequest
from .admin_session import AdminSession
from .admin_user import AdminUser
from .auth_throttle_state import AuthThrottleState
from .base import Base
from .branch_pricing_profile import BranchPricingProfile
from .branch_menu_category import BranchMenuCategory
from .branch_menu_item import BranchMenuItem
from .branch_ticket_item import BranchTicketItem
from .branch_ticket_note import BranchTicketNote
from .branch_rule import BranchRule
from .branch_tariff import BranchTariff
from .birthday_package import BirthdayPackage
from .birthday_booking_command import BirthdayBookingCommand
from .birthday_booking_audit import BirthdayBookingAudit
from .birthday_booking_room import BirthdayBookingRoom
from .birthday_booking_slot import BirthdayBookingSlot
from .birthday_payment_fact import BirthdayPaymentFact
from .birthday_payment_audit import BirthdayPaymentAudit
from .birthday_slot_reservation import BirthdaySlotReservation
from .birthday_request import BirthdayRequest
from .branch import Branch
from .contact_lead import ContactLead
from .lead_delivery_outbox import LeadDeliveryOutbox
from .content_block import ContentBlock
from .faq_entry import FAQEntry
from .mobile_phone_credential import MobilePasswordReauthProof, MobilePhoneCredential, MobileRecoveryCode
from .mobile_session import MobileSession
from .mobile_otp_challenge import MobileOtpChallenge
from .mobile_notification_device import MobileNotificationDevice
from .mobile_notification import MobileNotification
from .mobile_payment import MobilePayment
from .mobile_payment_callback import MobilePaymentCallback
from .issued_ticket import IssuedTicket
from .ticket_redemption import TicketRedemption
from .visit import Visit
from .loyalty_account import LoyaltyAccount
from .loyalty_rule import LoyaltyRule
from .loyalty_transaction import LoyaltyTransaction
from .loyalty_settings import LoyaltySettings
from .mobile_user import MobileUser
from .mobile_user_identity import MobileUserIdentity
from .mobile_child import MobileChild
from .news import News
from .news_event import NewsEvent
from .promotion import Promotion
from .promotion_branch import PromotionBranch
from .push_campaign import PushCampaign
from .push_campaign_delivery import PushCampaignDelivery
from .push_campaign_open import PushCampaignOpen
from .birthday_reminder import BirthdayReminder
from .birthday_revenue_cycle import BirthdayRevenueCycle
from .pass_plan import PassPlan
from .customer_pass import CustomerPass
from .pass_redemption import PassRedemption
from .lifecycle_journey_execution import LifecycleJourneyExecution

__all__ = [
    'AccountDeletionRequest',
    'Base',
    'AdminSession',
    'AdminUser',
    'AuthThrottleState',
    'Branch',
    'BranchPricingProfile',
    'BranchMenuCategory',
    'BranchMenuItem',
    'BranchTicketItem',
    'BranchTicketNote',
    'BranchTariff',
    'BranchRule',
    'BirthdayPackage',
    'BirthdayBookingCommand',
    'BirthdayBookingAudit',
    'BirthdayBookingRoom',
    'BirthdayBookingSlot',
    'BirthdayPaymentFact',
    'BirthdayPaymentAudit',
    'BirthdaySlotReservation',
    'BirthdayRequest',
    'ContactLead',
    'LeadDeliveryOutbox',
    'Promotion',
    'PromotionBranch',
    'FAQEntry',
    'ContentBlock',
    'MobileUser',
    'MobileUserIdentity',
    'MobileChild',
    'MobileSession',
    'MobilePhoneCredential',
    'MobileRecoveryCode',
    'MobilePasswordReauthProof',
    'MobileOtpChallenge',
    'MobileNotificationDevice',
    'MobileNotification',
    'MobilePayment',
    'MobilePaymentCallback',
    'IssuedTicket',
    'TicketRedemption',
    'Visit',
    'LoyaltyAccount',
    'LoyaltyRule',
    'LoyaltyTransaction',
    'LoyaltySettings',
    'News',
    'NewsEvent',
    'PushCampaign',
    'PushCampaignDelivery',
    'PushCampaignOpen',
    'BirthdayReminder',
    'BirthdayRevenueCycle',
    'PassPlan',
    'CustomerPass',
    'PassRedemption',
    'LifecycleJourneyExecution',
]


def _register_account_guard() -> None:
    from ..account_guard import register

    register()


_register_account_guard()
