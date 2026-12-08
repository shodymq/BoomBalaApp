from __future__ import annotations

import logging
import re
from dataclasses import dataclass
from typing import TYPE_CHECKING
from urllib.parse import urlparse

from sqlalchemy.engine import make_url
from sqlalchemy.exc import ArgumentError

from ..storage.backend import SUPPORTED_STORAGE_BACKENDS
from ..security.stage_device import public_key as stage_device_public_key
from .settings import parse_trusted_proxy_cidrs

if TYPE_CHECKING:
    from .settings import Settings

logger = logging.getLogger(__name__)


class ProductionConfigurationError(RuntimeError):
    """Raised when production would start with an unsafe configuration."""


@dataclass(frozen=True)
class RuntimeConfigurationStatus:
    environment: str
    mock_payment_enabled: bool
    push_enabled: bool
    development_seed_enabled: bool


_INSECURE_JWT_SECRETS = frozenset(
    {'replace-me', 'change-me', 'changeme', 'secret', 'secret-key'}
)
_INSECURE_ADMIN_PASSWORDS = frozenset(
    {'ChangeMe123!', 'change-me', 'password', 'password123'}
)
_INSECURE_ADMIN_EMAILS = frozenset({'admin@starkids.kz'})
_PLACEHOLDER_HOSTS = frozenset({'example.com', 'example.org'})
_REDIS_PLACEHOLDER_HOSTS = frozenset(
    {
        'example.com',
        'example.org',
        'change_me',
        'change-me',
        'changeme',
        'replace_me',
        'replace-me',
        'your-redis-host',
    }
)
_INSECURE_TICKET_QR_SECRETS = frozenset(
    {'replace-me', 'change-me', 'changeme', 'secret', 'secret-key'}
)
_SUPPORTED_PRODUCTION_DATABASE_DRIVERS = frozenset({'postgresql+psycopg'})


