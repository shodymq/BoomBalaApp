from __future__ import annotations

from datetime import UTC, datetime, timedelta
import base64
import binascii
import hashlib
import hmac
import ipaddress
import json
import logging
from uuid import uuid4

from fastapi import status

from ...core.config.settings import Settings, get_settings
from ...core.config.validation import (
    ProductionConfigurationError,
    validate_runtime_configuration,
)
from ...core.exceptions.http import DomainHTTPException
from ...core.security.passwords import (
    hash_password,
    run_dummy_password_verification,
    verify_and_upgrade_password,
)
from ...core.security.tokens import (
    TokenPair,
    TokenPayload,
    TokenValidationError,
    create_admin_token_pair,
    decode_admin_token,
    hash_token_value,
    verify_token_value,
)
from ...db.models.admin_session import AdminSession
from ...db.models.admin_user import AdminUser
from ...db.repositories.admin_session_repository import AdminSessionRepository
from ...db.repositories.admin_user_repository import AdminUserRepository
from ..auth_security.dependencies import AuthRequestContext
from ..auth_security.service import AuthProtectionService
from .constants import ADMIN_ROLES, DEFAULT_ADMIN_ROLE
from .schemas import (
    StaffAccessTokenResponse,
    AdminAuthResponse,
    AdminCurrentUserResponse,
    AdminLoginRequest,
    AdminRefreshRequest,
)

logger = logging.getLogger(__name__)


