from __future__ import annotations

from dataclasses import dataclass
import json
import threading
import time
from typing import Any
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

import jwt
from jwt import InvalidTokenError, PyJWKClient, PyJWKClientError

from ...core.config.settings import Settings, get_settings


class ClerkConfigurationError(RuntimeError):
    pass


# F-06: one JWKS client per URL for the whole process. PyJWKClient caches the
# key set for `_JWKS_LIFESPAN_SECONDS`; a token with an unknown `kid` may force
# at most one refetch per `_JWKS_MIN_REFRESH_SECONDS`, so a flood of forged
# tokens cannot turn into one outbound request to Clerk each.
_JWKS_LIFESPAN_SECONDS = 300
_JWKS_MIN_REFRESH_SECONDS = 60
_JWKS_TIMEOUT_SECONDS = 5
_jwks_lock = threading.Lock()
_jwks_clients: dict[str, 'PyJWKClient'] = {}
_jwks_last_forced_refresh: dict[str, float] = {}


def _jwks_client(jwks_url: str) -> PyJWKClient:
    with _jwks_lock:
        client = _jwks_clients.get(jwks_url)
        if client is None:
            client = PyJWKClient(
                jwks_url,
                cache_jwk_set=True,
                lifespan=_JWKS_LIFESPAN_SECONDS,
                timeout=_JWKS_TIMEOUT_SECONDS,
            )
            _jwks_clients[jwks_url] = client
        return client


def _signing_key_for(jwks_url: str, token: str):
    kid = jwt.get_unverified_header(token).get('kid')
    if not isinstance(kid, str) or not kid:
        raise ClerkTokenVerificationError('Clerk session token has no key id.')
    client = _jwks_client(jwks_url)
    for key in client.get_signing_keys():
        if key.key_id == kid:
            return key
    with _jwks_lock:
        now = time.monotonic()
        last = _jwks_last_forced_refresh.get(jwks_url)
        if last is not None and now - last < _JWKS_MIN_REFRESH_SECONDS:
            raise ClerkTokenVerificationError('Unknown Clerk signing key.')
        _jwks_last_forced_refresh[jwks_url] = now
    for key in client.get_signing_keys(refresh=True):
        if key.key_id == kid:
            return key
    raise ClerkTokenVerificationError('Unknown Clerk signing key.')


def _reset_jwks_cache_for_tests() -> None:
    with _jwks_lock:
        _jwks_clients.clear()
        _jwks_last_forced_refresh.clear()


class ClerkTokenVerificationError(ValueError):
    pass


@dataclass(frozen=True)
class VerifiedClerkIdentity:
    clerk_user_id: str
    email: str | None
    email_verified: bool
    first_name: str | None = None
    last_name: str | None = None
    avatar_url: str | None = None
    # 'google' | 'apple' | 'email' - how this Clerk user signs in (display only).
    method: str | None = None