def validate_runtime_configuration(settings: Settings) -> RuntimeConfigurationStatus:
    """Validate process-level configuration before serving requests.

    Development and test environments intentionally retain local fixtures and mock
    OTP/payment behavior. Production is fail-fast: an unsafe process must not start.
    """

    status = RuntimeConfigurationStatus(
        environment=settings.normalized_app_env,
        mock_payment_enabled=settings.freedompay_mock_mode,
        push_enabled=settings.fcm_is_configured,
        development_seed_enabled=settings.development_seed_enabled,
    )
    storage_error = _storage_configuration_error(settings)
    if storage_error:
        raise ProductionConfigurationError(storage_error)
    dev_login_error = _dev_login_configuration_error(settings)
    if dev_login_error:
        raise ProductionConfigurationError(dev_login_error)
    stage_login_error = stage_synthetic_login_configuration_error(settings)
    if stage_login_error:
        raise ProductionConfigurationError(stage_login_error)

    # Settings validates the allowlist at construction time.  Keep the
    # explicit branches here as a defense in depth for callers that mutate a
    # Settings instance after construction.
    if settings.is_development or settings.is_test:
        trusted_proxy_error = _trusted_proxy_configuration_error(
            settings.trusted_proxy_cidrs,
            required=False,
        )
        if trusted_proxy_error:
            raise ProductionConfigurationError(trusted_proxy_error)
        if settings.requires_explicit_jwt_secret and _is_unsafe_jwt_secret(
            settings.jwt_secret_key
        ):
            raise ProductionConfigurationError(
                'JWT_SECRET_KEY must be a unique value of at least 32 characters'
            )
        wa_errors = whatsapp_otp_configuration_errors(settings)
        if wa_errors:
            raise ProductionConfigurationError('; '.join(wa_errors))
        return status

    if not (settings.is_production or settings.is_staging):
        raise ProductionConfigurationError(
            'APP_ENV must be one of: development, test, staging, production'
        )

    errors: list[str] = []
    if _is_unsafe_jwt_secret(settings.jwt_secret_key):
        errors.append('JWT_SECRET_KEY must be a unique value of at least 32 characters')
    if _is_unsafe_ticket_qr_secret(settings.ticket_qr_secret):
        errors.append('TICKET_QR_SECRET must be a unique value of at least 32 characters')

    admin_email = (settings.admin_seed_email or '').strip()
    admin_password = (settings.admin_seed_password or '').strip()
    if admin_email or admin_password:
        if not admin_email or not admin_password:
            errors.append('ADMIN_SEED_EMAIL and ADMIN_SEED_PASSWORD must be provided together')
        elif (
            admin_password.lower()
            in {value.lower() for value in _INSECURE_ADMIN_PASSWORDS}
            or admin_email.lower() in _INSECURE_ADMIN_EMAILS
        ):
            errors.append('ADMIN_SEED credentials use a known development default')

    # Provider credentials are required only when online payments can run. With
    # ONLINE_PAYMENTS_ENABLED=false (release V1) the API starts without them:
    # every new payment fails closed in mobile_payments/gate.py and a provider
    # callback without a configured secret is rejected. Anything that *is* set
    # is still checked (no mock mode, no placeholders, no local URLs).
    freedompay_values = (
        settings.freedompay_merchant_id, settings.freedompay_secret_key,
    )
    freedompay_partially_set = any(v and v.strip() for v in freedompay_values)
    if settings.payment_provider == 'freedompay':
        if settings.freedompay_mock_mode:
            errors.append('FREEDOMPAY_MOCK_MODE must be false')
        if settings.is_production and settings.freedompay_testing_mode and (
            settings.online_payments_enabled or freedompay_partially_set
        ):
            errors.append('FREEDOMPAY_TESTING_MODE must be false')
        payments_possible = settings.online_payments_enabled or freedompay_partially_set
        if payments_possible and not settings.is_freedompay_configured:
            errors.append(
                'FreedomPay merchant, secret, base, result, success and failure settings are required'
            )
        elif payments_possible and any(
            _is_placeholder_credential(value)
            for value in (
                settings.freedompay_merchant_id,
                settings.freedompay_secret_key,
            )
        ):
            errors.append('FreedomPay merchant and secret must not use placeholder values')
    elif settings.payment_provider == 'kaspi' and (
        settings.online_payments_enabled
        or any(v and str(v).strip() for v in (settings.kaspi_service_name, settings.kaspi_service_id))
    ):
        kaspi_error = _kaspi_configuration_error(settings)
        if kaspi_error:
            errors.append(kaspi_error)

    if settings.otp_mock_mode:
        errors.append('OTP mock authentication is not allowed')

    if _is_default_database_url(settings.database_url, settings.default_database_url):
        errors.append('DATABASE_URL must be explicitly configured for production')
    database_error = _production_database_configuration_error(settings.database_url)
    if database_error:
        errors.append(database_error)
    if any(_is_local_url(origin) for origin in settings.cors_origins_list):
        errors.append('BACKEND_CORS_ORIGINS must not contain localhost in production')
    cors_error = _cors_origins_configuration_error(settings.cors_origins_list)
    if cors_error:
        errors.append(cors_error)
    if settings.is_production:
        consent_versions = settings.privacy_consent_accepted_versions_list
        if not consent_versions:
            errors.append('PRIVACY_CONSENT_ACCEPTED_VERSIONS is required in production')
        elif any(is_placeholder_consent_version(v) for v in consent_versions):
            errors.append('PRIVACY_CONSENT_ACCEPTED_VERSIONS must not contain placeholder versions')
    if settings.payment_provider == 'freedompay' and any(
        _is_local_url(url) or _is_placeholder_url(url)
        for url in (
            settings.freedompay_base_url,
            settings.freedompay_result_url,
            settings.freedompay_success_url,
            settings.freedompay_failure_url,
        )
        if url
    ):
        errors.append('FreedomPay URLs must not point to localhost in production')
    redis_error = _redis_configuration_error(settings.redis_url)
    if redis_error:
        errors.append(redis_error)
    trusted_proxy_error = _trusted_proxy_configuration_error(
        settings.trusted_proxy_cidrs,
        required=True,
    )
    if trusted_proxy_error:
        errors.append(trusted_proxy_error)
    identity_error = (
        _closed_iphone_staging_runtime_error(settings)
        if settings.is_staging and settings.stage_synthetic_login_enabled
        else _clerk_configuration_error(settings)
    )
    if identity_error:
        errors.append(identity_error)
    errors.extend(_whatsapp_otp_configuration_errors(settings))

    if errors:
        raise ProductionConfigurationError('; '.join(errors))
    return status


