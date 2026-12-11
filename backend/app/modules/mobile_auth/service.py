from __future__ import annotations

from collections.abc import Callable
from datetime import UTC, datetime
from datetime import timedelta
from ipaddress import ip_address
import logging
import re
import secrets
from uuid import uuid4

from fastapi import status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ...core.config.settings import Settings, get_settings
from ...core.config.validation import (
    ProductionConfigurationError,
    validate_runtime_configuration,
)
from ...core.exceptions.http import DomainHTTPException
from ...core.logging.privacy import log_ref
from ...core.security.passwords import (
    PasswordPolicyError,
    hash_password,
    run_dummy_password_verification,
    validate_password_strength,
    verify_and_upgrade_password,
)
from ...core.security.tokens import (
    TokenPair,
    TokenValidationError,
    create_mobile_token_pair,
    decode_mobile_token,
    hash_token_value,
    hash_secret_value,
    verify_secret_value,
    verify_token_value,
)
from ...db.models.mobile_phone_credential import MobilePhoneCredential
from ...db.models.mobile_session import MobileSession
from ...db.models.mobile_user import MobileUser
from ...db.repositories.mobile_session_repository import MobileSessionRepository
from ...db.repositories.mobile_otp_challenge_repository import (
    MobileOtpChallengeRepository,
)
from ...db.repositories.auth_throttle_state_repository import AuthThrottleStateRepository
from ...db.repositories.mobile_user_repository import MobileUserRepository
from ..auth_security.dependencies import AuthRequestContext
from ..auth_security.service import AuthProtectionService
from ..mobile_auth_v2.profile_a_lease import VerifiedCohortTransition, profile_a_verification_deadline
from ..mobile_auth_v2.session_authority import V2AuthorityUnavailable, V2SessionAuthority
from .clerk_verifier import (
    ClerkConfigurationError,
    ClerkSessionVerifier,
    ClerkTokenVerificationError,
    VerifiedClerkIdentity,
)
from .schemas import (
    MobileClerkExchangeRequest,
    MobileAuthResponse,
    MobileCurrentUserResponse,
    MobileCurrentUserExtendedResponse,
    MobileAuthStateV2,
    MobileEmailLoginRequest,
    MobileEmailRegistrationRequest,
    MobileRefreshRequest,
    OTPRequest,
    OTPRequestResponse,
    OTPVerifyRequest,
    DevLoginRequest,
)
from ..loyalty.service import LoyaltyService

MOBILE_AUTH_ROLE = 'mobile_user'
DEV_LOGIN_PURPOSE = 'dev_login'
PHONE_PATTERN = re.compile(r'^\+7\d{10}$')
logger = logging.getLogger(__name__)


