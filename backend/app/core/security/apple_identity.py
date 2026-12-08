"""Verification of Apple identity tokens (Sign in with Apple ID tokens).

Used where the backend itself receives an Apple ``id_token`` - today the
authorization-code exchange before revocation (H-01). Sign-in tokens are
verified by Clerk; this verifier never replaces that.

Checks: RS256 signature against Apple's published keys (selected by ``kid``),
``iss``, ``aud`` (our client id), ``exp``/``iat`` with a small skew, the
``nonce`` when the caller supplies the expected one, and a non-empty ``sub``.
Never logs the token or its claims.
"""

from __future__ import annotations

from dataclasses import dataclass
import hashlib
import hmac
import json
import logging
import threading
import time
from typing import Callable
from urllib.request import Request, urlopen

import jwt

logger = logging.getLogger(__name__)

APPLE_ISSUER = 'https://appleid.apple.com'
APPLE_JWKS_URL = 'https://appleid.apple.com/auth/keys'
_LEEWAY_SECONDS = 60
_JWKS_TTL_SECONDS = 3600


class AppleTokenInvalid(Exception):
    """The token is not a valid Apple identity token for this app."""


@dataclass(frozen=True)
class AppleIdentity:
    subject: str
    email: str | None
    email_verified: bool
    is_private_email: bool


def _fetch_jwks() -> dict:
    request = Request(APPLE_JWKS_URL, headers={'Accept': 'application/json'})
    with urlopen(request, timeout=10) as response:
        return json.loads(response.read().decode('utf-8'))


def _truthy(value) -> bool:
    # Apple sends these claims as booleans or as the strings "true"/"false".
    return value is True or (isinstance(value, str) and value.lower() == 'true')


class AppleIdentityTokenVerifier:
    def __init__(
        self,
        client_id: str,
        *,
        jwks_fetcher: Callable[[], dict] = _fetch_jwks,
        clock: Callable[[], float] = time.time,
    ) -> None:
        if not client_id:
            raise ValueError('Apple client id is required')
        self._client_id = client_id
        self._fetch = jwks_fetcher
        self._clock = clock
        self._keys: dict[str, object] = {}
        self._loaded_at = -float('inf')
        self._lock = threading.Lock()

    def verify(self, token: str, *, expected_nonce: str | None = None) -> AppleIdentity:
        """``expected_nonce`` is the raw nonce the app generated; Apple puts its
        SHA-256 hex digest in the token. Pass None only where no nonce exists
        (the authorization-code exchange)."""
        if not token or not isinstance(token, str):
            raise AppleTokenInvalid('missing token')
        try:
            header = jwt.get_unverified_header(token)
        except jwt.PyJWTError as exc:
            raise AppleTokenInvalid('malformed token') from exc
        if header.get('alg') != 'RS256':
            raise AppleTokenInvalid('unexpected algorithm')
        key = self._key(str(header.get('kid') or ''))
        try:
            claims = jwt.decode(
                token,
                key=key,
                algorithms=['RS256'],
                audience=self._client_id,
                issuer=APPLE_ISSUER,
                leeway=_LEEWAY_SECONDS,
                options={'require': ['iss', 'aud', 'exp', 'iat', 'sub'], 'verify_iat': True},
            )
        except jwt.PyJWTError as exc:
            raise AppleTokenInvalid('token rejected') from exc
        if float(claims['iat']) > self._clock() + _LEEWAY_SECONDS:
            raise AppleTokenInvalid('issued in the future')
        subject = claims.get('sub')
        if not isinstance(subject, str) or not subject.strip():
            raise AppleTokenInvalid('missing subject')
        if expected_nonce is not None:
            want = hashlib.sha256(expected_nonce.encode('utf-8')).hexdigest()
            got = claims.get('nonce')
            if not isinstance(got, str) or not hmac.compare_digest(got, want):
                raise AppleTokenInvalid('nonce mismatch')
        email = claims.get('email') if isinstance(claims.get('email'), str) else None
        return AppleIdentity(
            subject=subject,
            email=email,
            email_verified=_truthy(claims.get('email_verified')),
            is_private_email=_truthy(claims.get('is_private_email'))
            or bool(email and email.lower().endswith('@privaterelay.appleid.com')),
        )

    def _key(self, kid: str):
        if not kid:
            raise AppleTokenInvalid('missing key id')
        with self._lock:
            age = self._clock() - self._loaded_at
            # Unknown kid: Apple may have rotated keys - refresh, but at most
            # once a minute so forged kids cannot hammer Apple.
            if age >= _JWKS_TTL_SECONDS or (kid not in self._keys and age >= 60):
                self._reload()
            key = self._keys.get(kid)
        if key is None:
            raise AppleTokenInvalid('unknown signing key')
        return key

    def _reload(self) -> None:
        try:
            document = self._fetch()
            keys = {}
            for jwk in document.get('keys', []):
                if jwk.get('kty') == 'RSA' and jwk.get('kid'):
                    keys[jwk['kid']] = jwt.algorithms.RSAAlgorithm.from_jwk(json.dumps(jwk))
        except Exception as exc:
            logger.warning('Apple signing keys could not be loaded')
            raise AppleTokenInvalid('signing keys unavailable') from exc
        self._keys = keys
        self._loaded_at = self._clock()