_PLACEHOLDER_CONSENT_MARKERS = ('pending', 'placeholder', 'todo', 'draft', 'example', 'tbd')


def is_placeholder_consent_version(value: str) -> bool:
    lowered = value.strip().lower()
    return not lowered or any(marker in lowered for marker in _PLACEHOLDER_CONSENT_MARKERS)


_EXPLICIT_HTTPS_ORIGIN = re.compile(
    r'^https://[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+(?::\d{1,5})?$'
)


def _cors_origins_configuration_error(origins: list[str]) -> str | None:
    """F-07: credentialed CORS needs an exact list of HTTPS origins.

    Starlette echoes the request Origin for ``*`` when credentials are
    allowed, so a wildcard (or ``null``/plain HTTP/path-bearing entries) would
    let any site make authenticated calls.
    """
    for origin in origins:
        if not _EXPLICIT_HTTPS_ORIGIN.fullmatch(origin.lower()):
            return (
                'BACKEND_CORS_ORIGINS must list explicit https:// origins '
                '(no wildcard, null, path or plain http)'
            )
    return None


_GRAPH_VERSION = re.compile(r'v\d{1,3}\.\d{1,2}')
_GRAPH_NUMBER_ID = re.compile(r'\d{6,20}')
_TEMPLATE_NAME = re.compile(r'[a-z0-9_]{1,512}')
_PLACEHOLDER_VERSION_MARKERS = ('pending', 'placeholder', 'todo', 'changeme', 'change_me', 'example')


def runtime_configuration_warnings(settings: Settings) -> list[str]:
    """Settings that do not stop the API but leave a feature failing closed."""
    warnings: list[str] = []
    if not settings.privacy_consent_accepted_versions_list and not settings.is_production:
        warnings.append(
            'PRIVACY_CONSENT_ACCEPTED_VERSIONS is empty: onboarding accepts any consent version outside production'
        )
    if settings.whatsapp_otp_enabled and not settings.whatsapp_otp_registration_enabled:
        warnings.append('WhatsApp OTP: existing verified-phone accounts only; new phone-only registration is off')
    return warnings


def whatsapp_otp_configuration_errors(settings: Settings) -> list[str]:
    """Problems that make the WhatsApp OTP feature unsafe to enable. Empty when
    the feature is off (the default)."""
    if not settings.whatsapp_otp_enabled:
        return []
    errors: list[str] = []
    prod_like = settings.is_production or settings.is_staging
    if settings.whatsapp_otp_provider not in {'meta', 'console'}:
        errors.append('WHATSAPP_OTP_PROVIDER must be meta')
    if settings.whatsapp_otp_provider == 'console' and prod_like:
        errors.append('WHATSAPP_OTP_PROVIDER=console is allowed only in development and test')
    if settings.whatsapp_otp_provider == 'meta':
        for name in (
            'whatsapp_cloud_api_version',
            'whatsapp_cloud_phone_number_id',
            'whatsapp_cloud_access_token',
            'whatsapp_otp_template_name',
        ):
            if not (getattr(settings, name) or '').strip():
                errors.append(f'{name.upper()} is required when WHATSAPP_OTP_ENABLED=true')
        if not settings.whatsapp_cloud_api_base.startswith('https://'):
            errors.append('WHATSAPP_CLOUD_API_BASE must be https')
        version = (settings.whatsapp_cloud_api_version or '').strip()
        if version and not _GRAPH_VERSION.fullmatch(version):
            errors.append('WHATSAPP_CLOUD_API_VERSION must look like v23.0')
        number_id = (settings.whatsapp_cloud_phone_number_id or '').strip()
        if number_id and not _GRAPH_NUMBER_ID.fullmatch(number_id):
            errors.append('WHATSAPP_CLOUD_PHONE_NUMBER_ID must be the numeric phone-number ID')
        template = (settings.whatsapp_otp_template_name or '').strip()
        if template and not _TEMPLATE_NAME.fullmatch(template):
            errors.append('WHATSAPP_OTP_TEMPLATE_NAME must be lowercase letters, digits and underscores')
    if settings.whatsapp_otp_registration_enabled and prod_like:
        acceptance = (settings.whatsapp_otp_phone_only_risk_acceptance or '').strip().lower()
        if not acceptance or any(m in acceptance for m in _PLACEHOLDER_VERSION_MARKERS):
            errors.append(
                'WHATSAPP_OTP_REGISTRATION_ENABLED=true requires WHATSAPP_OTP_PHONE_ONLY_RISK_ACCEPTANCE '
                '(recorded acceptance of the recycled-number risk)'
            )
    key = settings.whatsapp_otp_hmac_key or ''
    if len(key) < 32 or key == settings.jwt_secret_key:
        errors.append('WHATSAPP_OTP_HMAC_KEY must be a dedicated value of at least 32 characters')
    if prod_like and not settings.redis_url:
        errors.append('REDIS_URL is required for WhatsApp OTP')
    return errors


