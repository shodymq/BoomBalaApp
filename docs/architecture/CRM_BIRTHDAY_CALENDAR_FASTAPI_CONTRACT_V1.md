# CRM birthday calendar and booking contract V1

This is the backend contract for the existing Next.js Platform CRM calendar.
It is additive to the staff bridge contract in
`docs/architecture/CRM_FASTAPI_BRIDGE_V1.md`. The CRM must obtain a short-lived
FastAPI staff token with the bridge before calling these routes. It must not
send a role or branch scope as an authorization claim and must not fall back to
the legacy booking writer after a FastAPI mutation failure.

All paths below are relative to `/api/v1`. IDs are opaque FastAPI IDs returned
by the API. The examples use placeholders where a deployment-specific catalog
ID is required; clients must never manufacture IDs.

## Roles and branch scope

The read-only booking catalog, timeline, lead inbox, and booking mutations
accept only `super_admin` (owner) and `sales_manager` (banquet manager).

- `super_admin` and `sales_manager` may read any active branch.
- Other FastAPI roles receive `403` on CRM lead and booking routes. Assign the
  linked staff account the matching FastAPI role before enabling CRM access.
- Catalog writes remain on the existing catalog-admin routes and are not
  granted by this contract.
- Customer name and phone in the timeline are returned only to roles allowed
  to work with client data (`super_admin`, `sales_manager`).

## Booking-scoped catalog

```http
GET /api/v1/admin/birthday-bookings/catalog?branchId=<branch-id>
Authorization: Bearer <FastAPI staff access token>
```

`branchId` is optional and should be supplied by the CRM after the manager
chooses a branch.

Response `200`:

```json
{
  "branches": [
    {
      "id": "<real-branch-id>",
      "slug": "<branch-slug>",
      "name": "<branch-name>",
      "city": "Almaty",
      "workingHours": "10:00-22:00",
      "bufferMinutes": 0
    }
  ],
  "rooms": [
    {
      "id": "<real-room-id>",
      "branchId": "<real-branch-id>",
      "name": "<room-name>"
    }
  ],
  "packages": [
    {
      "id": "<real-package-id>",
      "branchId": "<real-branch-id>",
      "name": "<package-name>",
      "priceFrom": 0,
      "priceLabel": "<catalog-label>",
      "guestCapacityLabel": "<catalog-capacity>"
    }
  ]
}
```

Only active branches, rooms, and packages are returned. `priceFrom` is a
catalog “from” value and is not an agreed booking price. The CRM must display
it as indicative and submit a manager-agreed positive integer price when
confirming.

`401` means the staff token is absent, expired, or revoked. `403` means the
role or branch scope is not allowed. `404 branch_not_found` means an explicitly
requested branch is not an active branch visible to the caller.

## Timeline

```http
GET /api/v1/admin/birthday-bookings/timeline?branchId=<real-branch-id>&date=2099-05-15
Authorization: Bearer <FastAPI staff access token>
```

Response `200`:

```json
{
  "branchId": "<real-branch-id>",
  "date": "2099-05-15",
  "timezone": "Asia/Almaty",
  "bufferMinutes": 0,
  "rooms": [{"id": "<real-room-id>", "name": "<room-name>"}],
  "reservations": [
    {
      "id": "<reservation-id>",
      "kind": "booking",
      "status": "confirmed",
      "roomId": "<real-room-id>",
      "startsAt": "2099-05-15T10:00:00+05:00",
      "endsAt": "2099-05-15T14:00:00+05:00",
      "occupiedEndsAt": "2099-05-15T14:00:00+05:00",
      "slotId": "<real-slot-id>",
      "packageName": "<package-name>",
      "priceKzt": 180000,
      "priceSource": "manager_agreed",
      "paidKzt": 10000,
      "paymentStatus": "prepaid",
      "note": null,
      "requestId": "<request-id>",
      "customerName": "<visible only to permitted client-data roles>",
      "customerPhone": "<visible only to permitted client-data roles>",
      "createdByAdminId": "<staff-admin-id>",
      "createdByName": "<staff-name>"
    }
  ]
}
```

New starts must be on a whole hour, and each booking lasts exactly four hours
within the branch's configured working hours. `bufferMinutes` is always `0`;
`occupiedEndsAt` equals `endsAt` and the PostgreSQL exclusion constraint uses
the half-open interval `[startsAt, endsAt)`. A booking may start exactly when
the previous booking in the same room ends. Rooms are independent. A released
reservation remains visible for history with `status: "released"` and no
longer occupies time. A manual block uses `kind: "block"` and `status:
"blocked"`.