class MobileAuthService:
    def __init__(
        self,
        *,
        user_repository: MobileUserRepository | None = None,
        session_repository: MobileSessionRepository | None = None,
        otp_challenge_repository: MobileOtpChallengeRepository | None = None,
        auth_protection_service: AuthProtectionService | None = None,
        settings: Settings | None = None,
        loyalty_service: LoyaltyService | None = None,
        v2_session_authority: V2SessionAuthority | None = None,
        v2_cohort_reader: Callable[[], VerifiedCohortTransition | None] | None = None,
    ) -> None:
        self.user_repository = user_repository or MobileUserRepository()
        self.session_repository = session_repository or MobileSessionRepository()
        self.otp_challenge_repository = otp_challenge_repository or MobileOtpChallengeRepository(
            self.user_repository.session
        )
        self.settings = settings or get_settings()
        self.auth_protection_service = auth_protection_service or AuthProtectionService(
            throttle_repository=AuthThrottleStateRepository(self.user_repository.session),
        )
        self.loyalty_service = loyalty_service
        self._v2_session_authority = v2_session_authority
        self._v2_cohort_reader = v2_cohort_reader

    def request_otp(
        self,
        payload: OTPRequest,
        *,
        context: AuthRequestContext | None = None,
    ) -> OTPRequestResponse:
        phone = self._normalize_phone(payload.phone)
        self._ensure_otp_available()
        context = context or AuthRequestContext(ip_address='unknown')
        self._auth_protection_service.enforce_otp_request_limits(
            context=context,
            phone=phone,
        )
        now = datetime.now(UTC)
        expires_in_seconds = self.settings.otp_code_ttl_seconds
        active = self.otp_challenge_repository.get_latest_active_for_phone(phone)
        if active is not None:
            created_at = self._normalize_datetime(active.created_at)
            elapsed = int((now - created_at).total_seconds())
            if elapsed < self.settings.otp_resend_cooldown_seconds:
                raise self._auth_protection_service.otp_rate_limited_exception(
                    self.settings.otp_resend_cooldown_seconds - elapsed,
                )
        code = f'{secrets.randbelow(1_000_000):06d}'
        verification_id = f'otp_{secrets.token_hex(16)}'
        created_new_challenge = True
        try:
            with self.otp_challenge_repository.db.begin_nested():
                self.otp_challenge_repository.invalidate_active_for_phone(
                    phone,
                    consumed_at=now,
                )
                self.otp_challenge_repository.create(
                    verification_id=verification_id,
                    phone=phone,
                    code_hash=hash_secret_value(
                        code,
                        secret_key=self.settings.jwt_secret_key,
                        purpose='mobile-otp',
                    ),
                    expires_at=now + timedelta(seconds=self.settings.otp_code_ttl_seconds),
                    max_attempts=self.settings.otp_max_attempts,
                )
                self.otp_challenge_repository.db.flush()
        except IntegrityError:
            # The partial unique index serializes simultaneous requests.  The
            # losing request returns the winner's challenge without rolling
            # back the outer transaction.
            existing = self.otp_challenge_repository.get_latest_active_for_phone(phone)
            if existing is None:
                raise
            verification_id = existing.id
            created_new_challenge = False
            expires_in_seconds = max(
                1,
                int(
                    (
                        self._normalize_datetime(existing.expires_at)
                        - datetime.now(UTC)
                    ).total_seconds()
                ),
            )
            logger.info(
                'Concurrent OTP request coalesced: phone=***%s verification_id=%s',
                phone[-2:],
                verification_id,
            )
        self.otp_challenge_repository.db.commit()
        if created_new_challenge:
            logger.info(
                'Local OTP issued: verification_id=%s phone=***%s code=%s expires_in_seconds=%s',
                verification_id,
                phone[-2:],
                code,
                expires_in_seconds,
            )
        return OTPRequestResponse(
            verification_id=verification_id,
            expires_in_seconds=expires_in_seconds,
            resend_after_seconds=self.settings.otp_resend_cooldown_seconds,
        )

    def verify_otp(
        self,
        payload: OTPVerifyRequest,
        *,
        context: AuthRequestContext | None = None,
    ) -> MobileAuthResponse:
        self._ensure_runtime_configuration()
        self._ensure_otp_available()
        phone = self._normalize_phone(payload.phone)
        context = context or AuthRequestContext(ip_address='unknown')
        self._auth_protection_service.enforce_otp_verify_limits(
            context=context,
            phone=phone,
        )
        now = datetime.now(UTC)
        challenge = self.otp_challenge_repository.get_for_update(
            payload.verification_id,
            phone=phone,
        )
        if challenge is None or challenge.consumed_at is not None:
            raise self.invalid_otp_exception()
        if self._normalize_datetime(challenge.expires_at) <= now:
            challenge.consumed_at = now
            self.otp_challenge_repository.db.commit()
            raise self.invalid_otp_exception()
        if challenge.attempt_count >= challenge.max_attempts:
            challenge.consumed_at = now
            self.otp_challenge_repository.db.commit()
            raise self.invalid_otp_exception()
        if not verify_secret_value(
            payload.code,
            challenge.code_hash,
            secret_key=self.settings.jwt_secret_key,
            purpose='mobile-otp',
        ):
            challenge.attempt_count += 1
            if challenge.attempt_count >= challenge.max_attempts:
                challenge.consumed_at = now
            self.otp_challenge_repository.db.commit()
            raise self.invalid_otp_exception()

        challenge.consumed_at = now
        self.otp_challenge_repository.db.commit()

        user = self._get_or_create_active_user(phone)
        self.user_repository.record_successful_login(user)
        self._auth_protection_service.clear_otp_verify_limit(
            context=context,
            phone=phone,
        )
        token_pair = self._create_session_for_user(user)
        return self._build_auth_response(user, token_pair)

    def dev_login(
        self,
        payload: DevLoginRequest,
        *,
        context: AuthRequestContext | None = None,
    ) -> MobileAuthResponse:
        """Exchange a locally-issued, single-use credential for a normal session.

        The credential is created by the local developer CLI, never by an HTTP
        endpoint.  This path deliberately does not create or link users.
        """
        self._ensure_dev_login_available(context or AuthRequestContext(ip_address='unknown'))
        phone = self.normalize_phone(payload.phone)
        now = datetime.now(UTC)
        challenge = self.otp_challenge_repository.get_for_update(
            payload.verification_id,
            phone=phone,
            purpose=DEV_LOGIN_PURPOSE,
        )
        if (
            challenge is None
            or challenge.consumed_at is not None
            or self._normalize_datetime(challenge.expires_at) <= now
            or challenge.attempt_count >= challenge.max_attempts
        ):
            raise self.invalid_dev_login_exception()
        if not verify_secret_value(
            payload.credential,
            challenge.code_hash,
            secret_key=self.settings.jwt_secret_key,
            purpose=DEV_LOGIN_PURPOSE,
        ):
            challenge.attempt_count += 1
            challenge.consumed_at = now
            self.otp_challenge_repository.db.commit()
            raise self.invalid_dev_login_exception()

        user = self.user_repository.get_by_id(challenge.mobile_user_id or '')
        if user is None or not user.is_active or user.phone != phone:
            challenge.consumed_at = now
            self.otp_challenge_repository.db.commit()
            raise self.invalid_dev_login_exception()

        challenge.consumed_at = now
        self.otp_challenge_repository.db.commit()
        self.user_repository.record_successful_login(user)
        return self._build_auth_response(user, self._create_session_for_user(user))

    def register_with_email(
        self,
        payload: MobileEmailRegistrationRequest,
    ) -> MobileAuthResponse:
        self._ensure_legacy_mobile_auth_available()
        self._ensure_runtime_configuration()
        email = self._normalize_email(str(payload.email))
        self._validate_password_strength(payload.password)

        if self.user_repository.find_by_email(email) is not None:
            logger.info('Mobile registration rejected for duplicate email')
            raise self.account_already_exists_exception()

        try:
            user = self.user_repository.create(
                email=email,
                password_hash=hash_password(payload.password),
            )
        except IntegrityError as exc:
            self.user_repository.db.rollback()
            logger.warning(
                'Mobile registration hit email uniqueness conflict for identifier=%s',
                log_ref(email),
            )
            raise self.account_already_exists_exception() from exc

        self._apply_registration_reward(user)
        self.user_repository.record_successful_login(user)
        token_pair = self._create_session_for_user(user)
        return self._build_auth_response(user, token_pair)

    def login_with_email(
        self,
        payload: MobileEmailLoginRequest,
        *,
        context: AuthRequestContext | None = None,
    ) -> MobileAuthResponse:
        self._ensure_legacy_mobile_auth_available()
        self._ensure_runtime_configuration()
        context = context or AuthRequestContext(ip_address='unknown')
        email = self._normalize_email(str(payload.email))
        self._auth_protection_service.ensure_login_allowed(
            auth_scope='mobile_email',
            context=context,
            identifier=email,
            captcha_id=payload.captcha_id,
            captcha_answer=payload.captcha_answer,
        )

        user = self.user_repository.find_by_email(email)
        if user is None or not user.is_active or user.password_hash is None:
            run_dummy_password_verification(payload.password)
            logger.warning(
                'Mobile login failed: ip=%s identifier=%s reason=user_not_found',
                context.ip_address,
                log_ref(email),
            )
            self._auth_protection_service.register_failed_login(
                auth_scope='mobile_email',
                context=context,
                identifier=email,
            )
            raise self.invalid_credentials_exception()

        password_verification = verify_and_upgrade_password(
            payload.password,
            user.password_hash,
        )
        if not password_verification.is_valid:
            logger.warning(
                'Mobile login failed: ip=%s identifier=%s reason=invalid_password',
                context.ip_address,
                log_ref(email),
            )
            self._auth_protection_service.register_failed_login(
                auth_scope='mobile_email',
                context=context,
                identifier=email,
            )
            raise self.invalid_credentials_exception()

        if password_verification.upgraded_hash is not None:
            self.user_repository.update_password_hash(
                user,
                password_hash=password_verification.upgraded_hash,
            )
            user = self.user_repository.get_by_id(user.id) or user

        self.user_repository.record_successful_login(user)
        self._auth_protection_service.register_successful_login(
            auth_scope='mobile_email',
            context=context,
            identifier=email,
        )
        token_pair = self._create_session_for_user(user)
        logger.info(
            'Mobile login succeeded: ip=%s identifier=%s',
            context.ip_address,
            log_ref(email),
        )
        return self._build_auth_response(user, token_pair)

    def exchange_clerk_session(
        self,
        payload: MobileClerkExchangeRequest,
        *,
        verifier: ClerkSessionVerifier,
    ) -> MobileAuthResponse:
        self._ensure_runtime_configuration()
        identity = self._verify_clerk_session(payload.session_token, verifier=verifier)
        user = self._get_or_create_user_from_clerk_identity(identity)
        self.user_repository.record_successful_login(user)
        token_pair = self._create_session_for_user(user)
        return self._build_auth_response(user, token_pair)

    def open_session_for_phone_owner(self, user_id: str, phone: str) -> MobileAuthResponse:
        """Issue a session for the account that owns ``phone`` as a verified phone.

        This is the only place a phone proof turns into tokens, and the account
        invariant is enforced here, transactionally: the account row is locked
        (SELECT ... FOR UPDATE, fresh from the database) and must be active, not
        erased and still own ``phone`` with ``phone_verified_at`` set. The login
        stamp and the session row are written in the same transaction while the
        lock is held, so a concurrent deactivation or erasure (which takes the
        same lock, see db/account_guard.py) either commits first and is seen
        here, or runs afterwards and revokes the new session. Tokens are only
        returned after that commit.
        """
        self._ensure_runtime_configuration()
        db = self.user_repository.db
        try:
            user = db.execute(
                select(MobileUser)
                .where(MobileUser.id == user_id)
                .with_for_update()
                .execution_options(populate_existing=True)
            ).scalar_one_or_none()
            if user is None or not user.is_active or user.deleted_at is not None:
                raise self.authentication_required_exception()
            if user.phone != phone or user.phone_verified_at is None:
                raise DomainHTTPException(
                    code='phone_not_verified_owner',
                    message='Этот номер нельзя использовать для входа. Обратитесь в поддержку.',
                    status_code=status.HTTP_409_CONFLICT,
                )
            user.last_login_at = datetime.now(UTC)
            session_id = uuid4().hex
            token_pair = self._generate_token_pair(user=user, session_id=session_id)
            db.add(
                MobileSession(
                    id=session_id,
                    mobile_user_id=user.id,
                    refresh_token_hash=hash_token_value(
                        token_pair.refresh_token, secret_key=self.settings.jwt_secret_key
                    ),
                    expires_at=token_pair.refresh_expires_at,
                    last_used_at=datetime.now(UTC),
                )
            )
            db.commit()
        except Exception:
            db.rollback()
            raise
        db.refresh(user)
        return self._build_auth_response(user, token_pair)

    def open_isolated_profile_a_session(
        self, authorize: Callable[[Session], MobileUser], *,
        cohort: VerifiedCohortTransition | None = None,
    ) -> MobileAuthResponse:
        """Use the existing issuer in the credential transaction; no public caller yet.

        Production always refuses this entry point. The callable must perform
        the Profile A credential check with its locked recheck before returning.
        """
        self._ensure_runtime_configuration()
        authority = self._v2_session_authority
        if not self.settings.is_test or authority is None:
            raise self.authentication_required_exception()
        db = self.user_repository.db
        if self.session_repository.db is not db:
            raise RuntimeError('Profile A issuance requires a single shared database transaction')
        try:
            authenticated = authorize(db)
            user = db.scalar(select(MobileUser).where(MobileUser.id == authenticated.id)
                             .execution_options(populate_existing=True).with_for_update())
            if user is None or not user.is_active or user.deleted_at is not None:
                raise self.authentication_required_exception()
            cred = db.scalar(select(MobilePhoneCredential).where(MobilePhoneCredential.user_id == user.id)
                             .execution_options(populate_existing=True).with_for_update())
            if cred is None or cred.state not in {'unverified', 'detached'} or cred.revoked_at is not None:
                raise self.authentication_required_exception()
            session_id, response = self.stage_isolated_profile_a_session(db, user, cred, cohort=cohort)
            if not authority.authorize_new(user.id, session_id, cred.generation):
                raise self.authentication_required_exception()
            db.commit()
            return response
        except Exception:
            db.rollback()
            raise

    def stage_isolated_profile_a_session(
        self, db: Session, user: MobileUser, credential: MobilePhoneCredential, *,
        cohort: VerifiedCohortTransition | None = None,
    ) -> tuple[str, MobileAuthResponse]:
        """Stage the common issuer's pair/row; never commit or authorize here."""
        self._ensure_runtime_configuration()
        if (not self.settings.is_test or self._v2_session_authority is None
                or db is not self.user_repository.db or db is not self.session_repository.db
                or user.id != credential.user_id or not user.is_active or user.deleted_at is not None
                or credential.state not in {'unverified', 'detached'} or credential.revoked_at is not None):
            raise self.authentication_required_exception()
        session_id = uuid4().hex
        pair = self._generate_token_pair(user=user, session_id=session_id)
        now = datetime.now(UTC)
        db.add(MobileSession(
            id=session_id, mobile_user_id=user.id, v2_credential_generation=credential.generation,
            refresh_token_hash=hash_token_value(pair.refresh_token, secret_key=self.settings.jwt_secret_key),
            expires_at=pair.refresh_expires_at, last_used_at=now,
        ))
        user.last_login_at = now
        return session_id, self._build_auth_response(user, pair, auth_state=self._v2_auth_state(credential, cohort))

    @staticmethod
    def _v2_auth_state(credential: MobilePhoneCredential, cohort: VerifiedCohortTransition | None) -> MobileAuthStateV2:
        return MobileAuthStateV2(
            phoneStatus=credential.state if credential.state in {'verified', 'unverified'} else 'absent',
            phoneVerificationDeadlineAt=profile_a_verification_deadline(
                credential, now=datetime.now(UTC), transition=cohort),
        )

    def _session_v2_auth_state(self, user: MobileUser, session: MobileSession) -> MobileAuthStateV2 | None:
        if session.v2_credential_generation is None:
            return None
        credential = self.user_repository.db.get(MobilePhoneCredential, user.id)
        if credential is None:
            raise self.authentication_required_exception()
        cohort = self._v2_cohort_reader() if self._v2_cohort_reader is not None else None
        return self._v2_auth_state(credential, cohort)

    def _ensure_v2_session_current(self, user: MobileUser, session: MobileSession) -> None:
        generation = session.v2_credential_generation
        if generation is None:
            return
        authority = self._v2_session_authority
        credential = self.user_repository.db.get(MobilePhoneCredential, user.id, populate_existing=True)
        if (authority is None or user.deleted_at is not None or credential is None
                or credential.generation != generation or credential.state not in {'unverified', 'detached', 'verified'}
                or credential.revoked_at is not None or not authority.is_current(user.id, session.id, generation)):
            raise self.authentication_required_exception()

    def refresh(self, payload: MobileRefreshRequest) -> MobileAuthResponse:
        self._ensure_runtime_configuration()
        token_payload = self._decode_token(
            payload.refresh_token,
            expected_type='refresh',
        )
        user = self._get_active_user(token_payload.subject)
        try:
            session = self._get_active_session_for_refresh(token_payload.session_id)

            if session.mobile_user_id != user.id:
                raise self.authentication_required_exception()
            if not verify_token_value(
                payload.refresh_token,
                session.refresh_token_hash,
                secret_key=self.settings.jwt_secret_key,
            ):
                raise self.authentication_required_exception()

            self._ensure_v2_session_current(user, session)
            token_pair = self._generate_token_pair(user=user, session_id=session.id)
            self.session_repository.rotate_refresh_token_in_transaction(
                session,
                refresh_token_hash=hash_token_value(
                    token_pair.refresh_token,
                    secret_key=self.settings.jwt_secret_key,
                ),
                expires_at=token_pair.refresh_expires_at,
            )
            state = self._session_v2_auth_state(user, session)
            self.session_repository.db.commit()
            return self._build_auth_response(user, token_pair, auth_state=state)
        except Exception:
            self.session_repository.db.rollback()
            raise

    def get_current_user(self, access_token: str) -> MobileCurrentUserExtendedResponse:
        user, session = self._authenticate_access_token(access_token)
        return MobileCurrentUserExtendedResponse(
            **self._serialize_user(user).model_dump(), authState=self._session_v2_auth_state(user, session),
        )

    def logout(self, access_token: str) -> None:
        user, session = self._authenticate_access_token(access_token)
        if session.mobile_user_id != user.id:
            raise self.authentication_required_exception()
        self.revoke_v2_session_authority(session)
        self.session_repository.revoke(session)

    def revoke_v2_session_authority(self, session: MobileSession) -> None:
        """Record revocation outside a restorable database, then let caller persist it."""
        generation = session.v2_credential_generation
        if generation is None:
            return
        authority = self._v2_session_authority
        try:
            revoked = authority is not None and authority.revoke(session.mobile_user_id, session.id, generation)
        except V2AuthorityUnavailable:
            revoked = False
        if not revoked:
            raise DomainHTTPException(
                code='auth_temporarily_unavailable', status_code=503,
                message='Sign out is temporarily unavailable.', headers={'Retry-After': '1'}, retry_after_seconds=1,
            )

    def authenticate_access_token(self, access_token: str) -> MobileUser:
        user, _ = self._authenticate_access_token(access_token)
        return user

    def authenticate_access_context(
        self,
        access_token: str,
    ) -> tuple[MobileUser, MobileSession]:
        return self._authenticate_access_token(access_token)

    @staticmethod
    def authentication_required_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='authentication_required',
            message='Authentication required.',
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    @staticmethod
    def invalid_otp_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='invalid_otp',
            message='Invalid verification code.',
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    @staticmethod
    def invalid_dev_login_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='dev_login_invalid',
            message='Development login credential is invalid or expired.',
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    @staticmethod
    def dev_login_unavailable_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='dev_login_unavailable',
            message='Development login is unavailable.',
            status_code=status.HTTP_404_NOT_FOUND,
        )

    @staticmethod
    def invalid_credentials_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='invalid_credentials',
            message='Неверный логин или пароль.',
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    @staticmethod
    def account_already_exists_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='account_already_exists',
            message='Аккаунт с такими данными уже существует.',
            status_code=status.HTTP_409_CONFLICT,
            details=[
                {
                    'field': 'email',
                    'message': 'Попробуйте войти или восстановить доступ.',
                }
            ],
        )

    @staticmethod
    def account_already_linked_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='account_already_linked',
            message='Этот email уже связан с другим Google-аккаунтом.',
            status_code=status.HTTP_409_CONFLICT,
            details=[
                {
                    'field': 'email',
                    'message': 'Войдите другим способом или обратитесь в Boom Bala.',
                }
            ],
        )

    @staticmethod
    def unverified_clerk_email_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='clerk_email_not_verified',
            message='Email Google-аккаунта не подтвержден.',
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            details=[
                {
                    'field': 'email',
                    'message': 'Подтвердите email в Google/Clerk и попробуйте снова.',
                }
            ],
        )

    @staticmethod
    def invalid_clerk_session_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='invalid_clerk_session',
            message='Clerk session token is invalid.',
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    @staticmethod
    def clerk_configuration_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='clerk_configuration_error',
            message='External authentication is not configured safely.',
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        )

    def _ensure_runtime_configuration(self) -> None:
        try:
            validate_runtime_configuration(self.settings)
        except ProductionConfigurationError as exc:
            raise DomainHTTPException(
                code='auth_configuration_error',
                message='Authentication configuration is not safe for this environment.',
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            ) from exc

    def _ensure_legacy_mobile_auth_available(self) -> None:
        if self.settings.is_development or self.settings.is_test:
            return
        raise self.legacy_mobile_auth_disabled_exception()

    @staticmethod
    def legacy_mobile_auth_disabled_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='legacy_mobile_auth_disabled',
            message='This authentication method is unavailable.',
            status_code=status.HTTP_404_NOT_FOUND,
        )

    def _ensure_otp_available(self) -> None:
        if not self.settings.allows_mock_otp:
            raise DomainHTTPException(
                code='otp_not_configured',
                message='Local OTP delivery is not enabled for this environment.',
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

    def _ensure_dev_login_available(self, context: AuthRequestContext) -> None:
        if not (self.settings.is_development or self.settings.is_test):
            raise self.dev_login_unavailable_exception()
        if not self.settings.dev_login_enabled:
            raise self.dev_login_unavailable_exception()
        try:
            client_ip = ip_address(context.ip_address)
            if not any(client_ip in network for network in self.settings.dev_login_networks):
                raise self.dev_login_unavailable_exception()
        except ValueError as exc:
            raise DomainHTTPException(
                code='dev_login_configuration_error',
                message='Development login is not configured safely.',
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            ) from exc

    @staticmethod
    def normalize_phone(phone: str) -> str:
        digits = ''.join(char for char in phone if char.isdigit())

        if digits.startswith('8'):
            digits = f'7{digits[1:]}'
        elif digits and not digits.startswith('7'):
            digits = f'7{digits}'

        normalized = f'+{digits}' if digits else ''
        if not PHONE_PATTERN.fullmatch(normalized):
            raise DomainHTTPException(
                code='validation_error',
                message='Phone number is invalid.',
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                details=[
                    {
                        'field': 'phone',
                        'message': 'Введите корректный номер телефона.',
                    }
                ],
            )
        return normalized

    def _normalize_phone(self, phone: str) -> str:
        return self.normalize_phone(phone)

    def _verify_clerk_session(
        self,
        session_token: str,
        *,
        verifier: ClerkSessionVerifier,
    ) -> VerifiedClerkIdentity:
        try:
            return verifier.verify(session_token)
        except ClerkConfigurationError as exc:
            logger.error('Clerk mobile auth configuration error: %s', type(exc).__name__)
            raise self.clerk_configuration_exception() from exc
        except ClerkTokenVerificationError as exc:
            logger.warning('Clerk mobile auth exchange failed: %s', exc)
            raise self.invalid_clerk_session_exception() from exc

    def _normalize_email(self, email: str) -> str:
        return email.lower().strip()

    def _validate_password_strength(self, password: str) -> None:
        try:
            validate_password_strength(
                password,
                min_length=self.settings.auth_password_min_length,
            )
        except PasswordPolicyError as exc:
            raise DomainHTTPException(
                code='weak_password',
                message='Пароль не соответствует требованиям безопасности.',
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                details=[{'field': 'password', 'message': str(exc)}],
            ) from exc

    def _get_or_create_active_user(self, phone: str) -> MobileUser:
        user = self.user_repository.find_by_phone(phone)
        if user is None:
            created = False
            try:
                user = self.user_repository.create(phone=phone)
                created = True
            except IntegrityError:
                # Two valid challenges may be verified concurrently for a new
                # phone.  The unique phone index is the final authority; use
                # the winner instead of turning that race into a 500.
                self.user_repository.db.rollback()
                user = self.user_repository.find_by_phone(phone)
                if user is None:
                    raise
            if created:
                self._apply_registration_reward(user)
            return user
        if not user.is_active:
            raise self.authentication_required_exception()
        return user

    def _get_or_create_user_from_clerk_identity(
        self,
        identity: VerifiedClerkIdentity,
    ) -> MobileUser:
        """Resolve a Clerk identity to exactly one mobile account (F-03).

        Rules:
        * the Clerk user id is the identity anchor; a known id signs in as is;
        * an email is linked only when it was proven by Clerk; an account whose
          email was never proven (legacy profile edit/registration) is never
          linked automatically. Its unproven claim is released instead, so the
          verified owner is neither hijacked nor locked out;
        * a proven email held by another Clerk user is a genuine conflict;
        * email is never the identity: a known Clerk user signs in without
          one (Apple returns name/email only on the first authorization, and
          Hide My Email relays may later be turned off). A proven email is
          required only to create a new account.
        """
        proven = bool(identity.email and identity.email_verified)
        email = self._normalize_email(identity.email) if proven else None

        user = self.user_repository.find_by_clerk_user_id(identity.clerk_user_id)
        if user is not None:
            if not user.is_active:
                raise self.authentication_required_exception()
            if email is not None and user.email == email and user.email_verified_at is None:
                user = self.user_repository.update(
                    user,
                    email_verified_at=datetime.now(UTC),
                )
            return user

        if email is None:
            raise self.unverified_clerk_email_exception()

        db = self.user_repository.db
        try:
            holder = self.user_repository.find_by_email_for_update(email)
            if holder is not None:
                if holder.email_verified_at is not None:
                    db.rollback()
                    if not holder.is_active:
                        raise self.authentication_required_exception()
                    raise self.account_already_linked_exception()
                logger.warning(
                    'Clerk exchange released unverified email claim: holder_user_id=%s '
                    'identifier=%s',
                    holder.id,
                    log_ref(email),
                )
                holder.email = None
                db.flush()

            user = self.user_repository.create(
                email=email,
                clerk_user_id=identity.clerk_user_id,
                first_name=identity.first_name,
                last_name=identity.last_name,
                avatar_url=identity.avatar_url,
                email_verified_at=datetime.now(UTC),
                commit=False,
            )
            # UNIQUE(provider, subject) also guards concurrent registration.
            self.user_repository.add_identity(user, subject=identity.clerk_user_id, method=identity.method)
            db.commit()
            db.refresh(user)
        except IntegrityError as exc:
            db.rollback()
            # A concurrent exchange for the same Clerk user won the unique
            # index: sign in as that account instead of failing the race.
            winner = self.user_repository.find_by_clerk_user_id(identity.clerk_user_id)
            if winner is not None and winner.is_active:
                return winner
            logger.warning(
                'Clerk mobile auth exchange hit uniqueness conflict: clerk_user_id=%s identifier=%s',
                identity.clerk_user_id,
                log_ref(email),
            )
            raise self.account_already_linked_exception() from exc
        except Exception:
            db.rollback()
            raise

        self._apply_registration_reward(user)
        return user

    def _apply_registration_reward(self, user: MobileUser) -> None:
        if self.loyalty_service is None:
            return
        try:
            self.loyalty_service.apply_event(
                user_id=user.id,
                event_type='registration',
                source_type='mobile_user',
                source_id=user.id,
                cash_amount_kzt=None,
                idempotency_key=f'registration:{user.id}',
            )
            self.user_repository.db.commit()
        except Exception:
            self.user_repository.db.rollback()
            logger.exception('Registration loyalty reward failed user_id=%s', user.id)

    def _create_session_for_user(self, user: MobileUser) -> TokenPair:
        session_id = uuid4().hex
        token_pair = self._generate_token_pair(user=user, session_id=session_id)
        self.session_repository.create(
            session_id=session_id,
            mobile_user_id=user.id,
            refresh_token_hash=hash_token_value(
                token_pair.refresh_token,
                secret_key=self.settings.jwt_secret_key,
            ),
            expires_at=token_pair.refresh_expires_at,
        )
        return token_pair

    def _generate_token_pair(
        self,
        *,
        user: MobileUser,
        session_id: str,
    ) -> TokenPair:
        return create_mobile_token_pair(
            secret_key=self.settings.jwt_secret_key,
            user_id=user.id,
            role=MOBILE_AUTH_ROLE,
            session_id=session_id,
            access_token_ttl_minutes=self.settings.jwt_access_token_ttl_minutes,
            refresh_token_ttl_days=self.settings.jwt_refresh_token_ttl_days,
        )

    def _get_active_user(self, user_id: str) -> MobileUser:
        user = self.user_repository.get_by_id(user_id)
        if user is None or not user.is_active:
            raise self.authentication_required_exception()
        return user

    def _get_active_session(self, session_id: str) -> MobileSession:
        session = self.session_repository.get_by_id(session_id)
        if session is None or session.revoked_at is not None:
            raise self.authentication_required_exception()
        if self._normalize_datetime(session.expires_at) <= datetime.now(UTC):
            raise self.authentication_required_exception()
        return session

    def _get_active_session_for_refresh(self, session_id: str) -> MobileSession:
        session = self.session_repository.get_by_id_for_update(session_id)
        if session is None or session.revoked_at is not None:
            raise self.authentication_required_exception()
        if self._normalize_datetime(session.expires_at) <= datetime.now(UTC):
            raise self.authentication_required_exception()
        return session

    def _authenticate_access_token(self, access_token: str) -> tuple[MobileUser, MobileSession]:
        self._ensure_runtime_configuration()
        token_payload = self._decode_token(access_token, expected_type='access')
        user = self._get_active_user(token_payload.subject)
        session = self._get_active_session(token_payload.session_id)
        if session.mobile_user_id != user.id:
            raise self.authentication_required_exception()
        self._ensure_v2_session_current(user, session)
        return user, session

    def _decode_token(self, token: str, *, expected_type: str):
        try:
            return decode_mobile_token(
                token,
                secret_key=self.settings.jwt_secret_key,
                expected_type=expected_type,
            )
        except TokenValidationError as exc:
            raise self.authentication_required_exception() from exc

    def _build_auth_response(
        self,
        user: MobileUser,
        token_pair: TokenPair,
        *, auth_state: MobileAuthStateV2 | None = None,
    ) -> MobileAuthResponse:
        return MobileAuthResponse(
            authState=auth_state,
            access_token=token_pair.access_token,
            refresh_token=token_pair.refresh_token,
            token_type='bearer',
            expires_in_seconds=token_pair.access_expires_in_seconds,
            refresh_expires_in_seconds=token_pair.refresh_expires_in_seconds,
            user=self._serialize_user(user),
        )

    def _serialize_user(self, user: MobileUser) -> MobileCurrentUserResponse:
        return MobileCurrentUserResponse(
            id=user.id,
            phone=user.phone,
            email=user.email,
        )

    def _normalize_datetime(self, value: datetime) -> datetime:
        if value.tzinfo is None:
            return value.replace(tzinfo=UTC)
        return value.astimezone(UTC)

    @property
    def _auth_protection_service(self) -> AuthProtectionService:
        if self.auth_protection_service is None:
            raise RuntimeError('Auth protection service is not configured.')
        return self.auth_protection_service
