# Mobile requests to the working CRM: delivery contract

Status 2026-12-06. FastAPI side (sender) is implemented in PR #55. The receiver in the Platform CRM is owned by Jarvis/Codex and is **not built yet**. Nothing was run against production.

## Problem
A request sent from the store build used to land only in the FastAPI database (`birthday_requests`, `contact_leads`) and nobody was told. Manual checking of a second inbox is not an acceptable process.

## Design (push, no second booking writer)
FastAPI stores the lead and, **in the same database transaction**, a row in `lead_delivery_outbox`. A dispatcher (`python -m scripts.dispatch_lead_outbox --once`, systemd timer or loop) POSTs a signed event to the CRM. The CRM creates or updates its own lead and alerts managers. FastAPI never writes to the CRM database and never creates a booking or a payment fact.

Guarantees: a stored lead always has an outbox row (no lost lead); at-least-once delivery with exponential backoff (30 s, 2 min, 10 min, 30 min, 1 h, 2 h, then every 2 h) up to `CRM_LEAD_DELIVERY_MAX_ATTEMPTS` (12), then status `dead` for operator attention; one outbox row per `(event, leadType, leadId)`; an idempotent app retry (same `idempotencyKey`) creates no second lead and no second row.

## Request the CRM must accept
`POST {CRM_LEAD_WEBHOOK_URL}` (e.g. `/api/inbound/mobile-leads`), JSON body, headers:
- `Idempotency-Key: <event>:<leadType>:<leadId>` - dedup key; reply **2xx or 409** if already stored.
- `X-BoomBala-Timestamp: <unix seconds>` - reject if older than 5 minutes.
- `X-BoomBala-Signature: v1=<hex>` where hex = HMAC-SHA256(secret, `timestamp + "." + raw body`). Shared secret >= 32 chars, `CRM_LEAD_WEBHOOK_SECRET`. Compare in constant time, verify before parsing.

Reply codes the sender understands: 2xx/409 delivered; 408/429/5xx/network error retry; any other 4xx (e.g. 400, 401) marks the row `dead` immediately, so the CRM must use 5xx for its own temporary failures.

### `created` (leadType `birthday`)
`{event, leadType, leadId, source:"mobile_app", customerName, phone, branchId, preferredDate?, guestCount?, comment?, packageName?, childName?, childBirthDate?, consentVersion?}`
### `created` (leadType `contact`)
`{event, leadType, leadId, source:"mobile_app", customerName, phone, email?, message?}`
### `redacted`
`{event:"redacted", leadType, leadId}` - sent when the parent deletes the account (see lifecycle).

## CRM responsibilities (Jarvis/Codex)
1. Upsert by `leadId` + source `mobile_app` (never create twice), status `new`, into the existing lead inbox.
2. Alert managers of the branch (`branchId` is the FastAPI branch id; the mapping to the CRM branch is a CRM decision).
3. On `redacted`: replace name, phone, comment/message, email, child name and birth date with `[deleted]`/null, keep the non-personal record for statistics and audit. Do not recreate the lead if `created` arrives after `redacted` for the same `leadId`.
4. Acknowledge only after the record is committed.

## Personal data lifecycle
The CRM copy is personal data of a parent and a child. Retention in the CRM follows the CRM's policy once a manager has processed the lead; account deletion in the app must trigger `redacted`. `enqueue_redaction(db, lead_type=..., lead_id=...)` in `app/modules/leads/outbox.py` is the hook for the account-deletion flow of PR #53 (call in the deletion transaction for every birthday and contact lead of the user). On the integration branch (#53 + #55) account deletion calls it for every birthday and contact lead and also nulls name, phone, email, comment and child fields in the not-yet-delivered outbox copies. Covered by `test_mobile_account_deletion`.

## Configuration (not set anywhere; owner/DevOps)
`CRM_LEAD_WEBHOOK_URL`, `CRM_LEAD_WEBHOOK_SECRET`, optional `CRM_LEAD_WEBHOOK_TIMEOUT_SECONDS` (10), `CRM_LEAD_DELIVERY_MAX_ATTEMPTS` (12). Unset URL or short secret: rows stay `pending`, nothing is sent. Monitor rows with status `dead` or `pending` older than 15 minutes.

## Until the CRM receiver exists
Requests accumulate in the outbox and stay visible in the FastAPI admin lead inbox (`GET /api/v1/admin/leads`). Do not publish the request form to the stores before the receiver is live on staging and a test request reaches a manager; otherwise hide the form and keep call/WhatsApp only.

## Not verified
Receiver, manager alert channel, branch id mapping, and the dispatcher against a real endpoint (tests use an injected sender).