def _whatsapp_otp_configuration_errors(settings: Settings) -> list[str]:
    errors = whatsapp_otp_configuration_errors(settings)
    # U-02 (fail closed): a WhatsApp code must never open an account that also
    # has Google/Apple/e-mail in production until a recycled-number defence is
    # implemented and accepted. Account activity alone proves nothing about
    # who holds the number today. Checked even while OTP itself is off.
    if settings.is_production and settings.whatsapp_otp_linked_account_sign_in:
        errors.append(
            'WHATSAPP_OTP_LINKED_ACCOUNT_SIGN_IN must be false in production until a '
            'recycled-number defence is implemented and accepted'
        )
    return errors


def _trusted_proxy_configuration_error(
    value: str | None,
    *,
    required: bool,
) -> str | None:
    raw = (value or '').strip()
    if not raw:
        if required:
            return 'TRUSTED_PROXY_CIDRS is required for staging and production'
        return None
    try:
        networks = parse_trusted_proxy_cidrs(raw)
    except ValueError:
        return 'TRUSTED_PROXY_CIDRS must contain valid IP networks'
    if any(network.prefixlen == 0 for network in networks):
        return 'TRUSTED_PROXY_CIDRS must not contain catch-all networks'
    return None


def _dev_login_configuration_error(settings: Settings) -> str | None:
    if not settings.dev_login_enabled:
        return None
    if not (settings.is_development or settings.is_test):
        return 'DEV_LOGIN_ENABLED is allowed only in development and test'
    raw = (settings.dev_login_allowed_cidrs or '').strip()
    if not raw:
        return 'DEV_LOGIN_ALLOWED_CIDRS is required when DEV_LOGIN_ENABLED=true'
    try:
        networks = parse_trusted_proxy_cidrs(raw)
    except ValueError:
        return 'DEV_LOGIN_ALLOWED_CIDRS must contain valid IP networks'
    if any(network.prefixlen == 0 for network in networks):
        return 'DEV_LOGIN_ALLOWED_CIDRS must not contain catch-all networks'
    return None


_SYNTHETIC_PHONE_PATTERN = re.compile(r'^\+7000\d{7}$')


def is_synthetic_stage_phone(value: str) -> bool:
    """Reserved synthetic range ``+7000xxxxxxx``; never a real subscriber number."""
    return bool(_SYNTHETIC_PHONE_PATTERN.fullmatch(value or ''))


