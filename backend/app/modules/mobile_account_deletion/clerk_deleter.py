from __future__ import annotations

import logging
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

from ...core.config.settings import Settings

logger = logging.getLogger(__name__)


class ClerkIdentityDeleter:
    """Deletes the Clerk user through the Clerk Backend API.

    Returns True when the identity no longer exists in Clerk (deleted now or
    already gone), False when it could not be confirmed. Never raises and never
    logs the secret key or tokens.
    """

    def __init__(self, settings: Settings) -> None:
        self._secret_key = settings.clerk_secret_key

    def delete(self, clerk_user_id: str) -> bool:
        if not self._secret_key:
            logger.warning('Clerk secret key not configured; identity deletion pending')
            return False
        request = Request(
            f'https://api.clerk.com/v1/users/{clerk_user_id}',
            headers={
                'Authorization': f'Bearer {self._secret_key}',
                'Accept': 'application/json',
            },
            method='DELETE',
        )
        try:
            with urlopen(request, timeout=10):
                return True
        except HTTPError as exc:
            if exc.code == 404:
                return True
            logger.warning('Clerk identity deletion failed: HTTP %s', exc.code)
        except URLError:
            logger.warning('Clerk identity deletion failed: Clerk unreachable')
        return False
