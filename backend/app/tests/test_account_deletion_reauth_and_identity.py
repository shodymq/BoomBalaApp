from __future__ import annotations

import time
import unittest
from unittest import mock

from app.core.config.settings import Settings
from app.modules.mobile_account_deletion.clerk_deleter import ClerkIdentityDeleter
from app.modules.mobile_auth.clerk_verifier import (
    ClerkSessionVerifier,
    ClerkTokenVerificationError,
)


def _verifier(claims: dict) -> ClerkSessionVerifier:
    v = ClerkSessionVerifier(settings=Settings(app_env='test'))
    v._decode_session_token = lambda token: claims  # type: ignore[method-assign]
    v._fetch_clerk_user = lambda uid: {  # type: ignore[method-assign]
        'primary_email_address_id': 'e',
        'email_addresses': [{'id': 'e', 'email_address': 'a@b.kz', 'verification': {'status': 'verified'}}],
    }
    return v


class RealReauthenticationTests(unittest.TestCase):
    """`iat` alone proves only that a session is alive (tokens are re-minted
    every minute); `fva` proves the person authenticated recently."""

    def _claims(self, **extra) -> dict:
        return {'sub': 'user_1', 'iat': time.time(), 'exp': time.time() + 60, **extra}

    def test_fresh_token_of_a_long_lived_session_is_rejected(self) -> None:
        v = _verifier(self._claims(fva=[600, -1]))  # signed in 10 hours ago
        with self.assertRaises(ClerkTokenVerificationError):
            v.verify('t', max_token_age_seconds=300, max_first_factor_age_minutes=5)

    def test_recent_first_factor_is_accepted(self) -> None:
        v = _verifier(self._claims(fva=[1, -1]))
        self.assertEqual(
            v.verify('t', max_token_age_seconds=300, max_first_factor_age_minutes=5).clerk_user_id,
            'user_1',
        )

    def test_missing_malformed_or_negative_fva_fails_closed(self) -> None:
        for extra in ({}, {'fva': []}, {'fva': 'x'}, {'fva': [-1, -1]}, {'fva': [True, 0]}, {'fva': [None]}):
            with self.assertRaises(ClerkTokenVerificationError, msg=str(extra)):
                _verifier(self._claims(**extra)).verify(
                    't', max_token_age_seconds=300, max_first_factor_age_minutes=5
                )

    def test_old_iat_still_rejected_even_with_recent_factor(self) -> None:
        v = _verifier({'sub': 'u', 'iat': time.time() - 1000, 'exp': time.time() + 60, 'fva': [0, -1]})
        with self.assertRaises(ClerkTokenVerificationError):
            v.verify('t', max_token_age_seconds=300, max_first_factor_age_minutes=5)

    def test_normal_sign_in_unaffected(self) -> None:
        # No freshness arguments: ordinary exchange keeps working.
        _verifier(self._claims()).verify('t')


class FakeClerk:
    """Replaces ClerkIdentityDeleter._clerk (status, body)."""

    def __init__(self, routes: dict) -> None:
        self.routes = routes
        self.calls: list[tuple[str, str]] = []

    def __call__(self, path: str, method: str):
        self.calls.append((method, path))
        return self.routes.get((method, path), (0, None))


def _deleter(settings: Settings, clerk: FakeClerk) -> ClerkIdentityDeleter:
    d = ClerkIdentityDeleter(settings)
    d._clerk = clerk  # type: ignore[method-assign]
    return d


