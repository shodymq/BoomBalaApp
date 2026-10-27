# Local development login contract

This is a local-development convenience for the existing `MobileUser` and
`MobileSession` model. It is not a second identity, a `WebUser`, an OTP
bypass, or a production authentication method.

## Server-side guard

The route is mounted only when `APP_ENV` is `development` or `test`. The
service additionally requires `DEV_LOGIN_ENABLED=true` and a client address
inside `DEV_LOGIN_ALLOWED_CIDRS`. Startup validation rejects
`DEV_LOGIN_ENABLED=true` in `staging` and `production`. Staging and
production therefore have no public dev-login route, regardless of Flutter
configuration.

Local example:

```bash
cd backend
APP_ENV=development DEV_LOGIN_ENABLED=true \
  python scripts/issue_dev_login.py --phone '<existing MobileUser phone>'
```

The command must use the same local `DATABASE_URL` and `JWT_SECRET_KEY` as the
running API. It looks up an active existing `MobileUser`; it never creates a
user, family, child, or phone link. It prints `verification_id`, the random
credential, and its expiry once. Only the HMAC hash is persisted. Do not put
the output in Git, a URL, logs, crash reports, or a committed Flutter config.

## Endpoint

`POST /api/v1/mobile/auth/dev-login`

Request:

```json
{
  "phone": "+7XXXXXXXXXX",
  "verification_id": "dev_<random>",
  "credential": "<one-time credential printed by the local CLI>"
}
```

The response is the existing `MobileAuthResponse` containing the same
`MobileUser.id`, access token, and refresh token used by normal mobile auth.
Flutter must use the existing `/refresh` and `/logout` contracts; no special
session or token type exists for dev-login.

The credential is single-use, hash-only, attempt-limited to one attempt, and
expires after the configured TTL (default five minutes, maximum fifteen).
Unknown credential, mismatched phone, replay, and expiry all return the same
`401 dev_login_invalid` error. Disabled/out-of-network/unavailable access
returns `404 dev_login_unavailable`; unsafe server configuration returns `503`
and never issues a session.

For a local Flutter run, pass only uncommitted runtime values through the
existing environment mechanism. Never add a permanent owner phone, credential,
secret, or master code to source. Android emulators require an explicitly
allowed local CIDR that matches the API's observed client address; never use a
catch-all CIDR.