When no rows are present, `reservations` is an empty array. A database or
catalog failure must return `503 availability_unavailable` from availability
routes; it must never be rendered as a free slot.

## Manual prepayment fact

```http
POST /api/v1/admin/birthday-requests/<request-id>/manual-payments
Authorization: Bearer <FastAPI staff access token>
Idempotency-Key: <or body field as used by the current schema>
Content-Type: application/json

{
  "amountKzt": 10000,
  "paymentKind": "initial_deposit",
  "method": "cash",
  "receivedAt": "2026-10-30T10:00:00Z",
  "idempotencyKey": "<unique-payment-key>"
}
```

The authenticated FastAPI `AdminUser` is the actor. The server records the
actor, source `manager_manual`, payment kind, method, received timestamp, request
hash, and audit event. `initial_deposit` must be exactly 10,000 KZT and can be
recorded once per request. `additional` records other amounts; it cannot satisfy
or replace the initial deposit. Text entered by a customer, unclassified old
facts, and legacy amount fields are not evidence of an initial deposit. Replaying
the same idempotency key returns the original fact; changing its payload returns
`409 idempotency_conflict`.

Future `receivedAt` values are rejected. If a request has a prior manual payment
with no classified kind, or a refund with no payment link, detail reports
`manualPaymentFactStatus: "unreconciled"`. The API blocks confirmation and a new
initial deposit until the existing facts are reviewed; old facts remain unknown.
Future `refundedAt` values are rejected as well.

`paymentStatus: "prepaid"` means a non-refunded 10,000 KZT initial-deposit fact
exists. Any refund against that fact, even a partial refund, makes confirmation
ineligible. Additional receipts do not restore eligibility.

## Confirmation and race behavior

```http
POST /api/v1/admin/birthday-bookings/confirm
Authorization: Bearer <FastAPI staff access token>
Content-Type: application/json

{
  "requestId": "<request-id>",
  "bookingDate": "2099-05-15",
  "roomId": "<real-room-id>",
  "slotId": "<real-slot-id>",
  "packageId": "<real-package-id>",
  "agreedPriceKzt": 180000,
  "idempotencyKey": "<unique-confirm-key>"
}
```

`agreedPriceKzt` is the manager-approved immutable price snapshot. The
catalog `priceFrom` is never copied into it automatically. Confirmation
requires a positive `manager_manual` payment fact, validates branch/package/
room ownership, and atomically creates the reservation. The PostgreSQL
exclusion constraint is authoritative under concurrent requests.

- `200`: confirmed reservation; the same idempotency key returns the saved
  response.
- `409 birthday_prepayment_required`: no qualifying positive manual fact.
- `409 time_conflict` or `slot_taken`: another confirmed booking/block owns
  the interval. The request remains available for manager rescheduling; a
  previously recorded payment fact and its audit are preserved. The API does
  not create a fake refund, delete the fact, or report success.
- `403 branch_access_denied`: the staff actor cannot operate that branch.
- `404`: request or catalog entity not found.

The CRM must show a conflict as an actionable exception: choose another
available room/time, then retry with a new confirm idempotency key, or follow
the separately approved refund process. A payment fact never confirms a
booking by itself.

## Release and read-after-write

```http
POST /api/v1/admin/birthday-reservations/<reservation-id>/release
POST /api/v1/admin/birthday-reservations/<reservation-id>/reschedule
```

Both operations require the same staff authorization, branch scope, and
idempotency rules. Release preserves reservation and audit history and frees
the interval. Reschedule uses the same PostgreSQL constraint and returns `409`
on overlap. After every successful mutation the CRM must re-fetch the timeline
and lead detail; it must not infer state from its preflight availability read.

## Bridge compatibility tests

The backend test suite covers the following bridge invariants in
`backend/app/tests/test_admin_staff_bridge.py`:

- assertion format and exact HMAC input;
- request-bound `staffId`, email, and request ID;
- service-token and assertion rejection;
- unknown, inactive, deactivated, and revoked staff;
- source-IP allowlist;
- short-lived access token with no refresh token;
- four concurrent token requests whose access tokens all remain usable;
- reissue does not revoke an in-flight bridge session.

Claude should run these tests unchanged against the bridge adapter and retain
the staff actor and correlation ID for every mutation.