def stage_synthetic_login_configuration_error(settings: Settings) -> str | None:
    """Fail-closed validation of the closed synthetic-device staging login.

    The mode is valid only with APP_ENV=staging, a single enrolled peer
    address, a single pinned synthetic account, and DEV_LOGIN_ENABLED=false.
    Any stage-login setting in another environment is a startup error.
    """
    configured = (
        settings.stage_synthetic_login_enabled
        or bool((settings.stage_synthetic_login_peer_cidr or '').strip())
        or bool((settings.stage_synthetic_login_phone or '').strip())
        or bool((settings.stage_synthetic_login_user_id or '').strip())
        or settings.stage_synthetic_device_required
        or bool(settings.stage_synthetic_device_public_key)
    )
    if not configured:
        return None
    if not settings.is_staging:
        return 'STAGE_SYNTHETIC_LOGIN_* settings are allowed only when APP_ENV=staging'
    if not settings.stage_synthetic_login_enabled:
        return 'STAGE_SYNTHETIC_LOGIN_PEER_CIDR/PHONE/USER_ID require STAGE_SYNTHETIC_LOGIN_ENABLED=true'
    if settings.dev_login_enabled:
        return 'STAGE_SYNTHETIC_LOGIN_ENABLED must not be combined with DEV_LOGIN_ENABLED'
    if not (settings.trusted_proxy_cidrs or '').strip():
        return 'STAGE_SYNTHETIC_LOGIN_ENABLED requires explicit TRUSTED_PROXY_CIDRS'
    try:
        peers = settings.stage_synthetic_login_networks
        proxies = settings.trusted_proxy_networks
    except ValueError:
        return 'STAGE_SYNTHETIC_LOGIN_PEER_CIDR must be a valid single IP network'
    if len(peers) != 1:
        return 'STAGE_SYNTHETIC_LOGIN_PEER_CIDR must contain exactly one peer address'
    peer = peers[0]
    if peer.prefixlen != peer.max_prefixlen or '/' not in settings.stage_synthetic_login_peer_cidr:
        return 'STAGE_SYNTHETIC_LOGIN_PEER_CIDR must be an exact /32 (IPv4) or /128 (IPv6)'
    address = peer.network_address
    if (
        address.is_loopback
        or address.is_unspecified
        or address.is_multicast
        or address.is_link_local
        or address.is_reserved
    ):
        return 'STAGE_SYNTHETIC_LOGIN_PEER_CIDR must be an enrolled peer address'
    if any(address in network or proxy_overlaps(peer, network) for network in proxies):
        return 'STAGE_SYNTHETIC_LOGIN_PEER_CIDR must not be a trusted proxy address'
    phone = (settings.stage_synthetic_login_phone or '').strip()
    if not is_synthetic_stage_phone(phone):
        return 'STAGE_SYNTHETIC_LOGIN_PHONE must be a normalized synthetic +7000xxxxxxx number'
    if not re.fullmatch(r'[0-9a-f]{32}', settings.stage_synthetic_login_user_id):
        return 'STAGE_SYNTHETIC_LOGIN_USER_ID must identify the seeded account'
    if settings.stage_synthetic_device_public_key:
        if not settings.stage_synthetic_device_required:
            return 'STAGE_SYNTHETIC_DEVICE_PUBLIC_KEY needs the device-only flag'
        try:
            stage_device_public_key(settings.stage_synthetic_device_public_key)
        except ValueError:
            return 'STAGE_SYNTHETIC_DEVICE_PUBLIC_KEY must be a canonical P-256 public key'
    return None


