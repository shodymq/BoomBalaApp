"""Single-use OTP storage with keyed HMAC and atomic verification.

Redis is the production store. Verification is one Lua script so that attempt
counting, comparison and single-use consumption cannot interleave between
concurrent requests. The code itself is never stored: only HMAC-SHA256 keyed
with a dedicated secret and bound to (purpose, phone, account).
"""

from __future__ import annotations

import hashlib
import hmac
import secrets
import time
from dataclasses import dataclass
from threading import Lock
from typing import Protocol

try:  # pragma: no cover
    from redis import Redis
except ImportError:  # pragma: no cover
    Redis = None


def new_code() -> str:
    return f'{secrets.randbelow(1_000_000):06d}'


def new_verification_id() -> str:
    return f'wa_{secrets.token_urlsafe(24)}'


def binding(purpose: str, phone: str, user_id: str | None) -> str:
    return f'{purpose}|{phone}|{user_id or "-"}'


def code_mac(key: str, verification_id: str, bound: str, code: str) -> str:
    message = f'{verification_id}|{bound}|{code}'.encode('utf-8')
    return hmac.new(key.encode('utf-8'), message, hashlib.sha256).hexdigest()


class OtpStore(Protocol):
    def issue(self, verification_id: str, bound: str, mac: str, ttl: int, max_attempts: int) -> None: ...

    def verify(self, verification_id: str, bound: str, mac: str) -> bool: ...

    def revoke(self, verification_id: str) -> None: ...


_ISSUE = """
local prev = redis.call('GET', KEYS[2])
if prev then redis.call('DEL', ARGV[5] .. prev) end
redis.call('DEL', KEYS[1])
redis.call('HSET', KEYS[1], 'h', ARGV[1], 'a', 0, 'm', ARGV[3], 'b', ARGV[2])
redis.call('EXPIRE', KEYS[1], ARGV[4])
redis.call('SET', KEYS[2], ARGV[6], 'EX', ARGV[4])
return 1
"""

_VERIFY = """
local rec = redis.call('HMGET', KEYS[1], 'h', 'm', 'b')
if not rec[1] then return 0 end
local attempts = redis.call('HINCRBY', KEYS[1], 'a', 1)
local max = tonumber(rec[2])
local ok = (rec[1] == ARGV[1]) and (rec[3] == ARGV[2]) and (attempts <= max)
if ok or attempts >= max then redis.call('DEL', KEYS[1]) end
if ok then return 1 end
return 0
"""


class RedisOtpStore:
    def __init__(self, url: str, prefix: str) -> None:
        if Redis is None:
            raise RuntimeError('redis package is required for WhatsApp OTP')
        self._r = Redis.from_url(url, decode_responses=True)
        self._p = prefix.strip(': ')

    def _vkey(self, vid: str) -> str:
        return f'{self._p}:wa_otp:v:{vid}'

    def _akey(self, bound: str) -> str:
        digest = hashlib.sha256(bound.encode('utf-8')).hexdigest()[:40]
        return f'{self._p}:wa_otp:active:{digest}'

    def issue(self, verification_id, bound, mac, ttl, max_attempts):
        self._r.eval(
            _ISSUE, 2, self._vkey(verification_id), self._akey(bound),
            mac, bound, str(max_attempts), str(ttl), f'{self._p}:wa_otp:v:', verification_id,
        )

    def verify(self, verification_id, bound, mac) -> bool:
        return bool(self._r.eval(_VERIFY, 1, self._vkey(verification_id), mac, bound))

    def revoke(self, verification_id) -> None:
        self._r.delete(self._vkey(verification_id))


@dataclass
class _Rec:
    mac: str
    bound: str
    expires: float
    attempts: int
    max_attempts: int


class MemoryOtpStore:
    """Development and test only; refused in staging and production."""

    def __init__(self) -> None:
        self._lock = Lock()
        self._recs: dict[str, _Rec] = {}
        self._active: dict[str, str] = {}

    def issue(self, verification_id, bound, mac, ttl, max_attempts):
        with self._lock:
            prev = self._active.pop(bound, None)
            if prev:
                self._recs.pop(prev, None)
            self._recs[verification_id] = _Rec(mac, bound, time.time() + ttl, 0, max_attempts)
            self._active[bound] = verification_id

    def verify(self, verification_id, bound, mac) -> bool:
        with self._lock:
            rec = self._recs.get(verification_id)
            if rec is None or rec.expires <= time.time():
                self._recs.pop(verification_id, None)
                return False
            rec.attempts += 1
            ok = rec.mac == mac and rec.bound == bound and rec.attempts <= rec.max_attempts
            if ok or rec.attempts >= rec.max_attempts:
                self._recs.pop(verification_id, None)
            return ok

    def revoke(self, verification_id) -> None:
        with self._lock:
            self._recs.pop(verification_id, None)