class IdentityDeletionTests(unittest.TestCase):
    base = dict(app_env='test', clerk_secret_key='sk_test')

    def test_unconfigured_secret_means_pending_not_success(self) -> None:
        d = ClerkIdentityDeleter(Settings(app_env='test'))
        self.assertFalse(d.delete('u1').deleted)

    def test_already_gone_counts_as_deleted(self) -> None:
        d = _deleter(Settings(**self.base), FakeClerk({('GET', '/users/u1'): (404, None)}))
        self.assertTrue(d.delete('u1').deleted)

    def test_lookup_failure_does_not_claim_deletion(self) -> None:
        d = _deleter(Settings(**self.base), FakeClerk({}))  # network down
        self.assertFalse(d.delete('u1').deleted)

    def test_google_only_user_is_deleted_without_apple_step(self) -> None:
        clerk = FakeClerk({
            ('GET', '/users/u1'): (200, {'external_accounts': [{'provider': 'oauth_google'}]}),
            ('DELETE', '/users/u1'): (200, {}),
        })
        r = _deleter(Settings(**self.base), clerk).delete('u1')
        self.assertEqual((r.deleted, r.apple), (True, 'not_applicable'))

    def test_apple_user_without_apple_config_is_deleted_but_flagged(self) -> None:
        clerk = FakeClerk({
            ('GET', '/users/u1'): (200, {'external_accounts': [{'provider': 'oauth_apple'}]}),
            ('DELETE', '/users/u1'): (200, {}),
        })
        r = _deleter(Settings(**self.base), clerk).delete('u1')
        self.assertEqual((r.deleted, r.apple), (True, 'not_confirmed'))

    def test_apple_user_with_no_token_available_is_flagged_never_claimed_revoked(self) -> None:
        settings = Settings(**self.base, apple_team_id='T', apple_key_id='K',
                            apple_private_key='x', apple_client_id='C')
        clerk = FakeClerk({
            ('GET', '/users/u1'): (200, {'external_accounts': [{'provider': 'oauth_apple'}]}),
            ('GET', '/users/u1/oauth_access_tokens/oauth_apple'): (200, []),
            ('DELETE', '/users/u1'): (200, {}),
        })
        r = _deleter(settings, clerk).delete('u1')  # nothing to revoke: not retryable
        self.assertEqual((r.deleted, r.apple), (True, 'not_confirmed'))

    def test_apple_revocation_success_is_reported_only_on_apple_200(self) -> None:
        settings = Settings(**self.base, apple_team_id='T', apple_key_id='K',
                            apple_private_key='x', apple_client_id='C')
        clerk = FakeClerk({
            ('GET', '/users/u1'): (200, {'external_accounts': [{'provider': 'oauth_apple'}]}),
            ('GET', '/users/u1/oauth_access_tokens/oauth_apple'): (200, [{'token': 'apple-token'}]),
            ('DELETE', '/users/u1'): (200, {}),
        })
        d = _deleter(settings, clerk)

        class Resp:
            def __init__(self, status): self.status = status
            def __enter__(self): return self
            def __exit__(self, *a): return False

        with mock.patch.object(ClerkIdentityDeleter, '_apple_client_secret', return_value='jwt'):
            with mock.patch('app.modules.mobile_account_deletion.clerk_deleter.urlopen',
                            return_value=Resp(200)) as opened:
                r = d.delete('u1')
                body = opened.call_args[0][0].data.decode()
        self.assertEqual((r.deleted, r.apple), (True, 'revoked'))
        self.assertIn('token=apple-token', body)
        from urllib.error import HTTPError
        with mock.patch.object(ClerkIdentityDeleter, '_apple_client_secret', return_value='jwt'):
            with mock.patch('app.modules.mobile_account_deletion.clerk_deleter.urlopen',
                            side_effect=HTTPError('u', 400, 'bad', {}, None)):
                self.assertEqual(_deleter(settings, clerk).delete('u1').apple, 'not_confirmed')

    def test_configured_apple_revoke_failure_keeps_the_clerk_user(self) -> None:
        settings = Settings(**self.base, apple_team_id='T', apple_key_id='K',
                            apple_private_key='not-a-key', apple_client_id='C')
        clerk = FakeClerk({
            ('GET', '/users/u1'): (200, {'external_accounts': [{'provider': 'oauth_apple'}]}),
            ('GET', '/users/u1/oauth_access_tokens/oauth_apple'): (200, [{'token': 't'}]),
            ('DELETE', '/users/u1'): (200, {}),
        })
        r = _deleter(settings, clerk).delete('u1')  # bad key must not raise
        self.assertEqual((r.deleted, r.apple), (False, 'not_confirmed'))
        self.assertNotIn(('DELETE', '/users/u1'), clerk.calls)

    def test_clerk_delete_failure_is_reported_as_pending(self) -> None:
        clerk = FakeClerk({
            ('GET', '/users/u1'): (200, {'external_accounts': []}),
            ('DELETE', '/users/u1'): (500, None),
        })
        self.assertFalse(_deleter(Settings(**self.base), clerk).delete('u1').deleted)


if __name__ == '__main__':
    unittest.main()


