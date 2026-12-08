from __future__ import annotations

from dataclasses import dataclass
import json
import logging
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

import jwt

from ...core.config.settings import Settings
from ...core.security.apple_identity import AppleIdentityTokenVerifier, AppleTokenInvalid

logger = logging.getLogger(__name__)

_CLERK = 'https://api.clerk.com/v1'
_APPLE_REVOKE = 'https://appleid.apple.com/auth/revoke'
_APPLE_TOKEN = 'https://appleid.apple.com/auth/token'
_APPLE_AUDIENCE = 'https://appleid.apple.com'


@dataclass(frozen=True)
class IdentityDeletionResult:
    """`deleted`: the identity no longer exists in Clerk (deleted now or
    already gone). `apple`: 'not_applicable' | 'revoked' | 'not_confirmed'.
    'not_confirmed' means the user had Sign in with Apple and we could NOT
    prove Apple's grant was revoked; the user can remove it in Apple ID
    settings (Sign in with Apple), and staff must follow up."""

    deleted: bool
    apple: str = 'not_applicable'


class ClerkIdentityDeleter:
    """Deletes the Clerk user through the Clerk Backend API and, when
    configured, revokes the user's Sign in with Apple grant first.

    Never raises and never logs the secret key, provider tokens or user data.
    """

    def __init__(self, settings: Settings, *, apple_verifier: AppleIdentityTokenVerifier | None = None) -> None:
        self._settings = settings
        self._secret_key = settings.clerk_secret_key
        self._apple_verifier = apple_verifier

    # ---- public -----------------------------------------------------------

    def revoke_with_authorization_code(self, code: str, *, clerk_user_id: str | None) -> str:
        """Exchange a fresh Sign in with Apple authorization code for its
        refresh token and revoke it (Apple TN3194).

        H-01: the code must belong to THIS account. The ``id_token`` Apple
        returns with the exchange is verified (signature, iss, aud, exp, iat)
        and its ``sub`` must equal the Apple subject linked to the account's
        Clerk identity; otherwise nothing is revoked. 'revoked' only on Apple
        200 for both calls; 'unavailable' when Apple is not configured;
        otherwise 'failed'. Never raises, never logs the code or tokens."""
        if not self._apple_configured() or not code.strip():
            return 'unavailable'
        try:
            expected_subject = self._apple_subject(clerk_user_id)
            if not expected_subject:
                logger.warning('Apple code revocation refused: account has no Apple identity')
                return 'failed'
            secret = self._apple_client_secret()
            status, body = self._apple_post(
                _APPLE_TOKEN,
                {
                    'client_id': self._settings.apple_client_id,
                    'client_secret': secret,
                    'code': code.strip(),
                    'grant_type': 'authorization_code',
                },
            )
            if status != 200 or not isinstance(body, dict):
                logger.warning('Apple code exchange failed: HTTP %s', status)
                return 'failed'
            try:
                identity = self._verifier().verify(str(body.get('id_token') or ''))
            except AppleTokenInvalid:
                logger.warning('Apple code revocation refused: id_token not valid')
                return 'failed'
            if identity.subject != expected_subject:
                logger.warning('Apple code revocation refused: code belongs to another Apple ID')
                return 'failed'
            token = body.get('refresh_token') or body.get('access_token')
            hint = 'refresh_token' if body.get('refresh_token') else 'access_token'
            if not token:
                return 'failed'
            status, _ = self._apple_post(
                _APPLE_REVOKE,
                {
                    'client_id': self._settings.apple_client_id,
                    'client_secret': secret,
                    'token': token,
                    'token_type_hint': hint,
                },
            )
            if status != 200:
                logger.warning('Apple revocation failed: HTTP %s', status)
                return 'failed'
            return 'revoked'
        except Exception:
            logger.warning('Apple revocation failed unexpectedly')
            return 'failed'

    def is_apple(self, clerk_user_id: str) -> bool | None:
        """Whether the Clerk user signs in with Apple; None when unknown."""
        if not self._secret_key:
            return None
        payload = self._get_user(clerk_user_id)
        if payload is None:
            return None
        return bool(payload) and self._has_apple(payload)

    def delete(self, clerk_user_id: str, *, apple_already_revoked: bool = False) -> IdentityDeletionResult:
        if not self._secret_key:
            logger.warning('Clerk secret key not configured; identity deletion pending')
            return IdentityDeletionResult(deleted=False)
        payload = self._get_user(clerk_user_id)
        if payload is None:
            return IdentityDeletionResult(deleted=False)
        if payload == {}:  # already gone
            return IdentityDeletionResult(deleted=True)
        apple = 'not_applicable'
        if self._has_apple(payload) and apple_already_revoked:
            apple = 'revoked'
        elif self._has_apple(payload):
            try:
                result = self._revoke_apple(clerk_user_id)
            except Exception:
                logger.warning('Apple revocation failed unexpectedly')
                result = 'failed'
            apple = 'revoked' if result == 'revoked' else 'not_confirmed'
            if result == 'failed':
                # A token exists (or Clerk/Apple errored) but revocation did
                # not succeed: keep the Clerk user so it can be retried, since
                # Clerk is the only holder of the token. When there is simply
                # no token to revoke ('unavailable') nothing can be retried,
                # so deletion proceeds and the user is told the manual steps.
                return IdentityDeletionResult(deleted=False, apple='not_confirmed')
        return IdentityDeletionResult(deleted=self._delete_user(clerk_user_id), apple=apple)

    # ---- Clerk ------------------------------------------------------------

    def _clerk(self, path: str, method: str) -> tuple[int, dict | list | None]:
        request = Request(
            f'{_CLERK}{path}',
            headers={'Authorization': f'Bearer {self._secret_key}', 'Accept': 'application/json'},
            method=method,
        )
        try:
            with urlopen(request, timeout=10) as response:
                raw = response.read().decode('utf-8')
                return response.status, (json.loads(raw) if raw else None)
        except HTTPError as exc:
            return exc.code, None
        except Exception:  # network resets, short reads, bad encodings
            return 0, None

    def _get_user(self, clerk_user_id: str) -> dict | None:
        """The user payload, {} when already deleted, None when unknown."""
        status, body = self._clerk(f'/users/{clerk_user_id}', 'GET')
        if status == 404:
            return {}
        if status == 200 and isinstance(body, dict):
            return body
        logger.warning('Clerk user lookup failed: HTTP %s', status)
        return None

    def _delete_user(self, clerk_user_id: str) -> bool:
        status, _ = self._clerk(f'/users/{clerk_user_id}', 'DELETE')
        if status in (200, 204, 404):
            return True
        logger.warning('Clerk identity deletion failed: HTTP %s', status)
        return False

    def _verifier(self) -> AppleIdentityTokenVerifier:
        if self._apple_verifier is None:
            self._apple_verifier = AppleIdentityTokenVerifier(self._settings.apple_client_id or '')
        return self._apple_verifier

    def _apple_subject(self, clerk_user_id: str | None) -> str | None:
        """The Apple ``sub`` Clerk holds for this user, or None."""
        if not clerk_user_id or not self._secret_key:
            return None
        payload = self._get_user(clerk_user_id)
        if not payload:
            return None
        return self.apple_subject_from_payload(payload)

    @staticmethod
    def apple_subject_from_payload(payload: dict) -> str | None:
        accounts = payload.get('external_accounts')
        if not isinstance(accounts, list):
            return None
        subjects = {
            str(a.get('provider_user_id') or '').strip()
            for a in accounts
            if isinstance(a, dict) and 'apple' in str(a.get('provider', '')).lower()
        } - {''}
        # Exactly one Apple identity, or we cannot tell which one is meant.
        return subjects.pop() if len(subjects) == 1 else None

    @staticmethod
    def _has_apple(payload: dict) -> bool:
        accounts = payload.get('external_accounts')
        if not isinstance(accounts, list):
            return False
        return any(
            isinstance(a, dict) and 'apple' in str(a.get('provider', a.get('object', ''))).lower()
            for a in accounts
        )

    # ---- Apple ------------------------------------------------------------

    def _apple_configured(self) -> bool:
        s = self._settings
        return bool(s.apple_team_id and s.apple_key_id and s.apple_private_key and s.apple_client_id)

    def _apple_client_secret(self) -> str:
        s = self._settings
        now = int(time.time())
        return jwt.encode(
            {'iss': s.apple_team_id, 'iat': now, 'exp': now + 300, 'aud': _APPLE_AUDIENCE, 'sub': s.apple_client_id},
            s.apple_private_key.replace('\\n', '\n'),
            algorithm='ES256',
            headers={'kid': s.apple_key_id},
        )

    @staticmethod
    def _apple_post(url: str, fields: dict) -> tuple[int, dict | None]:
        request = Request(
            url,
            data=urlencode(fields).encode(),
            headers={'Content-Type': 'application/x-www-form-urlencoded', 'Accept': 'application/json'},
            method='POST',
        )
        try:
            with urlopen(request, timeout=10) as response:
                raw = response.read().decode('utf-8')
                return response.status, (json.loads(raw) if raw else None)
        except HTTPError as exc:
            return exc.code, None
        except Exception:
            return 0, None

    def _revoke_apple(self, clerk_user_id: str) -> str:
        """Revoke the Apple grant using the provider token Clerk holds.

        Whether Clerk exposes a usable Apple token is UNVERIFIED against a real
        instance; any gap means 'not confirmed', never 'revoked'.
        """
        if not self._apple_configured():
            return 'unavailable'
        status, body = self._clerk(f'/users/{clerk_user_id}/oauth_access_tokens/oauth_apple', 'GET')
        tokens = body if isinstance(body, list) else (body or {}).get('data') if isinstance(body, dict) else None
        if status != 200:
            return 'failed'
        if not tokens:
            return 'unavailable'
        ok = True
        for entry in tokens:
            token = entry.get('token') if isinstance(entry, dict) else None
            if not token:
                ok = False
                continue
            data = urlencode(
                {
                    'client_id': self._settings.apple_client_id,
                    'client_secret': self._apple_client_secret(),
                    'token': token,
                    'token_type_hint': 'access_token',
                }
            ).encode()
            request = Request(
                _APPLE_REVOKE,
                data=data,
                headers={'Content-Type': 'application/x-www-form-urlencoded'},
                method='POST',
            )
            try:
                with urlopen(request, timeout=10) as response:
                    ok = ok and response.status == 200
            except Exception:
                ok = False
        return 'revoked' if ok else 'failed'
