"""WhatsApp OTP identity: sign-in, explicit linking and re-authentication.

Identity model (see docs/auth/WHATSAPP_OTP_ARCHITECTURE.md): the phone is proven
by possession of a one-time code and is stored on ``MobileUser`` together with
``phone_verified_at``. FastAPI keeps issuing its own access/refresh tokens, so
revocation, logout and account deletion keep one code path. A phone is never
used to merge two accounts: sign-in either opens the account that already owns
the verified phone or creates a new one, and joining an existing Google/Apple
account to a phone is an explicit, authenticated link action.
"""

from __future__ import annotations

import hashlib
import logging
from datetime import UTC, datetime, timedelta

from fastapi import status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ...core.config.settings import Settings
from ...core.exceptions.http import DomainHTTPException
from ...core.rate_limit.service import RateLimitService
from ...db.models.mobile_user import MobileUser
from ..auth_security.dependencies import AuthRequestContext
from ..mobile_auth.schemas import MobileAuthResponse
from ..mobile_auth.service import MobileAuthService
from .kz_phone import InvalidKazakhstanPhone, mask_phone, normalize_kz_mobile
from .otp_store import OtpStore, binding, code_mac, new_code, new_verification_id
from .schemas import PhoneOtpRequestResponse
from .whatsapp_sender import SendFailed, WhatsAppOtpSender

logger = logging.getLogger(__name__)

SIGN_IN = 'sign_in'
LINK = 'link'
DELETE_ACCOUNT = 'delete_account'

_MESSAGES = {
    'invalid_phone': 'Введите казахстанский мобильный номер, например +7 701 123 45 67.',
    'invalid_otp': 'Неверный или просроченный код.',
    'rate': 'Слишком много запросов. Попробуйте позже.',
    'linked': 'Этот номер привязан к аккаунту с входом через Google или Apple. Войдите тем же способом.',
    'dormant': 'Аккаунтом с этим номером давно не пользовались. Для безопасности восстановите доступ через поддержку.',
    'closed': 'Регистрация по номеру телефона пока недоступна. Войдите через Google или Apple.',
    'undeliverable': ('Не удалось доставить код в WhatsApp. Проверьте номер, обновите WhatsApp '
                      'или войдите через Google.'),
}


def _err(code: str, message: str, http: int, headers: dict[str, str] | None = None) -> DomainHTTPException:
    return DomainHTTPException(code=code, message=message, status_code=http, headers=headers)


