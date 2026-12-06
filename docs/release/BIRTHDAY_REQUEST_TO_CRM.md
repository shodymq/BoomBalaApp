# Mobile requests to the working CRM: delivery contract

Status 2026-12-06. FastAPI side (sender) is implemented in PR #55. The receiver in the Platform CRM is owned by Jarvis/Codex and is **not built yet**. Nothing was run against production.

## Problem
A request sent from the store build used to land only in the FastAPI database (`birthday_requests`, `contact_leads`) and nobody was told. Manual checking of a second inbox is not an acceptable process.

## Design (push, no second booking writer)
FastAPI stores the lead and, **in the same database transaction**, a row in `lead_delivery_outbox`. A dispatcher (`python -m scripts.dispatch_lead_outbox --once`, systemd timer `boom-bala-lead-outbox.timer`) POSTs a signed event to the CRM. The CRM creates or updates its own lead and alerts managers. FastAPI never writes to the CRM database and never creates a booking or a payment fact.

Delivery properties:
- **Lease claim.** A row is claimed with an atomic compare-and-set lease (`locked_until`, timeout + 60 s) before sending, so concurrent dispatchers never send one row at once (proved with 4 threads on real PostgreSQL: 40 rows, 40 sends). The systemd timer is still a single oneshot per minute.
- **Crash after the CRM accepted, before our commit:** the lease expires and the row is re-sent with the same `Idempotency-Key`; the CRM must answer "duplicate" (below). Covered by a test.
- **Lease expiring during a slow HTTP request:** a second worker may take the row and send the same key (safe by the contract). The first worker's delivery result is always recorded, but its failure result is ignored once it no longer owns the lease, so it cannot undo or reschedule the other worker's outcome (three tests).
- **Retries:** exponential backoff (30 s, 2 min, 10 min, 30 min, 1 h, 2 h). Transient failures never end in `dead` (see the table).
- **Timestamp** is taken immediately before each send. Batch: 20 rows, 45 s budget, 10 s per request. HTTPS is required in staging/production. Redirects are never followed (a 3xx marks the row `dead`).

## Request the CRM must accept
`POST {CRM_LEAD_WEBHOOK_URL}`, JSON body, headers:
- `Idempotency-Key: <event>:<leadType>:<leadId>`
- `X-BoomBala-Timestamp: <unix seconds>` - reject if older than 5 minutes.
- `X-BoomBala-Signature: v1=<hex>`, hex = HMAC-SHA256(secret, `timestamp + "." + raw body`), secret >= 32 chars. Verify in constant time before parsing.

Responses the sender understands:
| Response | Meaning for the sender |
|---|---|
| 2xx | delivered |
| **409 with JSON body `{"status":"duplicate","idempotencyKey":"<same key>"}`** | delivered: the CRM confirms it already durably stored this exact event (including a tombstoned lead) |
| 400, 404, 405, 410, 413, 414, 415, 422, any 3xx | permanent rejection of this request: row `dead`, operator action (`--requeue-dead`) |
| **everything else**: 401, 403, 408, 425, 429, 5xx, any other 409, network error, timeout | transient: retry forever with backoff (30 s up to 2 h; `Retry-After` honored up to 6 h). **A lead is never dropped because the CRM was unavailable or rate limiting.** After `CRM_LEAD_DELIVERY_MAX_ATTEMPTS` (12) attempts the row is reported as `stuck` by the health check (exit 2) but keeps retrying |

A plain 409 is **not** success and not fatal: it is retried. Use 5xx/429 for temporary CRM failures and 422 only for a genuinely invalid event.

### `created` (leadType `birthday`)
`{event, leadType, leadId, source:"mobile_app", customerName, phone, branchId, preferredDate?, guestCount?, comment?, packageName?, consentVersion?}`
Child name and date of birth are deliberately **not** sent: a manager asks on the call. Add them only with a proven business need and a legal basis.
### `created` (leadType `contact`)
`{event, leadType, leadId, source:"mobile_app", customerName, phone, email?, message?}`
### `redacted` (tombstone)
`{event:"redacted", leadType, leadId}`

