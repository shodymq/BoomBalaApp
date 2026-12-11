"""Distributed Auth V2 admission before Argon2. No local fallback."""
from __future__ import annotations

import re
from typing import Callable, TypeVar

from sqlalchemy import Engine, text
from sqlalchemy.exc import SQLAlchemyError

from ...core.exceptions.http import DomainHTTPException
from ...core.rate_limit.service import RateLimitService, RateLimitUnavailableError

T = TypeVar('T')
# Shared by all workers talking to the same dedicated mobile PostgreSQL primary.
_HASH_NAMESPACE = 2026121170
# Fixed all-worker limit for PR1. Revisit only with deployment-specific load
# evidence. KDF memory cost alone excludes process/thread and resident overhead.
_HASH_SLOTS = 2
_OPAQUE = re.compile(r'[0-9a-f]{64}')


def _reject(code: str, status: int, retry: int) -> DomainHTTPException:
    return DomainHTTPException(
        code=code, status_code=status, message='Try again later.',
        headers={'Retry-After': str(retry)},
        retry_after_seconds=retry,
        details=[{'field': 'retryAfterSeconds', 'message': str(retry)}],
    )


def run_v2_kdf(
    engine: Engine,
    limiter: RateLimitService,
    *,
    account_fingerprint: str,
    client_fingerprint: str,
    work: Callable[[], T],
) -> T:
    """The supplied limiter must be distributed, and keys already keyed hashes."""
    if not (_OPAQUE.fullmatch(account_fingerprint) and _OPAQUE.fullmatch(client_fingerprint)):
        raise ValueError('Auth V2 admission requires opaque keyed digests')
    if not limiter.requires_distributed_backend or engine.dialect.name != 'postgresql':
        raise _reject('auth_temporarily_unavailable', 503, 1)
    try:
        quota = limiter.reserve_all([
            (f'auth-v2:actor:{account_fingerprint}:{client_fingerprint}', 5, 60),
            (f'auth-v2:client:{client_fingerprint}', 20, 60),
            ('auth-v2:aggregate', 120, 60),
        ])
    except RateLimitUnavailableError:
        raise _reject('auth_temporarily_unavailable', 503, 1) from None
    if not quota.allowed:
        raise _reject('rate_limited', 429, quota.retry_after_seconds)
    try:
        with engine.begin() as connection:
            for slot in range(_HASH_SLOTS):
                if connection.scalar(text('SELECT pg_try_advisory_xact_lock(:space, :slot)'),
                                     {'space': _HASH_NAMESPACE, 'slot': slot}):
                    return work()
    except SQLAlchemyError:
        raise _reject('auth_temporarily_unavailable', 503, 1) from None
    raise _reject('rate_limited', 429, 1)
