from ...core.config.settings import Settings
from ...core.exceptions.http import DomainHTTPException


ONLINE_PAYMENTS_DISABLED_CODE = 'online_payments_disabled'
ONLINE_PAYMENTS_DISABLED_MESSAGE = 'Online payments are temporarily unavailable.'


def ensure_online_payments_enabled(settings: Settings) -> None:
    """Fail closed before any new payment reservation or provider call."""
    if not settings.online_payments_enabled:
        raise DomainHTTPException(
            code=ONLINE_PAYMENTS_DISABLED_CODE,
            message=ONLINE_PAYMENTS_DISABLED_MESSAGE,
            status_code=503,
        )
