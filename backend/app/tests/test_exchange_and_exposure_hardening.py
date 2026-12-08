"""F-06 / F-07 regression proof.

F-06: Clerk exchange is rate limited per client and reuses the JWKS cache, so
an unauthenticated caller cannot turn each request into an outbound JWKS fetch.
F-07: docs/OpenAPI are not served in staging/production, and an unsafe CORS
configuration (wildcard or non-HTTPS origins with credentials) cannot start.
"""

from __future__ import annotations

import io
import json
import time
import unittest
from unittest import mock

from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient
import jwt
from jwt.algorithms import RSAAlgorithm

from app.core.config.validation import (
    ProductionConfigurationError,
    validate_runtime_configuration,
)
from app.core.exceptions.http import DomainHTTPException
import app.main as app_main
from app.main import app
from app.modules.mobile_auth import clerk_verifier as verifier_module
from app.modules.mobile_auth.clerk_verifier import ClerkSessionVerifier, ClerkTokenVerificationError
from app.modules.mobile_auth.dependencies import get_clerk_session_verifier
from app.tests.test_production_guards import production_settings

ISSUER = 'https://clerk.example.test'
JWKS_URL = f'{ISSUER}/.well-known/jwks.json'


def _key_and_jwks(kid: str = 'kid-1'):
    private_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    jwk = json.loads(RSAAlgorithm.to_jwk(private_key.public_key()))
    jwk.update({'kid': kid, 'use': 'sig', 'alg': 'RS256'})
    return private_key, {'keys': [jwk]}


def _token(private_key, kid: str = 'kid-1') -> str:
    now = int(time.time())
    return jwt.encode(
        {'sub': 'user_1', 'iat': now, 'exp': now + 60, 'iss': ISSUER, 'azp': 'boombala-mobile'},
        private_key,
        algorithm='RS256',
        headers={'kid': kid},
    )


class JwksCacheTests(unittest.TestCase):
    def setUp(self) -> None:
        reset = getattr(verifier_module, '_reset_jwks_cache_for_tests', None)
        if reset:
            reset()
        self.settings = production_settings(clerk_issuer=ISSUER, clerk_jwks_url=JWKS_URL)
        self.private_key, self.jwks = _key_and_jwks()
        self.fetches = 0

        test = self

        class _Response(io.BytesIO):
            def __enter__(self):
                return self

            def __exit__(self, *exc):
                return False

        def fake_urlopen(request, timeout=None):
            # The real network boundary used by PyJWKClient.fetch_data.
            test.fetches += 1
            return _Response(json.dumps(test.jwks).encode())

        class _Opener:
            def open(self, request, timeout=None):
                return fake_urlopen(request, timeout)

        # PyJWT >= 2.13 fetches through urllib.request.build_opener().open.
        patcher = mock.patch('jwt.jwks_client.urllib.request.build_opener', lambda *handlers: _Opener())
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_valid_tokens_reuse_one_jwks_fetch(self) -> None:
        for _ in range(10):
            ClerkSessionVerifier(settings=self.settings)._decode_session_token(
                _token(self.private_key)
            )
        self.assertEqual(self.fetches, 1)

    def test_unknown_kid_flood_does_not_refetch_each_time(self) -> None:
        verifier = ClerkSessionVerifier(settings=self.settings)
        verifier._decode_session_token(_token(self.private_key))
        for index in range(20):
            other_key, _ = _key_and_jwks(f'attacker-{index}')
            with self.assertRaises(ClerkTokenVerificationError):
                verifier._decode_session_token(_token(other_key, f'attacker-{index}'))
        self.assertLessEqual(self.fetches, 2)


class _CountingVerifier:
    calls = 0

    def verify(self, session_token: str, **_):
        type(self).calls += 1
        raise ClerkTokenVerificationError('invalid')


class ClerkExchangeRateLimitTests(unittest.TestCase):
    def setUp(self) -> None:
        from app.core.rate_limit.service import reset_rate_limit_state

        reset_rate_limit_state()
        self.addCleanup(reset_rate_limit_state)
        _CountingVerifier.calls = 0
        app.dependency_overrides[get_clerk_session_verifier] = lambda: _CountingVerifier()
        self.addCleanup(app.dependency_overrides.pop, get_clerk_session_verifier, None)
        self.client = TestClient(app)

    def test_exchange_is_rate_limited_before_verification(self) -> None:
        headers = {'X-Forwarded-For': '198.51.100.77'}
        statuses = [
            self.client.post(
                '/api/v1/mobile/auth/clerk/exchange',
                json={'session_token': f'token-{i}'},
                headers=headers,
            ).status_code
            for i in range(40)
        ]
        self.assertIn(429, statuses)
        first_limited = statuses.index(429)
        self.assertTrue(all(code == 429 for code in statuses[first_limited:]))
        self.assertEqual(_CountingVerifier.calls, first_limited)
        self.assertLessEqual(first_limited, 30)


class DocsExposureTests(unittest.TestCase):
    def test_docs_and_openapi_are_disabled_outside_development(self) -> None:
        for env in ('staging', 'production'):
            with self.subTest(env=env):
                kwargs = app_main.fastapi_exposure_kwargs(production_settings(app_env=env))
                self.assertIsNone(kwargs['docs_url'])
                self.assertIsNone(kwargs['redoc_url'])
                self.assertIsNone(kwargs['openapi_url'])

    def test_docs_stay_available_for_local_development(self) -> None:
        from app.core.config.settings import Settings

        kwargs = app_main.fastapi_exposure_kwargs(Settings(app_env='development'))
        self.assertEqual(kwargs['docs_url'], '/docs')
        self.assertEqual(kwargs['openapi_url'], '/openapi.json')


class CorsConfigurationTests(unittest.TestCase):
    def test_wildcard_and_plain_http_origins_are_rejected(self) -> None:
        for env in ('staging', 'production'):
            for origins in (
                '*',
                'https://boombala.kz,*',
                'http://boombala.kz',
                'https://boombala.kz/',
                'https://*.boombala.kz',
                'null',
            ):
                with self.subTest(env=env, origins=origins):
                    with self.assertRaises(ProductionConfigurationError):
                        validate_runtime_configuration(
                            production_settings(app_env=env, backend_cors_origins=origins)
                        )

    def test_explicit_https_origins_are_accepted(self) -> None:
        validate_runtime_configuration(
            production_settings(
                backend_cors_origins='https://boombala.kz,https://ops.boombala.kz'
            )
        )


if __name__ == '__main__':
    unittest.main()
