#!/usr/bin/env python3
"""Check that the production Clerk / Google settings of the app and the backend
agree with each other, before building the AAB or deploying the backend.

Reads only environment variables and never prints secret values.

  MOBILE_CLERK_PUBLISHABLE_KEY    pk_live_... (app build)
  MOBILE_GOOGLE_SERVER_CLIENT_ID  Google OAuth Web client ID (app build)
  CLERK_ISSUER                    backend: https://<Clerk frontend API host>
  CLERK_JWKS_URL                  backend, optional (default: <issuer>/.well-known/jwks.json)
  CLERK_AUTHORIZED_PARTIES        backend: comma-separated allowed `azp` values
  CLERK_SECRET_KEY                backend: sk_live_... (only its kind is checked)

Usage: python3 scripts/release/check_auth_config.py [--online]
  --online also fetches the public JWKS document from the issuer.
Exit code 0 = no failures (warnings allowed), 1 = at least one failure.
"""
from __future__ import annotations

import base64
import json
import os
import sys
import urllib.request
from urllib.parse import urlparse

failures: list[str] = []
warnings: list[str] = []


def env(name: str) -> str:
    return os.environ.get(name, '').strip()


def fail(msg: str) -> None:
    failures.append(msg)


def clerk_host_from_key(key: str) -> str | None:
    if not key.startswith(('pk_live_', 'pk_test_')):
        return None
    encoded = key.split('_', 2)[2]
    encoded += '=' * (-len(encoded) % 4)
    try:
        host = base64.b64decode(encoded).decode().rstrip('$')
    except Exception:
        return None
    return host if '.' in host else None


def main() -> int:
    online = '--online' in sys.argv[1:]

    pk = env('MOBILE_CLERK_PUBLISHABLE_KEY')
    host = clerk_host_from_key(pk)
    if not pk.startswith('pk_live_'):
        fail('MOBILE_CLERK_PUBLISHABLE_KEY must be a pk_live_ key of the Clerk production instance')
    if host is None:
        fail('MOBILE_CLERK_PUBLISHABLE_KEY is malformed (cannot decode the frontend API host)')
    elif host.endswith('.accounts.dev'):
        fail(f'publishable key points at a Clerk development instance ({host})')

    google = env('MOBILE_GOOGLE_SERVER_CLIENT_ID')
    if not google.endswith('.apps.googleusercontent.com') or 'placeholder' in google.lower():
        fail('MOBILE_GOOGLE_SERVER_CLIENT_ID must be the Google OAuth *Web* client ID')

    issuer = env('CLERK_ISSUER').rstrip('/')
    parsed = urlparse(issuer)
    if parsed.scheme != 'https' or not parsed.hostname:
        fail('CLERK_ISSUER must be an https URL')
    elif host and parsed.hostname != host:
        fail(f'CLERK_ISSUER host ({parsed.hostname}) differs from the app key host ({host}): '
             'app and backend use different Clerk instances')

    jwks = env('CLERK_JWKS_URL') or (f'{issuer}/.well-known/jwks.json' if issuer else '')
    if jwks and urlparse(jwks).hostname != parsed.hostname:
        fail('CLERK_JWKS_URL is not on the issuer host')

    parties = [p.strip() for p in env('CLERK_AUTHORIZED_PARTIES').split(',') if p.strip()]
    if not parties:
        fail('CLERK_AUTHORIZED_PARTIES is empty (the backend refuses to start in production)')
    for party in parties:
        p = urlparse(party)
        if p.scheme != 'https' or not p.hostname or p.path not in ('', '/'):
            warnings.append(f'authorized party {party!r} is not a bare https origin; '
                            'Clerk `azp` is usually the origin of the frontend that created the token')

    secret = env('CLERK_SECRET_KEY')
    if not secret:
        fail('CLERK_SECRET_KEY is not set')
    elif not secret.startswith('sk_live_'):
        fail('CLERK_SECRET_KEY is not a live (production) secret key')

    if online and jwks:
        try:
            with urllib.request.urlopen(jwks, timeout=10) as response:
                keys = json.load(response).get('keys', [])
            if not keys:
                fail('JWKS document has no keys')
        except Exception as error:  # network or JSON error
            fail(f'could not fetch JWKS from the issuer: {type(error).__name__}')

    print(f'clerk frontend host: {host or "?"}')
    print(f'authorized parties: {len(parties)}')
    for w in warnings:
        print(f'WARN: {w}')
    for f in failures:
        print(f'FAIL: {f}')
    print('RESULT: PASS' if not failures else 'RESULT: FAIL')
    return 0 if not failures else 1


if __name__ == '__main__':
    sys.exit(main())
