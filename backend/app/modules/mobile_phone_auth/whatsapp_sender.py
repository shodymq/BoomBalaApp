"""Official Meta WhatsApp Cloud API delivery of an authentication template.

Docs: https://developers.facebook.com/documentation/business-messaging/whatsapp/templates/authentication-templates/copy-code-button-authentication-templates/
The template must be an approved AUTHENTICATION template (copy-code or
one-tap). The code goes in the body parameter and again in the button
parameter, which is how Meta requires it. Redirects are never followed and the
code and the access token are never logged.
"""

from __future__ import annotations

import json
import logging
import urllib.error
import urllib.request
from dataclasses import dataclass
from typing import Callable

from ...core.config.settings import Settings
from .kz_phone import mask_phone

logger = logging.getLogger(__name__)


class SendFailed(Exception):
    """Delivery failed. ``reason``: 'not_on_whatsapp', 'rejected', 'unavailable'."""

    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


@dataclass(frozen=True)
class HttpResult:
    status: int
    body: dict | None


HttpPost = Callable[[str, dict, dict, int], HttpResult]


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):  # noqa: D401
        return None


def _default_post(url: str, headers: dict, payload: dict, timeout: int) -> HttpResult:
    request = urllib.request.Request(
        url, data=json.dumps(payload).encode('utf-8'), headers=headers, method='POST'
    )
    opener = urllib.request.build_opener(_NoRedirect)
    try:
        with opener.open(request, timeout=timeout) as response:
            raw = response.read()
            return HttpResult(response.status, _json(raw))
    except urllib.error.HTTPError as exc:
        return HttpResult(exc.code, _json(exc.read()))
    except (urllib.error.URLError, TimeoutError, OSError):
        return HttpResult(0, None)


def _json(raw: bytes) -> dict | None:
    try:
        value = json.loads(raw.decode('utf-8'))
    except (ValueError, UnicodeDecodeError):
        return None
    return value if isinstance(value, dict) else None


# Meta error codes: 131026 = message undeliverable (number not on WhatsApp).
_NOT_ON_WHATSAPP = {131026, 131021}


class WhatsAppOtpSender:
    def __init__(self, settings: Settings, *, post: HttpPost | None = None) -> None:
        self._s = settings
        self._post = post or _default_post

    def send_code(self, phone: str, code: str, locale: str) -> None:
        provider = self._s.whatsapp_otp_provider
        if provider == 'console':
            logger.warning('WhatsApp OTP (console, dev only) to=%s code=%s', mask_phone(phone), code)
            return
        language = self._s.whatsapp_otp_template_lang_kk if locale == 'kk' else self._s.whatsapp_otp_template_lang_ru
        url = (
            f'{self._s.whatsapp_cloud_api_base.rstrip("/")}/{self._s.whatsapp_cloud_api_version}/'
            f'{self._s.whatsapp_cloud_phone_number_id}/messages'
        )
        payload = {
            'messaging_product': 'whatsapp',
            'recipient_type': 'individual',
            'to': phone.lstrip('+'),
            'type': 'template',
            'template': {
                'name': self._s.whatsapp_otp_template_name,
                'language': {'code': language},
                'components': [
                    {'type': 'body', 'parameters': [{'type': 'text', 'text': code}]},
                    {
                        'type': 'button',
                        'sub_type': 'url',
                        'index': '0',
                        'parameters': [{'type': 'text', 'text': code}],
                    },
                ],
            },
        }
        headers = {
            'Authorization': f'Bearer {self._s.whatsapp_cloud_access_token}',
            'Content-Type': 'application/json',
        }
        result = self._post(url, headers, payload, self._s.whatsapp_otp_send_timeout_seconds)
        if 200 <= result.status < 300:
            return
        error = (result.body or {}).get('error') if result.body else None
        error_code = error.get('code') if isinstance(error, dict) else None
        logger.warning(
            'WhatsApp OTP delivery failed to=%s http=%s meta_code=%s',
            mask_phone(phone), result.status, error_code,
        )
        if error_code in _NOT_ON_WHATSAPP:
            raise SendFailed('not_on_whatsapp')
        if result.status in (0, 429) or result.status >= 500:
            raise SendFailed('unavailable')
        raise SendFailed('rejected')