## Receiver requirements (all mandatory; sender-side ordering alone is not sufficient)
1. **Verify before parsing:** signature over `timestamp + "." + raw body`, timestamp within 5 minutes, constant-time compare. Never log the body.
2. **Payload identity verification:** the `Idempotency-Key` header must equal `<event>:<leadType>:<leadId>` derived from the verified body; otherwise reject with 422 (sender marks it dead; this is a bug, not a transient case). `leadType` is `birthday` or `contact`, `source` is `mobile_app`.
3. **Atomic and durable:** acknowledge (2xx) only after the record (or tombstone) is committed. Persist processed idempotency keys durably; a repeat of a stored key answers 2xx or the confirmed-duplicate 409.
4. **Durable terminal tombstone:** `redacted` writes a tombstone keyed by `(leadType, leadId)` that **never expires** and survives restores. It replaces name, phone, email, comment/message in any existing record with `[deleted]`/null and keeps the non-personal record. A `redacted` for a lead the CRM never saw still writes the tombstone.
5. **Reject delayed `created` after redaction:** any `created` (late, replayed, reordered, after a restore, or sent by a worker whose lease expired) for a tombstoned lead creates or restores nothing. Answer `409 {"status":"duplicate","idempotencyKey":<key>}` or 2xx with `{"status":"tombstoned"}`, never 4xx/5xx (it must not retry or alert).
6. **Upsert by `(leadType, leadId)`**, status `new`, into the existing lead inbox; alert the branch managers (`branchId` mapping is the CRM's); the alert carries no personal data, the manager opens the card after staff authentication.
7. No second booking writer: the CRM never confirms a booking from this event; confirmation stays with the canonical booking process.
8. Optional simplification to decide with the owner: send **notification-only** events (no name/phone/comment; the manager opens the lead through the existing authenticated bridge). That removes the CRM-side personal-data copy and most of the redaction surface. Not implemented; it is a behavior change for Jarvis and the owner to approve.

## Dispatcher ordering and the deletion race
- A `created` row for a lead that has a `redacted` row is never sent (marked `suppressed`).
- Account deletion scrubs the queued `created` copy and cancels it, then queues `redacted`.
- If a `created` send is already in flight when the account is deleted, that send may carry the old data; `redacted` is held back until that attempt finishes and is sent after it, so the CRM always ends in the tombstone state. Covered by a test that deletes the account during the send.

## Operations
- `python -m scripts.dispatch_lead_outbox --check-config` (exit 3 and the reason while URL/secret are unset or the URL is not https in staging/production), `--status` (JSON: pending, retrying, stuck, dead, max attempts, oldest pending age; exit 2 when any row is dead or stuck or the oldest pending is older than 15 minutes), `--requeue-dead [--lead-id ID]` (safe to repeat: the CRM dedups and tombstoned leads stay suppressed).
- `deploy/systemd/boom-bala-lead-outbox.{service,timer}` (every minute, hardened, skipped if the env file is absent, exits 0 while disabled) and `boom-bala-lead-outbox-health.{service,timer}` (every 5 minutes; a failed unit means attention).

## Configuration (not set anywhere; owner/DevOps)
`CRM_LEAD_WEBHOOK_URL` (https), `CRM_LEAD_WEBHOOK_SECRET` (32+ chars, shared with the CRM), optional `CRM_LEAD_WEBHOOK_TIMEOUT_SECONDS` (10), `CRM_LEAD_DELIVERY_MAX_ATTEMPTS` (12, only the `stuck` alert threshold).

## Rate limiting of the public forms
Creation: 20 per hour per signed-in parent, or per client IP when anonymous. Idempotent replays of a stored request do not use that quota but have their own bucket (120 per hour). Trusted-proxy handling: `X-Forwarded-For` is used only when the immediate peer is in `TRUSTED_PROXY_CIDRS` (rightmost untrusted address). Redis unavailable in staging/production: 503, never unlimited. Proved with 50 concurrent calls on a real Redis (exactly 20 allowed).

## Personal data lifecycle
The CRM copy is personal data of a parent and a child. Retention in the CRM follows the CRM's policy once a manager has processed the lead; account deletion in the app must trigger `redacted`. `enqueue_redaction(db, lead_type=..., lead_id=...)` in `app/modules/leads/outbox.py` is the hook for the account-deletion flow of PR #53 (call in the deletion transaction for every birthday and contact lead of the user). In this integration PR (#56) account deletion calls it for every birthday and contact lead and also scrubs and cancels not-yet-delivered outbox copies. Covered by `test_mobile_account_deletion`.

## Configuration (not set anywhere; owner/DevOps)
`CRM_LEAD_WEBHOOK_URL`, `CRM_LEAD_WEBHOOK_SECRET`, optional `CRM_LEAD_WEBHOOK_TIMEOUT_SECONDS` (10), `CRM_LEAD_DELIVERY_MAX_ATTEMPTS` (12, only the `stuck` alert threshold). Unset URL or short secret: rows stay `pending`, nothing is sent. Monitor rows with status `dead` or `pending` older than 15 minutes.

## Until the CRM receiver exists
Requests accumulate in the outbox (they are also visible in the FastAPI admin lead inbox). Do not publish the request form to the stores before the receiver is live on staging and a test request reaches a manager; otherwise ship with call/WhatsApp only.

## Not verified
The receiver, the manager alert channel, the branch id mapping, and the dispatcher against a real HTTPS endpoint (tests inject a sender). Whether any environment applied an earlier outbox migration `20261206_0062` from PR #55: that revision exists only on the #55 branch, never on `main`; DevOps must confirm `alembic_version` and that no table `lead_delivery_outbox` exists before applying `20261206_0064`.
