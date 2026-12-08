"""F-05 regression proof: internal allowlists cannot be bypassed via the proxy.

Deployment topology (deploy/caddy/Caddyfile): Caddy on the same host proxies
public traffic to 127.0.0.1:8000 and sets X-Forwarded-For. Every public
request therefore arrives with peer 127.0.0.1, which is also the only entry of
CRM_BRIDGE_ALLOWED_IPS / WHATSAPP_ALLOWED_IPS.
"""

from __future__ import annotations

import unittest
from unittest import mock

from starlette.requests import Request

from app.core.config.settings import Settings
from app.core.exceptions.http import DomainHTTPException
from app.modules.admin_auth import router as admin_auth_router
from app.modules.admin_auth.schemas import StaffAccessTokenRequest
from app.modules.news import router as news_router
from app.modules.news.schemas import MobileNewsEventRequest
from app.modules.whatsapp.dependencies import require_whatsapp_service

TOKEN = 'w' * 40


def _request(peer: str, headers: dict[str, str] | None = None) -> Request:
    raw = [(k.lower().encode(), v.encode()) for k, v in (headers or {}).items()]
    return Request(
        {
            'type': 'http',
            'method': 'POST',
            'path': '/',
            'headers': raw,
            'client': (peer, 40000),
            'query_string': b'',
        }
    )


def _settings(**overrides) -> Settings:
    values = dict(
        app_env='test',
        whatsapp_service_token=TOKEN,
        whatsapp_allowed_ips='127.0.0.1,::1',
        crm_bridge_allowed_ips='127.0.0.1,::1',
        trusted_proxy_cidrs='127.0.0.1/32,::1/128',
    )
    values.update(overrides)
    return Settings(**values)


class _AllowAllRateLimit:
    def __init__(self, *_, **__) -> None:
        pass

    def consume(self, *_, **__):
        return mock.Mock(allowed=True, retry_after_seconds=0)


class WhatsAppAllowlistTests(unittest.TestCase):
    def _call(self, request: Request, settings: Settings) -> None:
        with mock.patch('app.modules.whatsapp.dependencies.RateLimitService', _AllowAllRateLimit):
            require_whatsapp_service(request, x_whatsapp_service_token=TOKEN, settings=settings)

    def _assert_forbidden(self, request: Request, settings: Settings | None = None) -> None:
        with self.assertRaises(DomainHTTPException) as ctx:
            self._call(request, settings or _settings())
        self.assertEqual(ctx.exception.status_code, 403)
        self.assertEqual(ctx.exception.code, 'whatsapp_source_forbidden')

    def test_public_client_through_local_proxy_is_forbidden(self) -> None:
        self._assert_forbidden(_request('127.0.0.1', {'X-Forwarded-For': '203.0.113.7'}))

    def test_spoofed_loopback_forwarded_header_is_forbidden(self) -> None:
        for value in ('127.0.0.1', '::1', '127.0.0.1, 127.0.0.1', 'garbage'):
            with self.subTest(xff=value):
                self._assert_forbidden(_request('127.0.0.1', {'X-Forwarded-For': value}))

    def test_spoof_prefix_does_not_hide_real_client(self) -> None:
        self._assert_forbidden(
            _request('127.0.0.1', {'X-Forwarded-For': '127.0.0.1, 203.0.113.7'})
        )

    def test_without_trusted_proxy_config_forwarded_loopback_peer_is_forbidden(self) -> None:
        self._assert_forbidden(
            _request('127.0.0.1', {'X-Forwarded-For': '203.0.113.7'}),
            _settings(trusted_proxy_cidrs=''),
        )

    def test_direct_loopback_call_is_allowed(self) -> None:
        self._call(_request('127.0.0.1'), _settings())

    def test_untrusted_peer_cannot_inject_forwarded_header(self) -> None:
        self._assert_forbidden(_request('198.51.100.9', {'X-Forwarded-For': '127.0.0.1'}))

    def test_allowlisted_public_ip_through_proxy_is_allowed(self) -> None:
        self._call(
            _request('127.0.0.1', {'X-Forwarded-For': '198.51.100.20'}),
            _settings(whatsapp_allowed_ips='198.51.100.20'),
        )


class _CapturingBridgeService:
    def __init__(self) -> None:
        self.source_ip = 'unset'

    def issue_staff_access_token(self, email, **kwargs):
        self.source_ip = kwargs['source_ip']
        return None


class StaffBridgeSourceIpTests(unittest.TestCase):
    def _source(self, request: Request, settings: Settings | None = None) -> str | None:
        service = _CapturingBridgeService()
        with mock.patch.object(admin_auth_router, 'get_settings', return_value=settings or _settings(), create=True), \
                mock.patch('app.core.network.client_ip.get_settings', return_value=settings or _settings(), create=True):
            admin_auth_router.issue_staff_access_token(
                StaffAccessTokenRequest(email='staff@example.com', requestId='r' * 16),
                request,
                x_crm_service_token=None,
                x_crm_staff_assertion=None,
                x_request_id=None,
                service=service,
            )
        return service.source_ip

    def test_proxied_public_request_is_not_seen_as_loopback(self) -> None:
        source = self._source(_request('127.0.0.1', {'X-Forwarded-For': '203.0.113.7'}))
        self.assertNotIn(source, ('127.0.0.1', '::1'))

    def test_spoofed_loopback_header_yields_no_source(self) -> None:
        source = self._source(_request('127.0.0.1', {'X-Forwarded-For': '127.0.0.1'}))
        self.assertNotIn(source, ('127.0.0.1', '::1'))

    def test_direct_loopback_call_keeps_loopback_source(self) -> None:
        self.assertEqual(self._source(_request('127.0.0.1')), '127.0.0.1')


class NewsEventClientIpTests(unittest.TestCase):
    def test_rate_limit_key_uses_real_client_behind_proxy(self) -> None:
        captured: dict[str, str] = {}

        class _Service:
            def record_event(self, news_id, **kwargs):
                captured['ip'] = kwargs['client_ip']

        with mock.patch('app.core.network.client_ip.get_settings', return_value=_settings(), create=True):
            news_router.record_news_event(
                'n1',
                MobileNewsEventRequest(event_type='view'),
                _request('127.0.0.1', {'X-Forwarded-For': '203.0.113.7'}),
                current_user=None,
                service=_Service(),
            )
        self.assertEqual(captured['ip'], '203.0.113.7')


if __name__ == '__main__':
    unittest.main()