class AppleAuthorizationCodeRevocationTests(unittest.TestCase):
    configured = dict(app_env='test', clerk_secret_key='sk_test', apple_team_id='T',
                      apple_key_id='K', apple_private_key='x', apple_client_id='kz.boombala.app')

    def _run(self, responses, subject='apple-sub-1'):
        class _Verifier:
            def verify(self, token, expected_nonce=None):
                from app.core.security.apple_identity import AppleIdentity, AppleTokenInvalid
                if token != 'idt':
                    raise AppleTokenInvalid('bad')
                return AppleIdentity(subject, None, False, False)

        d = ClerkIdentityDeleter(Settings(**self.configured), apple_verifier=_Verifier())
        calls = []

        def post(url, fields):
            calls.append((url, dict(fields)))
            return responses.pop(0)

        user = {'external_accounts': [{'provider': 'oauth_apple', 'provider_user_id': 'apple-sub-1'}]}
        with mock.patch.object(ClerkIdentityDeleter, '_apple_client_secret', return_value='jwt'), \
                mock.patch.object(ClerkIdentityDeleter, '_get_user', return_value=user), \
                mock.patch.object(ClerkIdentityDeleter, '_apple_post', side_effect=post):
            return d.revoke_with_authorization_code('code-1', clerk_user_id='u1'), calls

    def test_code_is_exchanged_and_its_refresh_token_revoked(self) -> None:
        result, calls = self._run([(200, {'refresh_token': 'r1', 'access_token': 'a1', 'id_token': 'idt'}), (200, None)])
        self.assertEqual(result, 'revoked')
        self.assertEqual(calls[0][0], 'https://appleid.apple.com/auth/token')
        self.assertEqual(calls[0][1]['grant_type'], 'authorization_code')
        self.assertEqual(calls[0][1]['code'], 'code-1')
        self.assertEqual(calls[0][1]['client_id'], 'kz.boombala.app')
        self.assertEqual(calls[1][0], 'https://appleid.apple.com/auth/revoke')
        self.assertEqual(calls[1][1]['token'], 'r1')
        self.assertEqual(calls[1][1]['token_type_hint'], 'refresh_token')

    def test_exchange_or_revoke_failure_is_never_reported_as_revoked(self) -> None:
        self.assertEqual(self._run([(400, None)])[0], 'failed')
        self.assertEqual(self._run([(200, {})])[0], 'failed')
        self.assertEqual(self._run([(200, {'refresh_token': 'r1', 'id_token': 'idt'}), (500, None)])[0], 'failed')

    def test_h01_code_of_another_apple_id_is_never_revoked(self) -> None:
        result, calls = self._run([(200, {'refresh_token': 'r1', 'id_token': 'idt'})], subject='someone-else')
        self.assertEqual(result, 'failed')
        self.assertEqual([c[0] for c in calls], ['https://appleid.apple.com/auth/token'])

    def test_h01_unverifiable_id_token_is_never_revoked(self) -> None:
        for body in ({'refresh_token': 'r1'}, {'refresh_token': 'r1', 'id_token': 'forged'}):
            result, calls = self._run([(200, body)])
            self.assertEqual(result, 'failed')
            self.assertEqual(len(calls), 1)

    def test_h01_account_without_apple_identity_makes_no_apple_call(self) -> None:
        d = ClerkIdentityDeleter(Settings(**self.configured))
        with mock.patch.object(ClerkIdentityDeleter, '_get_user', return_value={'external_accounts': []}), \
                mock.patch.object(ClerkIdentityDeleter, '_apple_post') as post:
            self.assertEqual(d.revoke_with_authorization_code('code-1', clerk_user_id='u1'), 'failed')
            self.assertEqual(d.revoke_with_authorization_code('code-1', clerk_user_id=None), 'failed')
        post.assert_not_called()

    def test_unconfigured_apple_is_unavailable_and_makes_no_call(self) -> None:
        d = ClerkIdentityDeleter(Settings(app_env='test', clerk_secret_key='sk_test'))
        with mock.patch.object(ClerkIdentityDeleter, '_apple_post') as post:
            self.assertEqual(d.revoke_with_authorization_code('code-1', clerk_user_id='u1'), 'unavailable')
        post.assert_not_called()

    def test_already_revoked_apple_user_skips_clerk_token_lookup(self) -> None:
        clerk = FakeClerk({
            ('GET', '/users/u1'): (200, {'external_accounts': [{'provider': 'oauth_apple'}]}),
            ('DELETE', '/users/u1'): (200, {}),
        })
        r = _deleter(Settings(**self.configured), clerk).delete('u1', apple_already_revoked=True)
        self.assertEqual((r.deleted, r.apple), (True, 'revoked'))
        self.assertNotIn(('GET', '/users/u1/oauth_access_tokens/oauth_apple'), clerk.calls)

