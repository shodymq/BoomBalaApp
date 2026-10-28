# Phone OTP provider contract (V1 foundation)

Status: contract only. Production phone OTP is **not enabled** until a Kazakhstan
SMS provider is contracted, credentials are installed outside git, and mobile +
browser end-to-end checks pass.

## Canonical identity

The only parent identity is `MobileUser`. A successful phone verification finds
or creates the existing `MobileUser` by normalized E.164 phone (`+7XXXXXXXXXX`)
and returns its stable `id`. The browser and Flutter clients use the same
identity. Do not create `WebUser`, copy children, or auto-link an anonymous
lead to a user merely because an unverified phone string matches.

Existing family data remains attached to `MobileUser.id`; a new device starts a
new `MobileSession` for the same user.

## FastAPI endpoints

These existing endpoints are the canonical API surface:

`POST /api/v1/mobile/auth/request-otp`

Request:

```json
{"phone": "+77071234567"}
```

Response `200` (never contains the code or provider response):

```json
{
  "verification_id": "otp_<opaque-id>",
  "expires_in_seconds": 300,
  "resend_after_seconds": 60
}
```

The response is intentionally indistinguishable for existing and not-yet-known
phones. The server stores only a hash of the code and a single active challenge
per normalized phone.

`POST /api/v1/mobile/auth/verify-otp`

Request:

```json
{
  "phone": "+77071234567",
  "verification_id": "otp_<opaque-id>",
  "code": "123456"
}
```

Response is the existing `MobileAuthResponse` with `access_token`,
`refresh_token`, token TTLs, and the canonical `user.id`/`user.phone`.

`POST /api/v1/mobile/auth/refresh` accepts the existing refresh token and
rotates it. `POST /api/v1/mobile/auth/logout` revokes the current
`MobileSession`; the access token and refresh token must then fail with
`authentication_required`.

## SMS adapter interface

The application owns challenge generation, hashing, TTL, attempt counting and
replay prevention. The provider adapter only delivers an already-generated
message and returns a non-sensitive delivery reference:

```python
from datetime import datetime
from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True)
class SmsOtpDelivery:
    provider_message_id: str
    accepted_at: datetime


class SmsOtpProvider(Protocol):
    def send_otp(
        self,
        *,
        phone_e164: str,
        code: str,
        verification_id: str,
        expires_in_seconds: int,
    ) -> SmsOtpDelivery: ...
```

Provider requirements for Kazakhstan:

- accept only normalized `+7XXXXXXXXXX` numbers;
- use a contracted sender/channel permitted for Kazakh numbers;
- keep credentials in the protected service environment, never in git or
  request logs;
- enforce a bounded connect/read timeout and map provider failure to
  `503 otp_delivery_unavailable` without exposing provider details;
- make retries explicit and bounded; a retry must not create a second active
  challenge or leak whether a phone belongs to an account;
- return a provider message reference for operational correlation, but never
  persist or log the OTP code;
- document data-processing, retention, sender registration and delivery-status
  requirements before production approval.

The concrete vendor is a deployment decision and is intentionally not named
here without a contract and credentials. A vendor SDK must be wrapped by this
interface, not imported by routers or Flutter.

## Security and runtime gates

- `OTP_MOCK_MODE=true` is allowed only for local development/tests. It is
  forbidden in staging/production.
- Production/staging must fail closed unless a real `SmsOtpProvider` is
  configured and startup validation confirms its required settings.
- Challenge TTL is `OTP_CODE_TTL_SECONDS`; attempts are capped by
  `OTP_MAX_ATTEMPTS`; resend and request/verify limits use the existing OTP
  settings and `AuthProtectionService`.
- A successful verification consumes the challenge before issuing the session;
  an expired, consumed, or exhausted challenge returns the same
  `401 invalid_otp` shape.
- Rate limiting and error responses must not reveal whether a `MobileUser`
  exists.
- OTP values, authorization headers, refresh tokens and SMS bodies are never
  logged. Correlate provider errors with `X-Request-ID` and a redacted
  `verification_id` only.

## Browser BFF rule

The Next.js site may expose same-origin BFF routes, but those routes must call
the FastAPI contract above and set a `Secure`, `HttpOnly`, `SameSite=Lax`
browser session cookie. The cookie is a transport wrapper for the existing
FastAPI `MobileSession`, not a second user table or identity. BFF logout must
call FastAPI logout and clear the cookie. Site and Flutter may have separate
sessions, but both resolve to the same `MobileUser.id`.

## Production acceptance

Do not claim phone OTP production-ready until all of the following are
evidenced:

1. contracted Kazakhstan SMS provider and non-placeholder credentials;
2. provider adapter tests for success, timeout, rejected delivery and bounded
   retry;
3. FastAPI tests for TTL, attempts, resend, replay, enumeration resistance,
   stable `MobileUser` identity, refresh rotation and revocation;
4. browser BFF and Flutter E2E tests against the same staging database;
5. logs inspected to prove that OTP codes and tokens do not appear.