class PhoneAuthService:
    def __init__(
        self,
        *,
        session: Session,
        settings: Settings,
        store: OtpStore,
        sender: WhatsAppOtpSender,
        rate_limits: RateLimitService,
        auth_service: MobileAuthService,
    ) -> None:
        self._db = session
        self._s = settings
        self._store = store
        self._sender = sender
        self._limits = rate_limits
        self._auth = auth_service

    # ---- configuration ----------------------------------------------------

    @property
    def enabled(self) -> bool:
        return self._s.whatsapp_otp_enabled

    def _require_enabled(self) -> None:
        if not self.enabled:
            raise _err('phone_auth_disabled', 'Вход по номеру телефона сейчас недоступен.', 503)

    def normalize(self, raw: str) -> str:
        try:
            return normalize_kz_mobile(raw)
        except InvalidKazakhstanPhone:
            raise _err('invalid_phone', _MESSAGES['invalid_phone'], 422) from None

    # ---- request ----------------------------------------------------------

    def request_sign_in(self, raw_phone: str, locale: str, context: AuthRequestContext) -> PhoneOtpRequestResponse:
        self._require_enabled()
        phone = self.normalize(raw_phone)
        return self._issue(SIGN_IN, phone, None, locale, context)

    def request_link(
        self, user: MobileUser, raw_phone: str, locale: str, context: AuthRequestContext
    ) -> PhoneOtpRequestResponse:
        """Send a link code. Deliberately does not look up who owns the number:
        whether it belongs to another account is revealed only after the code
        is verified, i.e. only to someone who holds the phone."""
        self._require_enabled()
        self._reserve(
            [
                (f'wa:linkq:ip:{context.ip_address}', self._s.whatsapp_otp_limit_per_ip_hour, 3600),
                (f'wa:linkq:user:{user.id}', self._s.whatsapp_otp_link_request_limit_per_user_hour, 3600),
            ]
        )
        phone = self.normalize(raw_phone)
        if user.phone and user.phone_verified_at is not None and user.phone != phone:
            raise _err('phone_already_linked', 'К аккаунту уже привязан другой номер.', 409)
        return self._issue(LINK, phone, user.id, locale, context)

    def request_reauth(self, user: MobileUser, locale: str, context: AuthRequestContext) -> PhoneOtpRequestResponse:
        self._require_enabled()
        if not user.phone or user.phone_verified_at is None:
            raise _err('reauthentication_unavailable', 'У аккаунта нет подтверждённого номера.', 409)
        return self._issue(DELETE_ACCOUNT, user.phone, user.id, locale, context)

    def _issue(
        self, purpose: str, phone: str, user_id: str | None, locale: str, context: AuthRequestContext
    ) -> PhoneOtpRequestResponse:
        s = self._s
        phone_key = hashlib.sha256(phone.encode()).hexdigest()[:32]
        # Narrowest first; reserved all-or-nothing, so a request refused by the
        # per-IP or per-phone rule never touches the global delivery budget.
        self._reserve(
            [
                (f'wa:ip:{context.ip_address}', s.whatsapp_otp_limit_per_ip_hour, 3600),
                (f'wa:cool:{purpose}:{phone_key}', 1, s.whatsapp_otp_resend_cooldown_seconds),
                (f'wa:phone:{phone_key}', s.whatsapp_otp_limit_per_phone_hour, 3600),
                ('wa:global:h', s.whatsapp_otp_global_cap_hour, 3600),
                ('wa:global:d', s.whatsapp_otp_global_cap_day, 86400),
            ]
        )

        verification_id = new_verification_id()
        bound = binding(purpose, phone, user_id)
        code = new_code()
        self._store.issue(
            verification_id,
            bound,
            code_mac(self._s.whatsapp_otp_hmac_key or '', verification_id, bound, code),
            s.whatsapp_otp_ttl_seconds,
            s.whatsapp_otp_max_attempts,
        )
        try:
            self._sender.send_code(phone, code, locale)
        except SendFailed as exc:
            self._store.revoke(verification_id)
            if exc.reason == 'undeliverable':
                # Meta 131026: not deliverable to this number right now (no WhatsApp,
                # terms not accepted or an outdated app). Not proof of no account.
                raise _err('otp_undeliverable', _MESSAGES['undeliverable'], 422) from None
            raise _err('otp_delivery_failed', 'Не удалось отправить код. Попробуйте позже.', 503) from None
        logger.info('WhatsApp OTP issued purpose=%s phone=%s', purpose, mask_phone(phone))
        return PhoneOtpRequestResponse(
            verificationId=verification_id,
            expiresInSeconds=s.whatsapp_otp_ttl_seconds,
            resendAfterSeconds=s.whatsapp_otp_resend_cooldown_seconds,
        )

    def _reserve(self, rules: list[tuple[str, int, int]]) -> None:
        result = self._limits.reserve_all(rules)
        if not result.allowed:
            key = rules[result.failed_index or 0][0]
            raise self._rate_error(result.retry_after_seconds, key.startswith('wa:global'))

    @staticmethod
    def _rate_error(retry_after: int, global_cap: bool) -> DomainHTTPException:
        retry = str(max(1, retry_after))
        if global_cap:
            return _err('otp_temporarily_unavailable', 'Сервис кодов временно перегружен. Попробуйте позже.', 503,
                        {'Retry-After': retry})
        return _err('otp_rate_limited', _MESSAGES['rate'], 429, {'Retry-After': retry})

    def _throttle_verify(self, context: AuthRequestContext | None, user_id: str | None) -> None:
        rules: list[tuple[str, int, int]] = []
        if context is not None:
            rules.append((f'wa:verify:ip:{context.ip_address}', self._s.whatsapp_otp_verify_limit_per_ip_10min, 600))
        if user_id is not None:
            rules.append((f'wa:verify:user:{user_id}', self._s.whatsapp_otp_verify_limit_per_user_10min, 600))
        self._reserve(rules)

    # ---- verify -----------------------------------------------------------

    def _consume(self, purpose: str, phone: str, user_id: str | None, verification_id: str, code: str) -> None:
        bound = binding(purpose, phone, user_id)
        mac = code_mac(self._s.whatsapp_otp_hmac_key or '', verification_id, bound, code)
        if not self._store.verify(verification_id, bound, mac):
            raise _err('invalid_otp', _MESSAGES['invalid_otp'], 401)

    def sign_in(
        self, raw_phone: str, verification_id: str, code: str, context: AuthRequestContext | None = None
    ) -> MobileAuthResponse:
        self._require_enabled()
        self._throttle_verify(context, None)
        phone = self.normalize(raw_phone)
        self._consume(SIGN_IN, phone, None, verification_id, code)
        owner = self._owner_of(phone)
        if owner is None:
            if not self._s.whatsapp_otp_registration_enabled:
                raise _err('phone_registration_closed', _MESSAGES['closed'], 403)
            owner = self._create_phone_user(phone)
        return self._open_for_owner(owner, phone)

    def _open_for_owner(self, owner: MobileUser, phone: str) -> MobileAuthResponse:
        """The single sign-in decision for an account found by phone. Every path
        (existing owner, freshly created, IntegrityError recovery) ends here,
        and the session boundary re-checks the account under a row lock."""
        if owner.phone_verified_at is None:
            raise _err('phone_not_verified_owner', 'Этот номер нельзя использовать для входа. Обратитесь в поддержку.', 409)
        if not owner.is_active or owner.deleted_at is not None:
            raise self._auth.authentication_required_exception()
        if (owner.clerk_user_id or owner.email or owner.password_hash) \
                and not self._s.whatsapp_otp_linked_account_sign_in:
            # An account with an independent identity (Google/Apple/e-mail) is
            # never opened by a phone code alone: a reassigned number must not
            # reach that family's data.
            raise _err('use_linked_sign_in', _MESSAGES['linked'], 409)
        last_seen = owner.last_login_at or owner.created_at
        if last_seen is not None:
            if last_seen.tzinfo is None:
                last_seen = last_seen.replace(tzinfo=UTC)
            if datetime.now(UTC) - last_seen > timedelta(days=self._s.whatsapp_otp_dormant_days):
                logger.warning('Phone sign-in refused for dormant account phone=%s', mask_phone(phone))
                raise _err('phone_recovery_review_required', _MESSAGES['dormant'], 409)
        return self._auth.open_session_for_phone_owner(owner.id, phone)

    def link(
        self, user: MobileUser, raw_phone: str, verification_id: str, code: str,
        context: AuthRequestContext | None = None, *, allow_replace: bool = False,
    ) -> MobileUser:
        """Link a verified phone. ``allow_replace`` (phone change) is passed only
        by a caller that has already re-authenticated the account with a fresh
        independent proof; the new number is proven by this code."""
        self._require_enabled()
        self._throttle_verify(context, user.id)
        phone = self.normalize(raw_phone)
        self._consume(LINK, phone, user.id, verification_id, code)
        locked = self._db.scalar(
            select(MobileUser).where(MobileUser.id == user.id).with_for_update()
            .execution_options(populate_existing=True)
        )
        if locked is None or not locked.is_active or locked.deleted_at is not None:
            raise self._auth.authentication_required_exception()
        if locked.phone == phone and locked.phone_verified_at is not None:
            return locked
        if locked.phone and locked.phone_verified_at is not None and not allow_replace:
            raise _err('phone_already_linked', 'К аккаунту уже привязан другой номер.', 409)
        owner = self._owner_of(phone)
        if owner is not None and owner.id != locked.id:
            raise _err('phone_already_in_use', 'Этот номер уже используется в другом аккаунте.', 409)
        locked.phone = phone
        locked.phone_verified_at = datetime.now(UTC)
        try:
            self._db.commit()
        except IntegrityError:
            self._db.rollback()
            raise _err('phone_already_in_use', 'Этот номер уже используется в другом аккаунте.', 409) from None
        self._db.refresh(locked)
        return locked

    def verify_for_deletion(self, user: MobileUser, verification_id: str, code: str) -> None:
        """Re-authentication for account deletion: a fresh code, issued for this
        purpose to this account's own verified phone, consumed exactly once."""
        self._require_enabled()
        if not user.phone or user.phone_verified_at is None:
            raise _err('reauthentication_unavailable', 'У аккаунта нет подтверждённого номера.', 409)
        self._throttle_verify(None, user.id)
        try:
            self._consume(DELETE_ACCOUNT, user.phone, user.id, verification_id, code)
        except DomainHTTPException:
            raise _err('reauthentication_failed', 'Подтверждение не удалось. Запросите новый код.', 403) from None

    # ---- helpers ----------------------------------------------------------

    def _owner_of(self, phone: str) -> MobileUser | None:
        return self._db.scalar(
            select(MobileUser).where(MobileUser.phone == phone).execution_options(populate_existing=True)
        )

    def _create_phone_user(self, phone: str) -> MobileUser:
        """Create a phone-only account. If a concurrent insert won the unique
        phone, the winner's row is returned for _open_for_owner to judge like any
        existing owner; it is never trusted here."""
        try:
            user = MobileUser(phone=phone, phone_verified_at=datetime.now(UTC))
            self._db.add(user)
            self._db.commit()
            self._db.refresh(user)
        except IntegrityError:
            self._db.rollback()
            user = self._owner_of(phone)
            if user is None:
                raise
            return user
        self._auth._apply_registration_reward(user)
        return user