def _closed_iphone_staging_runtime_error(settings: Settings) -> str | None:
    if any((v or '').strip() for v in (settings.clerk_secret_key, settings.clerk_issuer,
                                        settings.clerk_jwks_url, settings.clerk_authorized_parties)):
        return 'Clerk configuration must be absent in closed iPhone staging'
    if (settings.online_payments_enabled or settings.push_notifications_enabled
            or settings.mobile_lead_intake_enabled is not False
            or settings.otp_mock_mode or settings.freedompay_mock_mode
            or settings.freedompay_testing_mode or settings.admin_seed_email
            or settings.admin_seed_password):
        return 'Payments, push, live intake, mocks and admin seed must be off in closed iPhone staging'
    expected_db = (
        'postgresql+psycopg://bb-mobile-iphone-stg@bb-stage-unix.invalid/'
        'bb_mobile_iphone_stg?host=/run/bb-mobile-iphone-stg-pg'
    )
    if settings.database_url != expected_db:
        return 'Closed iPhone staging requires the dedicated PostgreSQL Unix socket'
    try:
        cache = urlparse(settings.redis_url or '')
        if (cache.scheme, cache.hostname, cache.port) != ('redis', '127.0.0.1', 56387) or not cache.password:
            return 'Closed iPhone staging requires the dedicated authenticated Redis instance'
    except ValueError:
        return 'Closed iPhone staging requires the dedicated authenticated Redis instance'
    if settings.trusted_proxy_cidrs.strip() != '127.0.0.1/32':
        return 'Closed iPhone staging accepts forwarded peer identity from loopback ingress only'
    return None


def proxy_overlaps(peer, network) -> bool:
    return peer.version == network.version and peer.overlaps(network)


def _kaspi_configuration_error(settings: Settings) -> str | None:
    if not settings.is_kaspi_configured:
        return 'KASPI_SERVICE_NAME, KASPI_SERVICE_ID and KASPI_ACCOUNT_PARAMETER_ID are required'
    if settings.kaspi_allowed_cidrs.strip() == '':
        return 'KASPI_ALLOWED_CIDRS is required for staging and production'
    try:
        networks = parse_trusted_proxy_cidrs(settings.kaspi_allowed_cidrs)
    except ValueError:
        return 'KASPI_ALLOWED_CIDRS must contain valid IP networks'
    if any(network.prefixlen == 0 for network in networks):
        return 'KASPI_ALLOWED_CIDRS must not contain catch-all networks'
    values = (settings.kaspi_service_name, settings.kaspi_service_id)
    if any(
        (value or '').strip().upper().startswith(('CHANGE_ME', 'REPLACE_ME', 'YOUR_'))
        for value in values
    ):
        return 'Kaspi configuration must not use placeholder values'
    return None


def _clerk_configuration_error(settings: Settings) -> str | None:
    """Validate the production external-identity trust boundary safely."""
    values = (
        settings.clerk_secret_key,
        settings.clerk_issuer,
        settings.resolved_clerk_jwks_url,
    )
    if not all(value and value.strip() for value in values):
        return 'CLERK_SECRET_KEY, CLERK_ISSUER and Clerk JWKS URL are required'
    if not settings.clerk_authorized_parties_list:
        return 'CLERK_AUTHORIZED_PARTIES is required for staging and production'
    for value in (settings.clerk_issuer, settings.resolved_clerk_jwks_url):
        parsed = urlparse(value or '')
        if parsed.scheme != 'https' or not parsed.hostname:
            return 'CLERK_ISSUER and Clerk JWKS URL must be HTTPS URLs'
        if _is_placeholder_url(value or '') or parsed.hostname in {'localhost', '127.0.0.1'}:
            return 'CLERK_ISSUER and Clerk JWKS URL must not use placeholder hosts'
    if any(
        (value or '').strip().upper().startswith(
            ('PLACEHOLDER', 'REPLACE_ME', 'YOUR_', 'CHANGE_ME')
        )
        for value in (settings.clerk_secret_key, *settings.clerk_authorized_parties_list)
    ):
        return 'Clerk production configuration must not use placeholder values'
    return None


def log_runtime_configuration(status: RuntimeConfigurationStatus) -> None:
    """Log safe configuration facts without credentials or token values."""

    logger.info(
        'Runtime configuration: environment=%s mock_payment=%s push_enabled=%s '
        'development_seed=%s',
        status.environment,
        status.mock_payment_enabled,
        status.push_enabled,
        status.development_seed_enabled,
    )


def _is_local_url(value: str) -> bool:
    parsed = urlparse(value)
    host = (parsed.hostname or '').lower()
    return host in {'localhost', '127.0.0.1', '::1'}


