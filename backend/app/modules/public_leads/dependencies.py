import hashlib
import hmac
import re
from time import time

from fastapi import Depends, Request
from redis import Redis
from redis.exceptions import RedisError

from ...core.config.settings import Settings, get_settings
from ...core.exceptions.http import DomainHTTPException


async def require_website_service(
    request: Request,
    settings: Settings = Depends(get_settings),
) -> str:
    unavailable = DomainHTTPException(
        code='not_configured',
        message='Website service authentication is unavailable.',
        status_code=503,
    )
    if not settings.website_lead_service_secrets or not settings.redis_url:
        raise unavailable
    service_id = request.headers.get('X-Service-Id', '')
    keys = settings.website_lead_service_secrets.get(service_id)
    invalid = DomainHTTPException(
        code='authentication_required',
        message='Website service authentication failed.',
        status_code=401,
    )
    if keys is None:
        raise invalid
    if not keys or any(len(key) < 32 for key in keys):
        raise unavailable
    timestamp = request.headers.get('X-Request-Timestamp', '')
    nonce = request.headers.get('X-Request-Nonce', '')
    signature = request.headers.get('X-Request-Signature', '')
    window = settings.website_lead_timestamp_window_seconds
    if (
        not re.fullmatch(r'[0-9]{1,12}', timestamp)
        or abs(time() - int(timestamp)) > window
        or not re.fullmatch(r'[A-Za-z0-9_-]{8,128}', nonce)
        or not re.fullmatch(r'[0-9a-f]{64}', signature)
    ):
        raise invalid
    body_hash = hashlib.sha256(await request.body()).hexdigest()
    message = '\n'.join((request.method, request.url.path, timestamp, nonce, body_hash))
    valid = False
    for key in keys:
        expected = hmac.new(key.encode(), message.encode(), hashlib.sha256).hexdigest()
        valid |= hmac.compare_digest(signature, expected)
    if not valid:
        raise invalid

    # A shared atomic claim is required in every environment; no local fallback.
    # Retain through the entire acceptance window of a future-dated request.
    nonce_hash = hashlib.sha256(f'{service_id}\n{nonce}'.encode()).hexdigest()
    redis_key = f'{settings.redis_key_prefix}:website-lead-nonce:{nonce_hash}'
    try:
        with Redis.from_url(
            settings.redis_url, socket_connect_timeout=2, socket_timeout=2,
        ) as client:
            claimed = client.set(redis_key, '1', nx=True, ex=2 * window + 1)
    except (RedisError, ValueError):
        raise unavailable from None
    if not claimed:
        raise invalid
    return service_id