class AdminAuthService:
    def __init__(
        self,
        *,
        user_repository: AdminUserRepository | None = None,
        session_repository: AdminSessionRepository | None = None,
        auth_protection_service: AuthProtectionService | None = None,
        settings: Settings | None = None,
    ) -> None:
        self.user_repository = user_repository or AdminUserRepository()
        self.session_repository = session_repository or AdminSessionRepository()
        self.settings = settings or get_settings()
        self.auth_protection_service = auth_protection_service

    def login(
        self,
        payload: AdminLoginRequest,
        *,
        context: AuthRequestContext | None = None,
    ) -> AdminAuthResponse:
        self._ensure_runtime_configuration()
        self._ensure_bootstrap_admin()
        context = context or AuthRequestContext(ip_address='unknown')
        email = str(payload.email).lower().strip()
        self._auth_protection_service.ensure_login_allowed(
            auth_scope='admin_email',
            context=context,
            identifier=email,
            captcha_id=payload.captcha_id,
            captcha_answer=payload.captcha_answer,
        )

        user = self.user_repository.find_by_email(email)
        if user is None or not user.is_active:
            run_dummy_password_verification(payload.password)
            logger.warning(
                'Admin login failed: ip=%s identifier=%s reason=user_not_found',
                context.ip_address,
                email,
            )
            self._auth_protection_service.register_failed_login(
                auth_scope='admin_email',
                context=context,
                identifier=email,
            )
            raise self.invalid_credentials_exception()
        if user.role not in ADMIN_ROLES:
            run_dummy_password_verification(payload.password)
            self._auth_protection_service.register_failed_login(
                auth_scope='admin_email',
                context=context,
                identifier=email,
            )
            logger.warning(
                'Admin login failed: ip=%s identifier=%s reason=invalid_role',
                context.ip_address,
                email,
            )
            raise self.invalid_credentials_exception()

        password_verification = verify_and_upgrade_password(
            payload.password,
            user.password_hash,
        )
        if not password_verification.is_valid:
            logger.warning(
                'Admin login failed: ip=%s identifier=%s reason=invalid_password',
                context.ip_address,
                email,
            )
            self._auth_protection_service.register_failed_login(
                auth_scope='admin_email',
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
            auth_scope='admin_email',
            context=context,
            identifier=email,
        )
        token_pair = self._create_session_for_user(user)
        logger.info(
            'Admin login succeeded: ip=%s identifier=%s role=%s',
            context.ip_address,
            email,
            user.role,
        )
        return self._build_auth_response(user, token_pair)

    def refresh(self, payload: AdminRefreshRequest) -> AdminAuthResponse:
        self._ensure_runtime_configuration()
        token_payload = self._decode_token(
            payload.refresh_token,
            expected_type='refresh',
        )
        user = self._get_active_user(token_payload.subject)
        session = self._get_active_session(token_payload.session_id)

        if session.admin_user_id != user.id:
            raise self.authentication_required_exception()
        if not verify_token_value(
            payload.refresh_token,
            session.refresh_token_hash,
            secret_key=self.settings.jwt_secret_key,
        ):
            raise self.authentication_required_exception()

        token_pair = self._rotate_session_for_user(user, session)
        return self._build_auth_response(user, token_pair)

    def get_current_user(self, access_token: str) -> AdminCurrentUserResponse:
        self._ensure_runtime_configuration()
        token_payload = self._decode_token(access_token, expected_type='access')
        user = self._get_active_user(token_payload.subject)
        session = self._get_active_session(token_payload.session_id)
        if session.admin_user_id != user.id:
            raise self.authentication_required_exception()
        return self._serialize_user(user)

    def logout(self, access_token: str) -> None:
        self._ensure_runtime_configuration()
        token_payload = self._decode_token(access_token, expected_type='access')
        user = self._get_active_user(token_payload.subject)
        session = self._get_active_session(token_payload.session_id)
        if session.admin_user_id != user.id:
            raise self.authentication_required_exception()
        self.session_repository.revoke(session)

    @staticmethod
    def invalid_credentials_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='invalid_credentials',
            message='Неверный логин или пароль.',
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    @staticmethod
    def authentication_required_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='authentication_required',
            message='Authentication required.',
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    @staticmethod
    def authorization_required_exception() -> DomainHTTPException:
        return DomainHTTPException(
            code='insufficient_role',
            message='You do not have access to this resource.',
            status_code=status.HTTP_403_FORBIDDEN,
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

    def _ensure_bootstrap_admin(self) -> None:
        if self.user_repository.exists_any():
            return

        bootstrap_email = self.settings.bootstrap_admin_email
        bootstrap_password = self.settings.bootstrap_admin_password
        if not bootstrap_email or not bootstrap_password:
            raise DomainHTTPException(
                code='admin_bootstrap_required',
                message='Admin bootstrap credentials are not configured.',
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        role = (
            self.settings.admin_seed_role
            if self.settings.admin_seed_role in ADMIN_ROLES
            else DEFAULT_ADMIN_ROLE
        )
        self.user_repository.create(
            email=bootstrap_email,
            full_name=self.settings.admin_seed_full_name,
            password_hash=hash_password(bootstrap_password),
            role=role,
        )

    def issue_staff_access_token(
        self,
        email: str,
        *,
        presented_service_token: str | None,
        staff_assertion: str | None,
        source_ip: str | None = None,
        request_id: str | None = None,
    ) -> StaffAccessTokenResponse:
        """Server-to-server bridge: the CRM has authenticated this staff member itself and asks for an access token.

        The service token is compared in constant time. The email is never logged. The refresh token is stored but
        never returned, so the bridge token cannot be renewed; the CRM asks again per request.
        """
        expected = self.settings.crm_service_token
        if not expected or len(expected) < 32:
            raise DomainHTTPException(
                code='crm_service_unavailable',
                message='The staff token bridge is not configured.',
                status_code=503,
            )
        if not self._bridge_source_allowed(source_ip):
            raise DomainHTTPException(
                code='bridge_source_forbidden',
                message='The staff token bridge is not reachable from this address.',
                status_code=403,
            )
        if not presented_service_token or not hmac.compare_digest(presented_service_token, expected):
            raise DomainHTTPException(
                code='service_token_invalid',
                message='Service authentication failed.',
                status_code=401,
            )
        assertion = self._verify_staff_assertion(staff_assertion, request_id=request_id)
        if assertion['email'] != email.lower().strip():
            raise DomainHTTPException(
                code='crm_staff_identity_mismatch',
                message='The CRM staff assertion does not match the requested staff account.',
                status_code=403,
            )
        user = self.user_repository.find_by_email(assertion['email'])
        if user is None or not user.is_active or user.role not in ADMIN_ROLES:
            raise DomainHTTPException(
                code='staff_not_linked',
                message='This staff account is not linked to an active FastAPI admin.',
                status_code=403,
            )
        expected_api_role = {'owner': 'super_admin', 'manager': 'sales_manager'}.get(assertion['platform_role'])
        if expected_api_role is None or user.role != expected_api_role:
            raise DomainHTTPException(
                code='crm_staff_role_mismatch',
                message='The Platform and FastAPI staff roles do not match.',
                status_code=403,
            )
        ttl_minutes = min(self.settings.crm_bridge_access_ttl_minutes, self.settings.jwt_access_token_ttl_minutes)
        expires_at = datetime.now(UTC) + timedelta(minutes=ttl_minutes)
        existing = self.session_repository.get_active_bridge_session(user.id)
        if existing is None:
            candidate_session_id = uuid4().hex
            token_pair = create_admin_token_pair(
                secret_key=self.settings.jwt_secret_key,
                user_id=user.id,
                role=user.role,
                session_id=candidate_session_id,
                access_token_ttl_minutes=ttl_minutes,
                refresh_token_ttl_days=self.settings.jwt_refresh_token_ttl_days,
            )
            session = self.session_repository.create_bridge_session_or_get_existing(
                session_id=candidate_session_id,
                admin_user_id=user.id,
                refresh_token_hash=hash_token_value(
                    token_pair.refresh_token,
                    secret_key=self.settings.jwt_secret_key,
                ),
                expires_at=expires_at,
            )
            if session.id != candidate_session_id:
                # Another CRM request won the insert race. Rebuild the JWT
                # against the session that actually survived the unique index.
                token_pair = create_admin_token_pair(
                    secret_key=self.settings.jwt_secret_key,
                    user_id=user.id,
                    role=user.role,
                    session_id=session.id,
                    access_token_ttl_minutes=ttl_minutes,
                    refresh_token_ttl_days=self.settings.jwt_refresh_token_ttl_days,
                )
                self.session_repository.renew_bridge_session(
                    session,
                    refresh_token_hash=hash_token_value(
                        token_pair.refresh_token,
                        secret_key=self.settings.jwt_secret_key,
                    ),
                    expires_at=expires_at,
                )
        else:
            session = existing
            token_pair = create_admin_token_pair(
                secret_key=self.settings.jwt_secret_key,
                user_id=user.id,
                role=user.role,
                session_id=session.id,
                access_token_ttl_minutes=ttl_minutes,
                refresh_token_ttl_days=self.settings.jwt_refresh_token_ttl_days,
            )
            # Access tokens reference the same short-lived row, so issuing a
            # second token cannot invalidate an in-flight concurrent request.
            self.session_repository.renew_bridge_session(
                session,
                refresh_token_hash=hash_token_value(
                    token_pair.refresh_token,
                    secret_key=self.settings.jwt_secret_key,
                ),
                expires_at=expires_at,
            )
        logger.info(
            'crm staff bridge token issued',
            extra={'admin_user_id': user.id, 'session_id': session.id, 'request_id': request_id or ''},
        )
        return StaffAccessTokenResponse(
            access_token=token_pair.access_token,
            token_type='bearer',
            expires_in_seconds=token_pair.access_expires_in_seconds,
            user=self._serialize_user(user),
        )

    def _create_session_for_user(self, user: AdminUser) -> TokenPair:
        session_id = uuid4().hex
        token_pair = self._generate_token_pair(user=user, session_id=session_id)
        self.session_repository.create(
            session_id=session_id,
            admin_user_id=user.id,
            refresh_token_hash=hash_token_value(
                token_pair.refresh_token,
                secret_key=self.settings.jwt_secret_key,
            ),
            expires_at=token_pair.refresh_expires_at,
        )
        return token_pair

    def _rotate_session_for_user(
        self,
        user: AdminUser,
        session: AdminSession,
    ) -> TokenPair:
        token_pair = self._generate_token_pair(user=user, session_id=session.id)
        self.session_repository.rotate_refresh_token(
            session,
            refresh_token_hash=hash_token_value(
                token_pair.refresh_token,
                secret_key=self.settings.jwt_secret_key,
            ),
            expires_at=token_pair.refresh_expires_at,
        )
        return token_pair

    def _bridge_source_allowed(self, source_ip: str | None) -> bool:
        if not source_ip:
            return False
        try:
            candidate = ipaddress.ip_address(source_ip)
        except ValueError:
            return False
        for entry in self.settings.crm_bridge_allowed_ips.split(','):
            entry = entry.strip()
            if not entry:
                continue
            try:
                if candidate in ipaddress.ip_network(entry, strict=False):
                    return True
            except ValueError:
                continue
        return False

    def _verify_staff_assertion(
        self,
        assertion: str | None,
        *,
        request_id: str | None,
    ) -> dict[str, str]:
        secret = self.settings.crm_staff_assertion_secret
        if not secret or len(secret) < 32:
            raise DomainHTTPException(
                code='crm_service_unavailable',
                message='The CRM staff assertion key is not configured.',
                status_code=503,
            )
        if not assertion:
            raise DomainHTTPException(
                code='crm_staff_assertion_required',
                message='A signed CRM staff assertion is required.',
                status_code=401,
            )
        parts = assertion.split('.')
        if len(parts) != 3 or parts[0] != 'v1':
            raise DomainHTTPException(
                code='crm_staff_assertion_invalid',
                message='The CRM staff assertion is invalid.',
                status_code=401,
            )
        encoded_payload = parts[1]
        expected_signature = hmac.new(
            secret.encode('utf-8'),
            encoded_payload.encode('ascii'),
            hashlib.sha256,
        ).hexdigest()
        if not hmac.compare_digest(parts[2], expected_signature):
            raise DomainHTTPException(
                code='crm_staff_assertion_invalid',
                message='The CRM staff assertion is invalid.',
                status_code=401,
            )
        try:
            padded = encoded_payload + '=' * (-len(encoded_payload) % 4)
            claims = json.loads(base64.urlsafe_b64decode(padded.encode('ascii')))
            staff_id = claims['staffId']
            claimed_email = claims['email'].lower().strip()
            platform_role = claims['platformRole']
            issued_at = int(claims['issuedAt'])
            expires_at = int(claims['expiresAt'])
            claimed_request_id = claims['requestId']
        except (AttributeError, ValueError, KeyError, TypeError, binascii.Error, json.JSONDecodeError, UnicodeError):
            raise DomainHTTPException(
                code='crm_staff_assertion_invalid',
                message='The CRM staff assertion is invalid.',
                status_code=401,
            ) from None
        now = int(datetime.now(UTC).timestamp())
        if (
            not isinstance(staff_id, str)
            or not staff_id
            or not isinstance(claimed_email, str)
            or not claimed_email
            or not isinstance(platform_role, str)
            or platform_role not in {'owner', 'manager', 'editor'}
            or not isinstance(claimed_request_id, str)
            or claimed_request_id != request_id
            or issued_at > now + 5
            or expires_at <= now
            or expires_at - issued_at > self.settings.crm_staff_assertion_ttl_seconds
        ):
            raise DomainHTTPException(
                code='crm_staff_assertion_expired',
                message='The CRM staff assertion is expired or outside its request window.',
                status_code=401,
            )
        return {'email': claimed_email, 'platform_role': platform_role}

    def _generate_token_pair(
        self,
        *,
        user: AdminUser,
        session_id: str,
    ) -> TokenPair:
        return create_admin_token_pair(
            secret_key=self.settings.jwt_secret_key,
            user_id=user.id,
            role=user.role,
            session_id=session_id,
            access_token_ttl_minutes=self.settings.jwt_access_token_ttl_minutes,
            refresh_token_ttl_days=self.settings.jwt_refresh_token_ttl_days,
        )

    def _get_active_user(self, user_id: str) -> AdminUser:
        user = self.user_repository.get_by_id(user_id)
        if user is None or not user.is_active:
            raise self.authentication_required_exception()
        if user.role not in ADMIN_ROLES:
            raise self.authentication_required_exception()
        return user

    def _get_active_session(self, session_id: str) -> AdminSession:
        session = self.session_repository.get_by_id(session_id)
        if session is None or session.revoked_at is not None:
            raise self.authentication_required_exception()
        if self._normalize_datetime(session.expires_at) <= datetime.now(UTC):
            raise self.authentication_required_exception()
        return session

    def _decode_token(self, token: str, *, expected_type: str) -> TokenPayload:
        try:
            return decode_admin_token(
                token,
                secret_key=self.settings.jwt_secret_key,
                expected_type=expected_type,
            )
        except TokenValidationError as exc:
            raise self.authentication_required_exception() from exc

    def _build_auth_response(
        self,
        user: AdminUser,
        token_pair: TokenPair,
    ) -> AdminAuthResponse:
        return AdminAuthResponse(
            access_token=token_pair.access_token,
            refresh_token=token_pair.refresh_token,
            token_type='bearer',
            expires_in_seconds=token_pair.access_expires_in_seconds,
            refresh_expires_in_seconds=token_pair.refresh_expires_in_seconds,
            user=self._serialize_user(user),
        )

    def _serialize_user(self, user: AdminUser) -> AdminCurrentUserResponse:
        return AdminCurrentUserResponse(
            id=user.id,
            email=user.email,
            full_name=user.full_name,
            role=user.role,
            branch_id=user.branch_id,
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
