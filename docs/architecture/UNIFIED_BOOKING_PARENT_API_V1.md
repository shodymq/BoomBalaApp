# Unified booking parent API v1

This document describes the additive FastAPI read contract for parents. It is
stacked on the canonical booking writer and is disabled together with the
booking mutation gate until catalog mapping and production cutover are
approved.

## Parent read endpoint

`GET /api/v1/mobile/me/bookings`

Authentication is the existing `MobileUser` bearer session. The server filters
by the authenticated `MobileUser.id` through `birthday_requests.mobile_user_id`
and never joins a request by phone number. A parent receives only their own
reservations; manual blocks and pending leads are excluded.

```json
{
  "items": [
    {
      "bookingId": "<fastapi-reservation-id>",
      "status": "confirmed",
      "branch": {"id": "<fastapi-branch-id>", "name": "<branch name>"},
      "bookingDate": "2099-05-15",
      "slot": {
        "id": "<fastapi-slot-id>",
        "code": "<catalog slot code>",
        "startsAt": "10:00:00",
        "endsAt": "14:00:00"
      },
      "room": {"id": "<fastapi-room-id>", "name": "<room name>"},
      "package": {"id": "<fastapi-package-id>", "name": "<package name>"},
      "agreedPriceKzt": 180000,
      "confirmedDepositAmountKzt": 20000,
      "balanceDueKzt": 160000,
      "updatedAt": "2099-01-01T10:00:00Z"
    }
  ],
  "total": 1
}
```

The price is the immutable `manager_agreed` reservation snapshot. A released
reservation remains in history with `status: "cancelled"`; it is not deleted.
The outstanding balance is `max(agreedPriceKzt - net manual receipts, 0)`.

## Manager-recorded prepayment fact

`POST /api/v1/admin/birthday-requests/{request_id}/manual-payments`

This endpoint uses the existing admin session. It is available only to
`super_admin` (owner) and `sales_manager` (banquet manager), and is subject to
`BIRTHDAY_BOOKING_ENABLED`. It accepts only manual evidence:

```json
{
  "amountKzt": 10000,
  "paymentKind": "initial_deposit",
  "method": "cash",
  "receivedAt": "2026-10-30T10:00:00Z",
  "idempotencyKey": "<unique-retry-key>",
  "note": "cash receipt 123"
}
```

The response includes the fact ID, request ID, amount, payment kind, method,
received time, recording admin ID, `source: "manager_manual"`, idempotency key
and creation time. An `initial_deposit` must be exactly 10,000 KZT and can be
recorded once per request. `additional` records separate money received and does
not qualify a booking. Facts are append-only in PostgreSQL. Repeating the same
key and payload returns the same fact; reusing it with another payload returns
`409 idempotency_conflict`.

Recording a fact does not confirm a booking, occupy a slot, change lead status,
or prove an online provider payment. Reversals require a future compensating
fact; direct update/delete is rejected by the database trigger. Refunds must name
one payment fact. A refund against the initial deposit blocks confirmation even
if other receipts remain. Old payment kinds and refund links stay unknown.
Future payment receipt and refund timestamps are rejected. Unclassified payment
facts and refunds without a payment link leave the request unreconciled and block
confirmation and another initial deposit until manager review.

## Cutover boundary

The current Next.js Platform CRM still writes `bb.slot_reservations` through
`platform/src/core/bookings.ts`, while FastAPI writes
`birthday_slot_reservations`. No site/CRM runtime adapter is enabled by this
change. Before production use, catalog IDs, lead ownership, payment history,
and the single-writer cutover must be reconciled and approved.
