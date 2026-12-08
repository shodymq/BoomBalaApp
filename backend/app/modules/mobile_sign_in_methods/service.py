"""Sign-in methods of one mobile account: list, link, unlink.

Rules (docs/auth/UNIFIED_ACCOUNT_AUDIT.md):
* linking is explicit, from an authenticated session, with a FRESH Clerk
  session of the identity being linked (first factor verified minutes ago);
* nothing is ever merged: an identity that already belongs to another account
  is a 409 conflict (owner decision D2(a));
* unlinking needs fresh re-authentication and is refused when no other
  working sign-in method would remain;
* an unlinked Clerk user is deleted at Clerk (Apple grant revoked), so the next
  sign-in with it cannot silently create a duplicate account.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
import logging

from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ...core.config.settings import Settings
from ...core.exceptions.http import DomainHTTPException
from ...db.models.mobile_user import MobileUser
from ...db.models.mobile_user_identity import MobileUserIdentity
from ...db.repositories.mobile_session_repository import MobileSessionRepository
from ...db.repositories.mobile_user_repository import MobileUserRepository
from ..mobile_account_deletion.clerk_deleter import ClerkIdentityDeleter
from ..mobile_auth.clerk_verifier import ClerkSessionVerifier, ClerkTokenVerificationError

logger = logging.getLogger(__name__)

REAUTH_MAX_TOKEN_AGE_SECONDS = 120
REAUTH_MAX_FACTOR_AGE_MINUTES = 5


def _err(code: str, message: str, status: int) -> DomainHTTPException:
    return DomainHTTPException(code=code, message=message, status_code=status)


@dataclass(frozen=True)
class SignInMethod:
    id: str
    method: str
    created_at: datetime | None


@dataclass(frozen=True)
class SignInMethods:
    identities: tuple[SignInMethod, ...]
    phone: str | None
    phone_sign_in: bool


class SignInMethodsService:
    def __init__(
        self,
        *,
        session: Session,
        settings: Settings,
        verifier: ClerkSessionVerifier,
        clerk_deleter: ClerkIdentityDeleter,
        phone_reauth=None,
        phone_service=None,
    ) -> None:
        self._phone = phone_service
        self._db = session
        self._s = settings
        self._verifier = verifier
        self._clerk = clerk_deleter
        self._phone_reauth = phone_reauth
        self._users = MobileUserRepository(session)

    # ---- read ---------------------------------------------------------------

    def list(self, user: MobileUser) -> SignInMethods:
        if self._ensure_primary_row(user):
            self._db.commit()  # ids handed to the client must stay stable
        rows = self._identities(user.id)
        return SignInMethods(
            identities=tuple(SignInMethod(r.id, r.method, r.created_at) for r in rows),
            phone=user.phone if user.phone_verified_at is not None else None,
            phone_sign_in=self._phone_counts(user),
        )

    # ---- link ---------------------------------------------------------------

    def link_clerk(self, user: MobileUser, clerk_session_token: str) -> SignInMethods:
        identity = self._fresh(clerk_session_token)
        locked = self._lock(user)
        self._ensure_primary_row(locked)
        owner = self._users.find_by_clerk_user_id(identity.clerk_user_id)
        if owner is not None:
            self._db.rollback()
            if owner.id == locked.id:
                return self.list(self._lock(user))
            raise self._conflict()
        try:
            self._users.add_identity(locked, subject=identity.clerk_user_id, method=identity.method)
            if locked.clerk_user_id is None:
                locked.clerk_user_id = identity.clerk_user_id
            self._db.commit()
        except IntegrityError as exc:
            self._db.rollback()  # a concurrent link or registration won
            raise self._conflict() from exc
        logger.info('Sign-in identity linked user_id=%s method=%s', locked.id, identity.method)
        return self.list(locked)

    # ---- unlink -------------------------------------------------------------

    def unlink(
        self,
        user: MobileUser,
        identity_id: str,
        *,
        clerk_session_token: str | None = None,
        phone_verification_id: str | None = None,
        phone_code: str | None = None,
        current_session_id: str | None = None,
    ) -> SignInMethods:
        self._reauthenticate(user, clerk_session_token, phone_verification_id, phone_code)
        locked = self._lock(user)
        self._ensure_primary_row(locked)
        rows = self._identities(locked.id)
        target = next((r for r in rows if r.id == identity_id), None)
        if target is None:
            self._db.rollback()
            raise _err('sign_in_method_not_found', 'Способ входа не найден.', 404)
        remaining = len(rows) - 1 + (1 if self._phone_counts(locked) else 0)
        if remaining < 1:
            self._db.rollback()
            raise _err(
                'last_sign_in_method',
                'Нельзя отключить единственный способ входа. Сначала добавьте другой.',
                409,
            )
        subject = target.subject
        # Keep the row lock across the Clerk call: no concurrent unlink can
        # remove the alternative we just counted.
        result = self._clerk.delete(subject)
        if not result.deleted:
            self._db.rollback()
            raise _err(
                'sign_in_method_removal_pending',
                'Не удалось отключить способ входа. Повторите позже.',
                503,
            )
        self._db.delete(target)
        if locked.clerk_user_id == subject:
            others = [r.subject for r in rows if r.id != identity_id]
            locked.clerk_user_id = others[0] if others else None
        # Devices signed in through the removed method must not stay signed in.
        MobileSessionRepository(self._db).revoke_others(locked.id, current_session_id)
        self._db.commit()
        logger.info('Sign-in identity unlinked user_id=%s apple=%s', locked.id, result.apple)
        return self.list(locked)

    # ---- phone change ---------------------------------------------------------

    def change_phone(
        self,
        user: MobileUser,
        *,
        phone: str,
        verification_id: str,
        code: str,
        clerk_session_token: str,
        current_session_id: str | None,
        context=None,
    ) -> SignInMethods:
        """Replace the verified phone (new SIM, number recycled by the
        operator). The account is re-authenticated with a fresh Google/Apple
        sign-in; the new number is proven by its WhatsApp link code. Accounts
        without Google/Apple go through support: a code to the old number is no
        proof when that number may already belong to someone else."""
        if self._phone is None:
            raise _err('phone_auth_disabled', 'Вход по номеру недоступен.', 503)
        self._reauthenticate(user, clerk_session_token, None, None)
        changed = self._phone.link(user, phone, verification_id, code, context, allow_replace=True)
        MobileSessionRepository(self._db).revoke_others(changed.id, current_session_id)
        self._db.commit()
        logger.info('Account phone changed user_id=%s', changed.id)
        return self.list(changed)

    # ---- helpers ------------------------------------------------------------

    def _phone_counts(self, user: MobileUser) -> bool:
        """Whether the verified phone is a working sign-in method for this
        account (owner decision D1; off unless explicitly enabled)."""
        if user.phone_verified_at is None or not self._s.whatsapp_otp_enabled:
            return False
        has_other = bool(user.clerk_user_id or user.email or user.password_hash)
        return (not has_other) or self._s.whatsapp_otp_linked_account_sign_in

    def _identities(self, user_id: str) -> list[MobileUserIdentity]:
        return list(self._db.scalars(
            select(MobileUserIdentity)
            .where(MobileUserIdentity.mobile_user_id == user_id)
            .order_by(MobileUserIdentity.created_at, MobileUserIdentity.id)
        ).all())

    def _ensure_primary_row(self, user: MobileUser) -> bool:
        """Accounts created before identities existed: materialise the primary."""
        if not user.clerk_user_id:
            return False
        exists = self._db.scalar(
            select(func.count()).select_from(MobileUserIdentity).where(
                MobileUserIdentity.provider == 'clerk', MobileUserIdentity.subject == user.clerk_user_id
            )
        )
        if exists:
            return False
        self._users.add_identity(user, subject=user.clerk_user_id, method='unknown')
        return True

    def _lock(self, user: MobileUser) -> MobileUser:
        locked = self._db.scalar(
            select(MobileUser).where(MobileUser.id == user.id).with_for_update()
            .execution_options(populate_existing=True)
        )
        if locked is None or not locked.is_active or locked.deleted_at is not None \
                or locked.deletion_requested_at is not None:
            self._db.rollback()
            raise _err('authentication_required', 'Войдите снова.', 401)
        return locked

    def _fresh(self, token: str):
        try:
            return self._verifier.verify(
                token,
                max_token_age_seconds=REAUTH_MAX_TOKEN_AGE_SECONDS,
                max_first_factor_age_minutes=REAUTH_MAX_FACTOR_AGE_MINUTES,
            )
        except ClerkTokenVerificationError as exc:
            raise _err('reauthentication_failed', 'Подтвердите вход ещё раз.', 403) from exc

    def _reauthenticate(self, user, clerk_session_token, phone_verification_id, phone_code) -> None:
        if clerk_session_token:
            identity = self._fresh(clerk_session_token)
            owner = self._users.find_by_clerk_user_id(identity.clerk_user_id)
            if owner is None or owner.id != user.id:
                raise _err('reauthentication_failed', 'Подтверждение не совпадает с аккаунтом.', 403)
            return
        if phone_verification_id and phone_code and self._phone_reauth is not None:
            self._phone_reauth(user, phone_verification_id, phone_code)
            return
        raise _err('reauthentication_failed', 'Подтвердите вход ещё раз.', 403)

    @staticmethod
    def _conflict() -> DomainHTTPException:
        return _err(
            'identity_belongs_to_other_account',
            'Этот способ входа уже привязан к другому аккаунту Boom Bala. '
            'Войдите им и удалите тот аккаунт или обратитесь в поддержку.',
            409,
        )