class ClerkSessionVerifier:
    def __init__(self, *, settings: Settings | None = None) -> None:
        self._settings = settings or get_settings()

    def verify(
        self,
        session_token: str,
        *,
        max_token_age_seconds: int | None = None,
        max_first_factor_age_minutes: int | None = None,
    ) -> VerifiedClerkIdentity:
        claims = self._decode_session_token(session_token)
        if max_token_age_seconds is not None:
            issued_at = claims.get('iat')
            if (
                not isinstance(issued_at, (int, float))
                or time.time() - float(issued_at) > max_token_age_seconds
            ):
                raise ClerkTokenVerificationError('Clerk session token is not fresh.')
        if max_first_factor_age_minutes is not None:
            # A session token is re-minted every ~60 s for as long as the
            # session lives, so `iat` only proves the session is alive. Clerk's
            # `fva` claim ([minutes since first factor, minutes since second
            # factor]) proves when the person actually authenticated. Fail
            # closed when it is absent or the factor was never verified (-1).
            factor_age = claims.get('fva')
            first = factor_age[0] if isinstance(factor_age, list) and factor_age else None
            if (
                isinstance(first, bool)
                or not isinstance(first, (int, float))
                or first < 0
                or first > max_first_factor_age_minutes
            ):
                raise ClerkTokenVerificationError('Clerk session was not authenticated recently.')
        clerk_user_id = claims.get('sub')
        if not isinstance(clerk_user_id, str) or not clerk_user_id.strip():
            raise ClerkTokenVerificationError('Clerk session token is missing subject.')

        user_payload = self._fetch_clerk_user(clerk_user_id.strip())
        return self._identity_from_user_payload(clerk_user_id.strip(), user_payload)

    def _decode_session_token(self, session_token: str) -> dict[str, Any]:
        jwks_url = self._settings.resolved_clerk_jwks_url
        if not jwks_url:
            raise ClerkConfigurationError('Clerk JWKS URL or issuer is not configured.')

        try:
            signing_key = _signing_key_for(jwks_url, session_token)
            claims = jwt.decode(
                session_token,
                signing_key.key,
                algorithms=['RS256'],
                issuer=self._settings.clerk_issuer,
                options={
                    'require': ['exp', 'iat', 'sub'],
                    'verify_aud': False,
                },
            )
        except (InvalidTokenError, PyJWKClientError) as exc:
            raise ClerkTokenVerificationError('Invalid Clerk session token.') from exc

        authorized_parties = self._settings.clerk_authorized_parties_list
        if authorized_parties:
            authorized_party = claims.get('azp')
            if authorized_party not in authorized_parties:
                raise ClerkTokenVerificationError(
                    'Clerk session token authorized party is not allowed.'
                )

        return claims

    def _fetch_clerk_user(self, clerk_user_id: str) -> dict[str, Any]:
        secret_key = self._settings.clerk_secret_key
        if not secret_key:
            raise ClerkConfigurationError('Clerk secret key is not configured.')

        request = Request(
            f'https://api.clerk.com/v1/users/{clerk_user_id}',
            headers={
                'Authorization': f'Bearer {secret_key}',
                'Accept': 'application/json',
            },
            method='GET',
        )
        try:
            with urlopen(request, timeout=10) as response:
                raw = response.read().decode('utf-8')
        except HTTPError as exc:
            if exc.code in {401, 403}:
                raise ClerkConfigurationError(
                    'Clerk secret key was rejected by Clerk.'
                ) from exc
            raise ClerkTokenVerificationError('Unable to load Clerk user.') from exc
        except URLError as exc:
            raise ClerkTokenVerificationError('Unable to reach Clerk API.') from exc

        try:
            payload = json.loads(raw)
        except json.JSONDecodeError as exc:
            raise ClerkTokenVerificationError('Clerk user response was invalid.') from exc

        if not isinstance(payload, dict):
            raise ClerkTokenVerificationError('Clerk user response was invalid.')
        return payload

    def _identity_from_user_payload(
        self,
        clerk_user_id: str,
        payload: dict[str, Any],
    ) -> VerifiedClerkIdentity:
        primary_email_id = payload.get('primary_email_address_id')
        email_payload = self._primary_email_payload(
            payload.get('email_addresses'),
            primary_email_id if isinstance(primary_email_id, str) else None,
        )
        email = None
        email_verified = False
        if email_payload is not None:
            raw_email = email_payload.get('email_address')
            email = raw_email.lower().strip() if isinstance(raw_email, str) else None
            verification = email_payload.get('verification')
            if isinstance(verification, dict):
                email_verified = verification.get('status') == 'verified'

        return VerifiedClerkIdentity(
            clerk_user_id=clerk_user_id,
            email=email,
            email_verified=email_verified,
            first_name=self._optional_string(payload.get('first_name')),
            last_name=self._optional_string(payload.get('last_name')),
            avatar_url=self._optional_string(payload.get('image_url')),
            method=self._method(payload.get('external_accounts')),
        )

    @staticmethod
    def _method(accounts: object) -> str:
        providers = ' '.join(
            str(a.get('provider', '')) for a in accounts if isinstance(a, dict)
        ).lower() if isinstance(accounts, list) else ''
        if 'apple' in providers:
            return 'apple'
        if 'google' in providers:
            return 'google'
        return 'email'

    def _primary_email_payload(
        self,
        email_addresses: object,
        primary_email_id: str | None,
    ) -> dict[str, Any] | None:
        if not isinstance(email_addresses, list):
            return None

        fallback: dict[str, Any] | None = None
        for item in email_addresses:
            if not isinstance(item, dict):
                continue
            if fallback is None:
                fallback = item
            if primary_email_id is not None and item.get('id') == primary_email_id:
                return item
        return fallback

    def _optional_string(self, value: object) -> str | None:
        if not isinstance(value, str):
            return None
        stripped = value.strip()
        return stripped or None