def _is_unsafe_jwt_secret(value: str) -> bool:
    normalized = value.strip()
    return (
        not normalized
        or normalized.lower() in _INSECURE_JWT_SECRETS
        or len(normalized) < 32
    )


def _is_unsafe_ticket_qr_secret(value: str | None) -> bool:
    normalized = (value or '').strip()
    return (
        not normalized
        or normalized.lower() in _INSECURE_TICKET_QR_SECRETS
        or len(normalized) < 32
        or normalized.upper().startswith(('PLACEHOLDER', 'REPLACE_ME', 'YOUR_'))
    )


def _is_placeholder_url(value: str) -> bool:
    parsed = urlparse(value)
    return (parsed.hostname or '').lower() in _PLACEHOLDER_HOSTS


def _is_placeholder_credential(value: str | None) -> bool:
    normalized = (value or '').strip().upper()
    return normalized.startswith(('CHANGE_ME', 'REPLACE_ME', 'YOUR_', 'PLACEHOLDER'))


def _redis_configuration_error(value: str | None) -> str | None:
    """Validate the distributed limiter URL without exposing credentials."""

    raw = (value or '').strip()
    if not raw:
        return 'REDIS_URL is required for staging and production'
    try:
        parsed = urlparse(raw)
    except ValueError:
        return 'REDIS_URL must be a valid redis:// or rediss:// URL'
    if parsed.scheme not in {'redis', 'rediss'} or not parsed.hostname:
        return 'REDIS_URL must be a valid redis:// or rediss:// URL'
    if parsed.hostname.lower() in _REDIS_PLACEHOLDER_HOSTS:
        return 'REDIS_URL must not point to a placeholder host'
    try:
        port = parsed.port
    except ValueError:
        return 'REDIS_URL must use a valid port'
    if port is not None and not 1 <= port <= 65535:
        return 'REDIS_URL must use a valid port'
    return None


def _storage_configuration_error(settings: Settings) -> str | None:
    backend = (settings.storage_backend or '').lower()
    if backend not in SUPPORTED_STORAGE_BACKENDS:
        return 'STORAGE_BACKEND must be one of: local, s3'
    if backend == 's3' and not (settings.s3_bucket or '').strip():
        return 'S3_BUCKET is required when STORAGE_BACKEND=s3'
    return None


def _production_database_configuration_error(database_url: str) -> str | None:
    """Return a safe error for unsupported production SQLAlchemy URLs.

    The project installs only the psycopg 3 driver, so the explicit
    ``postgresql+psycopg`` URL is the sole production driver that the engine
    can construct.  Parsing is performed without logging or interpolating the
    URL, which keeps credentials out of configuration errors.
    """

    if not isinstance(database_url, str) or not database_url.strip():
        return 'DATABASE_URL must use PostgreSQL with the psycopg driver in production'
    try:
        parsed = make_url(database_url)
        port = parsed.port
    except (ArgumentError, TypeError, ValueError):
        return 'DATABASE_URL must be a valid PostgreSQL URL in production'
    if parsed.drivername not in _SUPPORTED_PRODUCTION_DATABASE_DRIVERS:
        return 'DATABASE_URL must use PostgreSQL with the psycopg driver in production'
    if not parsed.host or not parsed.database:
        return 'DATABASE_URL must include a PostgreSQL host and database in production'
    if port is not None and not 1 <= port <= 65535:
        return 'DATABASE_URL must be a valid PostgreSQL URL in production'
    return None


def _is_default_database_url(database_url: str, default_database_url: str) -> bool:
    """Compare the configured database identity without exposing credentials.

    Empty query parameters and an omitted PostgreSQL default port are equivalent
    spellings of the local development URL and must not bypass the production
    default guard.
    """

    try:
        actual = make_url(database_url)
        default = make_url(default_database_url)
    except (ArgumentError, TypeError, ValueError):
        return False

    def identity(url):
        return (
            url.drivername,
            url.username,
            url.password,
            url.host,
            url.port or 5432,
            url.database,
        )

    try:
        return identity(actual) == identity(default)
    except (TypeError, ValueError):
        return False
