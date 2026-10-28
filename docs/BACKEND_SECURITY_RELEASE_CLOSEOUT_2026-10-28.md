# Boom Bala backend security and release closeout

Date: 2026-10-28 (Asia/Almaty)

Decision: **BLOCKED for production cutover and a closed pilot**. The FastAPI
booking kernel is CI-green and independently proven against PostgreSQL. A real
staging deployment, production catalog reconciliation, and the Website → CRM →
Flutter E2E have not been performed and must not be represented as done.

## Evidence base

| Item | Result |
|---|---|
| BoomBalaApp `origin/main` | `7023740bc13e21c9bcad44f6406c6507ee04c0be` |
| boombala `origin/main` | `a615e0e4473fb16f16c192736a72cd81bbbb9d04` |
| PR #39 | merged at `499babed9a2e6a37bd37627a5997acff9ea073c9` |
| PR #40 | merged at `7023740bc13e21c9bcad44f6406c6507ee04c0be` |
| PR #40 CI run | `40696664209`: backend/admin/mobile PASS |
| Alembic head | `20261028_0061` |
| Migration chain | `0052 → 0053 → 0054 → 0055 → 0056 → 0057 → 0058 → 0059 → 0060 → 0061` |
| Local full backend suite | `531 passed, 2 skipped` on disposable PostgreSQL |
| Local payment/default suite | `97 passed, 1 skipped` |
| PostgreSQL booking proofs | `16 passed`; includes 10-way canonical race and 20-way interval race |

No VPS, production database, DNS, firewall, production secrets, or live
booking writer was changed. No real customer data was copied to a test
database.

## Changes now present on main

PR #39 supplies the authenticated WhatsApp lead contract, the redacted Excel
reconciliation dry-run tool, the signed CRM staff assertion bridge, and the
concurrent bridge-session fix. PR #40 adds immutable audit rows for manager-
recorded birthday payment facts:

- `backend/app/db/models/birthday_payment_audit.py`
- `backend/alembic/versions/20261028_0061_birthday_payment_audit.py`
- `backend/app/modules/birthday_bookings/service.py`
- `backend/app/tests/test_birthday_booking_endpoints.py`

The payment fact and its `payment.recorded` audit row are written in one
transaction. The audit stores the fact/request/branch/staff actor, action,
idempotency key, and a non-secret after snapshot. Replaying the same key is
idempotent and does not confirm a booking.

## Verified controls

### Booking and money provenance

- `POST /api/v1/admin/birthday-requests/{request_id}/manual-payments` requires
  a positive amount, approved manual method, staff actor, source,
  `receivedAt`, and idempotency key.
- `POST /api/v1/admin/birthday-bookings/confirm` requires an active positive
  `BirthdayPaymentFact` with `source=manager_manual` and an agreed final price;
  it does not use `package.price_from` as the final price.
- Pending leads do not occupy a room. Confirmation locks the request/catalog
  records and relies on the PostgreSQL exclusion constraint for the final race.
- `release` preserves history and frees the active interval; a later booking
  can reuse it. `reschedule`, manual block, timeline, and audit paths are
  covered by the interval proof.
- The direct database test inserted an overlapping reservation without the
  service and PostgreSQL rejected it. This is database integrity, not only a
  Python pre-check.

### Payments

- `ONLINE_PAYMENTS_ENABLED` defaults to `false`.
- The gate is applied to ticket quote/init, FreedomPay, Kaspi, and pass
  quote/init paths in `backend/app/modules/mobile_payments/router.py` and
  `backend/app/modules/passes/router.py`, with service-level checks as defense
  in depth.
- New payment creation is denied with `online_payments_disabled`; callbacks,
  reconciliation, historical payment rows, issued tickets, visits, and
  refunds/callback handling remain in the code path.
- Payment negative tests and callback/replay tests passed. No real provider was
  called by these tests.

### Authentication and service boundaries

- `MobileUser` remains the parent identity; no permanent `WebUser` was added.
- Dev login is mounted only for development/test. Runtime validation rejects
  `DEV_LOGIN_ENABLED=true` outside those environments, and `OTP_MOCK_MODE=true`
  is rejected in staging/production.
- The CRM bridge requires both `X-CRM-Service-Token` and a separate signed
  `X-CRM-Staff-Assertion`. The assertion binds `staffId`, database email,
  request ID, issue time, expiry, and HMAC; the role and branch scope come from
  FastAPI's `AdminUser`, never from CRM input.
- Bridge tokens are short-lived, non-refreshable responses. A partial unique
  index and active-session reuse prevent issuance from revoking concurrent
  requests for the same staff actor.
- Inactive/revoked staff, missing credentials, wrong source IP, changed email,
  changed request ID, expired assertions, and invalid signatures are rejected.

### WhatsApp contract

The implemented contract is documented in
`docs/architecture/WHATSAPP_BACKEND_CONTRACT_V1.md`:

- `POST /api/v1/partner/whatsapp/leads/birthday`
- `X-WhatsApp-Service-Token`, source-IP allowlist, constant-time comparison,
  Redis-backed rate limit, `source=whatsapp`, and
  `conversationId/sourceConversationId` provenance.
