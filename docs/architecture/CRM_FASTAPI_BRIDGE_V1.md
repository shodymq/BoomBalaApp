# CRM → FastAPI staff bridge V1

The bridge has two independent protections:

1. `X-CRM-Service-Token` authenticates the CRM server process and is checked
   against `CRM_SERVICE_TOKEN` from a secret store.
2. `X-CRM-Staff-Assertion` binds the request to the staff actor authenticated
   by the CRM. It is signed with the separate `CRM_STAFF_ASSERTION_SECRET`.

FastAPI never trusts a role, branch, or email supplied by the CRM. It verifies
the assertion, loads `AdminUser` by the signed `staffId`, checks that the
signed email equals the database email, and puts the database role and branch
scope into the short-lived FastAPI token.

## Assertion format

```text
v1.<base64url(payload without padding)>.<lowercase HMAC-SHA256>
```

Payload:

```json
{
  "staffId": "<FastAPI AdminUser.id>",
  "email": "staff@example.com",
  "requestId": "<same body requestId>",
  "issuedAt": 1793188800,
  "expiresAt": 1793188860
}
```

The payload is signed over the exact base64url segment. `expiresAt` is at most
60 seconds after `issuedAt` by default, with a five-second clock-skew allowance
for a future `issuedAt`. The assertion is request-bound; changing the email,
staff ID, or request ID invalidates the operation. The service token and
assertion are never logged or returned.

## Token endpoint

```http
POST /api/v1/admin/auth/service/staff-access-token
X-CRM-Service-Token: <CRM service secret>
X-CRM-Staff-Assertion: <signed assertion>
X-Request-ID: <optional correlation id>
Content-Type: application/json

{"email":"staff@example.com","requestId":"<same assertion requestId>"}
```

The assertion is always checked against the JSON body's `requestId`; the
optional `X-Request-ID` header is correlation metadata only and cannot change
the identity binding.

The response contains only a short-lived FastAPI access token and the database
staff projection. No refresh token is returned. The bridge reuses one active
short-lived session per staff actor so concurrent CRM requests do not revoke
each other; the PostgreSQL partial unique index
`uq_admin_sessions_one_active_bridge` enforces this invariant.

Required errors are `401` for missing/invalid service or assertion credentials,
`403` for source IP or staff identity mismatch, and `503` when required bridge
secrets are not configured. CRM must fail closed and must not fall back to a
legacy booking writer after a FastAPI mutation error.
