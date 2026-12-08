"""AppleIdentityTokenVerifier against locally generated keys (no network)."""

from __future__ import annotations

import hashlib
import json
import time
import unittest

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa

from app.core.security.apple_identity import (
    APPLE_ISSUER,
    AppleIdentityTokenVerifier,
    AppleTokenInvalid,
)

CLIENT_ID = 'kz.boombala.app'


def _key():
    return rsa.generate_private_key(public_exponent=65537, key_size=2048)


def _jwk(private, kid):
    jwk = json.loads(jwt.algorithms.RSAAlgorithm.to_jwk(private.public_key()))
    jwk.update(kid=kid, alg='RS256', use='sig')
    return jwk


class AppleIdentityTokenTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.apple = _key()
        cls.attacker = _key()

    def setUp(self) -> None:
        self.fetches = 0
        self.jwks = {'keys': [_jwk(self.apple, 'k1')]}

        def fetch():
            self.fetches += 1
            return self.jwks

        self.verifier = AppleIdentityTokenVerifier(CLIENT_ID, jwks_fetcher=fetch)

    def _token(self, key=None, kid='k1', alg='RS256', **overrides):
        now = int(time.time())
        claims = {'iss': APPLE_ISSUER, 'aud': CLIENT_ID, 'sub': '001234.abcd', 'iat': now, 'exp': now + 600}
        claims.update(overrides)
        claims = {k: v for k, v in claims.items() if v is not None}
        return jwt.encode(claims, key or self.apple, algorithm=alg, headers={'kid': kid})

    def _rejects(self, token, **kw) -> None:
        with self.assertRaises(AppleTokenInvalid):
            self.verifier.verify(token, **kw)

    def test_valid_token_yields_subject(self) -> None:
        identity = self.verifier.verify(self._token())
        self.assertEqual(identity.subject, '001234.abcd')
        self.assertIsNone(identity.email)

    def test_private_relay_email_is_recognised(self) -> None:
        identity = self.verifier.verify(self._token(
            email='x1y2@privaterelay.appleid.com', email_verified='true', is_private_email='true'))
        self.assertTrue(identity.is_private_email)
        self.assertTrue(identity.email_verified)

    def test_wrong_signature_issuer_audience_expiry_subject_are_rejected(self) -> None:
        self._rejects(self._token(key=self.attacker))
        self._rejects(self._token(iss='https://evil.example'))
        self._rejects(self._token(aud='com.other.app'))
        self._rejects(self._token(exp=int(time.time()) - 3600))
        self._rejects(self._token(iat=int(time.time()) + 3600, exp=int(time.time()) + 7200))
        self._rejects(self._token(sub=None))
        self._rejects(self._token(sub='  '))
        self._rejects('not-a-jwt')
        self._rejects('')

    def test_non_rs256_and_unknown_kid_are_rejected(self) -> None:
        self._rejects(jwt.encode({'sub': 'x'}, 'secret', algorithm='HS256', headers={'kid': 'k1'}))
        self._rejects(self._token(kid='nope'))

    def test_nonce_is_checked_when_expected(self) -> None:
        raw = 'raw-nonce-123'
        good = self._token(nonce=hashlib.sha256(raw.encode()).hexdigest())
        self.assertEqual(self.verifier.verify(good, expected_nonce=raw).subject, '001234.abcd')
        self._rejects(good, expected_nonce='other')
        self._rejects(self._token(), expected_nonce=raw)

    def test_rotated_key_is_fetched_but_unknown_kids_do_not_hammer_apple(self) -> None:
        self.verifier.verify(self._token())
        self.assertEqual(self.fetches, 1)
        for _ in range(5):
            self._rejects(self._token(kid='forged'))
        self.assertEqual(self.fetches, 1)  # within the minute: cached keys only

    def test_keys_unavailable_fails_closed(self) -> None:
        def broken():
            raise OSError('network down')

        verifier = AppleIdentityTokenVerifier(CLIENT_ID, jwks_fetcher=broken)
        with self.assertRaises(AppleTokenInvalid):
            verifier.verify(self._token())


if __name__ == '__main__':
    unittest.main()