- The bot can read branches, packages, and public availability and can create
  an idempotent lead. It cannot confirm a booking, record a manual payment,
  release a reservation, or initialize online payments.
- No Meta credential or live WhatsApp delivery was tested.

### Excel importer

`backend/scripts/prepare_birthday_excel_import.py` is dry-run by default and
redacts names/phones in its report. It validates headers, date/time parsing,
branch/room mappings, duration, duplicates, overlaps, and unknown payment
classification. No real XLSX was available in the workspace; the synthetic
fixture passed. There is no write/import mode in this change, so no fake
payment facts can be created by the tool.

## Security findings

### BLOCKER

1. No real staging deployment or restore drill has been run. The VPS,
   PostgreSQL, Redis, Caddy/HTTPS, backup destination, firewall, health checks,
   logs, and rollback path remain unverified.
2. No production catalog reconciliation exists for branch, package, room, slot,
   price, legacy lead, contact, consent, and payment IDs. Do not enable a live
   FastAPI booking writer until this is signed off.
3. No contracted Kazakhstan SMS provider, credentials, or end-to-end delivery
   proof exists. Production OTP must remain non-mock and fail-closed.
4. The cross-system Website → FastAPI lead → existing CRM → manual payment →
   confirmation → website status → Flutter status has not been exercised on
   staging. No production cutover is approved.

### HIGH

1. The existing `boombala` Platform still contains the legacy booking writer in
   `platform/src/core/bookings.ts`. The FastAPI booking mutation paths must not
   be enabled while that writer can accept the same live operations.
2. The Next.js-to-FastAPI adapter and assertion contract are documented and
   server-side guarded, but the current `boombala` main has not been proven to
   generate a valid per-staff assertion against real linked `AdminUser` IDs.
3. Vercel production auto-deploy behavior for a `main` merge was not
   independently verified. The boombala dependency remediation PR remains
   separate until the owner verifies promotion policy.

### MEDIUM

1. `ONLINE_PAYMENTS_ENABLED`, `BIRTHDAY_BOOKING_ENABLED`, and
   `DEV_LOGIN_ENABLED` are environment-controlled. Their code defaults are
   fail-closed, but staging/prod runbooks must assert their values and reject
   drift before every release.
2. Provider credentials are intentionally absent from this workspace. A
   staging environment with payments disabled must not use placeholder provider
   values or mock mode.
3. A full browser/mobile contract test and real backup restore remain external
   to this repository because Claude owns the frontend and the VPS is out of
   scope.

### LOW

The local full suite emits two psycopg `ResourceWarning` messages at process
shutdown after passing. This does not change the CI result, but should be
cleaned up in a maintenance change if it reproduces in the release runner.

## Exact contract for Claude

Use these backend paths and semantics without inventing a parallel writer:

- Catalog: `GET /api/v1/mobile/branches`,
  `GET /api/v1/mobile/birthday-packages?branch_id=<id>`.
- Calendar: `GET /api/v1/public/availability?branchId=<id>&date=YYYY-MM-DD`
  or `month=YYYY-MM`; `503 availability_unavailable` means unavailable, never
  free.
- WhatsApp lead: the authenticated contract above; the same lead is visible in
  the staff inbox and has no automatic phone-only MobileUser link.
- Staff actor bridge: first call
  `POST /api/v1/admin/auth/service/staff-access-token` with the service token
  and the signed assertion documented in
  `docs/architecture/CRM_FASTAPI_BRIDGE_V1.md`; use the returned short-lived
  bearer only server-to-server. Never send the CRM service token or assertion
  to a browser or Flutter.
- Staff writes: manual payment → confirm/release/reschedule; every mutation
  carries the staff bearer, branch scope, and idempotency key. `409` is a
  booking conflict, `401/403` is auth/scope failure, and `503` is disabled or
  unavailable infrastructure.
- Mobile reads: `GET /api/v1/mobile/me/bookings` after verified MobileUser
  authentication. Phone-only matching must not link legacy contacts.
- Payments: keep payment CTA/init hidden and expect
  `online_payments_disabled` for direct attempts. Do not replace the existing
  callback/reconciliation paths.

## Release gates still required

1. Owner supplies a synthetic staging catalog and confirms branch/package/
   room/slot mappings.
2. Claude supplies/validates the real per-staff assertion generation from the
   Next.js session, with one linked FastAPI `AdminUser` per staff actor and
   branch scope.
3. Owner provides isolated VPS staging access, separate DB/role, Redis,
   Caddy/DNS/firewall approvals, backup destination, and a restore target.
4. Owner selects an SMS provider and supplies credentials through a secret
   store; then run two-device OTP E2E. No dev-login substitute.
5. Run the complete synthetic staging E2E and backup restore drill, then obtain
   explicit approval for a single-writer production cutover.

No production deployment, migration, DNS change, secret change, payment
enablement, or booking-writer switch was performed by this closeout.
