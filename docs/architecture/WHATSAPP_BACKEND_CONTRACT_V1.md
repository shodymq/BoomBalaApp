# WhatsApp backend contract V1

Status: backend contract implemented behind service authentication. This is a
lead/intake and read-only catalog contract; the bot cannot confirm bookings,
record manual payment facts, release reservations, or initialize online
payments.

## Service authentication

Every WhatsApp write uses:

```text
X-WhatsApp-Service-Token: <dedicated secret, >= 32 characters>
```

The token is stored only in the WhatsApp server environment as
`WHATSAPP_SERVICE_TOKEN`. It is not the CRM token and is never returned or
logged. FastAPI also checks `WHATSAPP_ALLOWED_IPS`; in staging/production a
missing token, missing Redis rate limiter, or disallowed source fails closed.

The request correlation ID is the normal `X-Request-ID` header. The business
conversation correlation is the body field `conversationId`, which is stored
as `birthday_requests.source_conversation_id` and exposed to staff in the
birthday lead detail response as `sourceConversationId`.

## Read-only catalog and availability

Use the same public endpoints as the website and Flutter:

```http
GET /api/v1/mobile/branches
GET /api/v1/mobile/birthday-packages?branch_id=<branch-id>
GET /api/v1/public/availability?branchId=<branch-id>&date=YYYY-MM-DD
GET /api/v1/public/availability?branchId=<branch-id>&month=YYYY-MM
```

The availability response is the canonical normalized FastAPI shape:

```json
{
  "branchId": "<branch-id>",
  "date": "YYYY-MM-DD",
  "month": null,
  "rooms": [{"id": "<room-id>", "name": "<room-name>"}],
  "slots": [{"id": "<slot-id>", "code": "<code>", "startsAt": "10:00", "endsAt": "14:00"}],
  "availability": [{"date": "YYYY-MM-DD", "roomId": "<room-id>", "slotId": "<slot-id>", "status": "free"}],
  "packages": [{"id": "<package-id>", "name": "<name>", "priceKzt": null, "priceSource": null}]
}
```

`priceKzt: null` means no resolved price rule exists; the bot must not invent
or calculate a price. A database failure returns `503 availability_unavailable`
and must not be presented as free time.

## Lead intake

```http
POST /api/v1/partner/whatsapp/leads/birthday
X-WhatsApp-Service-Token: <secret>
X-Request-ID: <request-correlation-id>
Content-Type: application/json
Idempotency-Key: <optional; use the body field for the current API>
```

Request:

```json
{
  "name": "<parent name>",
  "phone": "+7XXXXXXXXXX",
  "branchId": "<branch-id>",
  "preferredDate": "YYYY-MM-DD",
  "roomId": "<room-id or null>",
  "slotId": "<slot-id or null>",
  "guestCount": 12,
  "comment": "<conversation summary>",
  "packageId": "<package-id or null>",
  "idempotencyKey": "<stable-key, 8-128 chars>",
  "source": "whatsapp",
  "conversationId": "<bot conversation id>",
  "sourcePage": null,
  "sourceReferrer": null,
  "utmSource": "whatsapp",
  "utmMedium": null,
  "utmCampaign": null,
  "consent": false,
  "consentDocumentKind": null,
  "consentDocumentVersion": null,
  "consentMethod": null
}
```

The server validates branch/package ownership and dates. The response is the
same lead response used by the existing lead API:

```json
{
  "requestId": "<fastapi-request-id>",
  "submittedAt": "2026-10-28T12:00:00Z",
  "nextStep": "Менеджер свяжется с вами для подтверждения деталей"
}
```

The same anonymous `idempotencyKey` returns the same `requestId`; it does not
create a second CRM row. Do not retry with a different key after an unknown
timeout until the original key has been read/reconciled.

## CRM handoff and prohibited operations

The created lead is visible through the existing staff API:

```http
GET /api/v1/admin/leads?branchId=<branch-id>
GET /api/v1/admin/leads/<request-id>/birthday
```

The bot may provide a manager handoff link containing the `requestId` and
`sourceConversationId`. It must not call these write endpoints:

```text
POST /api/v1/admin/birthday-bookings/confirm
POST /api/v1/admin/birthday-requests/<id>/manual-payments
POST /api/v1/admin/birthday-reservations/<id>/release
POST /api/v1/public/payments/*
POST /api/v1/mobile/payments/*
```

Only an authenticated staff actor with branch scope may record a manual
payment fact or confirm/release a booking. A WhatsApp phone number is not an
identity proof and is never used to attach the lead to a `MobileUser`.

## Error contract

Errors use the common envelope:

```json
{
  "error": {
    "code": "branch_not_found",
    "message": "Selected branch was not found.",
    "details": []
  }
}
```

Expected statuses: `401 whatsapp_service_invalid`, `403
whatsapp_source_forbidden`, `404 branch_not_found/package_not_found`, `409`
for an idempotency conflict, `422 validation_error` or catalog mismatch, `429
whatsapp_rate_limited`, and `503 whatsapp_service_unavailable` or
`rate_limit_unavailable`.
