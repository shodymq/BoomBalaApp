from __future__ import annotations

import hmac
import ipaddress

from fastapi import Depends, Header, Request

from ...core.config.settings import Settings, get_settings
from ...core.exceptions.http import DomainHTTPException
from ...core.network.client_ip import service_source_ip
from ...core.rate_limit.service import RateLimitService


def _allowed_source_ip(source_ip: str | None, allowed: str) -> bool:
    if not source_ip:
        return False
    try:
        candidate = ipaddress.ip_address(source_ip)
    except ValueError:
        return False
    for entry in allowed.split(','):
        entry = entry.strip()
        if not entry:
            continue
        try:
            if candidate in ipaddress.ip_network(entry, strict=False):
                return True
        except ValueError:
            continue
    return False


def require_whatsapp_service(
    request: Request,
    x_whatsapp_service_token: str | None = Header(default=None, alias='X-WhatsApp-Service-Token'),
    settings: Settings = Depends(get_settings),
) -> None:
    expected = settings.whatsapp_service_token
    if not expected or len(expected) < 32:
        raise DomainHTTPException(
            code='whatsapp_service_unavailable',
            message='WhatsApp service authentication is not configured.',
            status_code=503,
        )
    # F-05: behind the local proxy the TCP peer is always loopback.
    source_ip = service_source_ip(request, settings)
    if not _allowed_source_ip(source_ip, settings.whatsapp_allowed_ips):
        raise DomainHTTPException(
            code='whatsapp_source_forbidden',
            message='WhatsApp service is not reachable from this address.',
            status_code=403,
        )
    if not x_whatsapp_service_token or not hmac.compare_digest(x_whatsapp_service_token, expected):
        raise DomainHTTPException(
            code='whatsapp_service_invalid',
            message='WhatsApp service authentication failed.',
            status_code=401,
        )

    status = RateLimitService(settings=settings).consume(
        f'whatsapp:lead:{source_ip}',
        limit=settings.whatsapp_rate_limit_per_minute,
        window_seconds=60,
        block_on_limit=True,
    )
    if not status.allowed:
        raise DomainHTTPException(
            code='whatsapp_rate_limited',
            message='WhatsApp service rate limit exceeded.',
            status_code=429,
            headers={'Retry-After': str(status.retry_after_seconds)},
        )
