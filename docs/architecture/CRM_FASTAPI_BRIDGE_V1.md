# CRM → FastAPI staff bridge V1

The bridge has two independent protections:

1. `X-CRM-Service-Token` authenticates the CRM server process and is checked
   against `CRM_SERVICE_TOKEN` from a secret store.
2. `X-CRM-Staff-Assertion` binds the request to the staff actor authenticated
   by the CRM. It is signed with the separate `CRM_STAFF_ASSERTION_SECRET`.

FastAPI verifies both credentials, normalizes the signed email with
`lower().strip()`, checks it against the normalized body email, and finds an
active `AdminUser` by that email. Platform and FastAPI IDs may differ. The
signed `staffId` identifies the Platform actor; it is required but is not a
FastAPI lookup key. Only the FastAPI database role and branch are used for
the token/user projection and subsequent authorization. Role/branch claims
from CRM are ignored; an unknown, inactive, or invalid-role admin is refused.

## Assertion format

```text
v1.<base64url(payload without padding)>.<lowercase HMAC-SHA256>
```

Payload:

```json
{
  "staffId": "<Platform staff id>",
  "email": "staff@example.com",
  "requestId": "<same body requestId>",
  "issuedAt": 1793188800,
  "expiresAt": 1793188860
}
```

The payload is signed over the exact base64url segment. `expiresAt` is at most
60 seconds after `issuedAt` by default, with a five-second clock-skew allowance
for a future `issuedAt`. The assertion is request-bound; changing the email,
staff ID, or request ID without re-signing invalidates the signature. The
body email and request ID must match the signed claims. The service token and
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

## Recording birthday payments

`POST /api/v1/admin/birthday-requests/{id}/manual-payments` records only money
already received by a manager. The request requires `paymentKind` (`initial_deposit`
or `additional`); an initial deposit is exactly 10,000 KZT and only one can be
recorded per request. Additional payments remain separate facts and never satisfy
the initial-deposit requirement. Legacy payment facts keep a null kind and are not
reclassified from amounts or notes.

Future `receivedAt` values are rejected. If an existing manual payment has no
classified kind or a refund has no payment link, detail reports
`manualPaymentFactStatus: "unreconciled"`; confirmation and a new initial deposit
remain blocked until manual review. Existing facts stay unknown.

Confirmation requires the full 10,000 KZT initial-deposit fact to remain after
refunds. Any refund against it blocks confirmation even when other payments leave
the request with at least 10,000 KZT net. The lead detail returns
`netInitialDepositKzt` separately from the total net manual payment amount.

## Recording completed manual birthday refunds

`POST /api/v1/admin/birthday-requests/{id}/manual-refunds` uses the authenticated
FastAPI `AdminLeadAccess` actor. CRM access is limited to `super_admin` (owner)
and `sales_manager` (banquet manager); other FastAPI roles are denied.
The body requires `paymentFactId`, selecting the one manual receipt being refunded,
and accepts `amountKzt` (positive integer, at most 10,000,000), `method`
(`cash`, `card_terminal`, `bank_transfer`, `other_manual`), optional `refundedAt`,
required `reason` (trimmed, 1–300 characters), and `idempotencyKey` (8–128 characters).
Future `refundedAt` values are rejected.
Actor fields in the body are rejected. Omitted `refundedAt` uses server UTC;
retries must preserve the submitted payload, including omission of that field.

The endpoint records money already returned manually. It does not initiate a
transfer, release/cancel a reservation, or change lead status, and can record
refunds for closed/lost leads. A successful response (200) contains the immutable
fact's `id`, `requestId`, `amountKzt`, `method`, `refundedAt`, `recordedByAdminId`,
`reason`, `source`, `idempotencyKey`, and `createdAt`. Same actor/key/payload retries
return that fact. Changed payloads return 409 `idempotency_conflict`.
Cumulative refunds above the selected receipt return 409
`birthday_refund_exceeds_paid`; legacy mutable paid/deposit fields are not evidence.
Existing refunds without a receipt link remain unknown and block new refunds until
they are manually reconciled; confirmation is blocked for the same request while
such a refund remains unallocated.

A refund against an unclassified payment is rejected with 409
`birthday_payment_reconciliation_required` until a banquet manager classifies it.
A refund against an `initial_deposit` is rejected with 409
`birthday_booking_cancellation_required` if the request has any linked booking
reservation or a booking status (`booked`, `confirmed`, or legacy `paid`) and is
not cancelled, or if that reservation still occupies the room. Legacy `paid`
requests can be cancelled after manual review. Releasing their booking also
marks the request cancelled. While a booking is active, the manager must
cancel/release it before recording an already completed refund. A completed
booking can record an actually completed refund after its room is released.
Requests without a live reservation and without a `booked`, `confirmed`, or
legacy `paid` status can record an actually completed refund without
cancellation; this does not change request status. Refunds against additional
receipts follow the same cancellation gate and never change the booking
lifecycle. The database also enforces that each allocated refund refers to a
payment for the same birthday request.

`GET /api/v1/admin/leads/{id}/birthday` adds `bookingReservationState` (`none`,
`active`, or `released`) so CRM can apply the same deposit-refund gate as the API.
It also returns `manualRefundFacts` (the actual facts),
`manualRefundFactAmountKzt` (gross refunds), and `netManualPaymentAmountKzt`.
`manualPaymentFacts` include `paymentKind`, nullable for old unclassified facts;
refund facts include nullable `paymentFactId` for old unallocated refunds.
`manualPaymentFactAmountKzt` and `netManualPaymentAmountKzt` describe all manual
receipts. Confirmation uses `netInitialDepositKzt`. Booking timeline `paidKzt`
and `paymentStatus` describe only the remaining `initial_deposit`: additional
receipts do not count toward it. An unclassified payment or unallocated refund
sets `paymentStatus` to `unreconciled` and `paidKzt` to zero until manual review.

Migration `20261031_0063`, after `20261031_0062`, creates refund fact/audit tables
with restrictive foreign keys and PostgreSQL UPDATE/DELETE rejection triggers.
It copies explicit SELECT/INSERT grants from the payment fact/audit tables to
both new tables to preserve deployment-specific application roles; table owners and default
privileges retain PostgreSQL's normal behavior. Refund writes lock the
`birthday_requests` row before checking totals, serializing against other refunds,
manual payments, and confirmation. Migration deployment remains a separate step.

Migration `20261102_0065` adds nullable payment classification and refund-allocation
fields without backfilling historical records, plus a one-initial-deposit-per-request
index and a composite same-request refund foreign key. Migration `20261031_0064` adds immutable request audit events. The owner-only
`GET /api/v1/admin/birthday-bookings/audit` now includes request status,
structured loss-reason, and internal-note-change events with actor and branch.
Audit payloads exclude customer data and note text.
