# Boom Bala unified-platform release audit — 2026-10-28

**Decision: BLOCKED for a closed pilot and production cutover.** The codebase has a
tested FastAPI booking kernel, server-side payment creation gates, a fail-closed
CRM adapter foundation, and a website lead adapter. A real staging deployment and
the cross-system Website → CRM → Flutter proof have not been performed. Production
was not changed.

## Evidence base

| Repository | Remote examined | Current remote `main` |
|---|---|---|
| `shodymq/BoomBalaApp` | `https://github.com/shodymq/BoomBalaApp` | `4b2ebdb26ba2c25d5dad15ebef7f6350a4a5f51b` |
| `shodymq/boombala` | `https://github.com/shodymq/boombala` | `a615e0e4473fb16f16c192736a72cd81bbbb9d04` |

The BoomBalaApp SHA includes the autonomous remediation PR #29 and the audit/runbook
PR #30. The code under review before the documentation merge was `59e2951`.
The boombala
remote `main` remains the pre-dependency-remediation SHA; PR #42 is intentionally
open because Vercel production auto-deploy policy could not be independently
verified with the connected account.

No production VPS, DNS, live database, firewall, secrets, or live booking writer
was modified. No real customer data was copied into a test environment.

## Merged and open changes

Already merged and present in the current remote mains:

- BoomBalaApp PR #21 — Backend V1 integration foundation.
- BoomBalaApp PR #23 — local developer login, server-disabled outside development/test.
- BoomBalaApp PR #24 — parent booking reads and manual payment facts.
- BoomBalaApp PR #26 — PostgreSQL/CI proof.
- BoomBalaApp PR #27 — website lead provenance.
- BoomBalaApp PR #28 — prepayment required before new booking confirmation; merge SHA `62de1f3`.
- boombala PR #32 — FastAPI site client foundation.
- boombala PR #38 — read-only reconciliation/mapping.
- boombala PR #39 — website lead adapter, OFF by default.
- boombala PR #40 — CRM cutover contract.
- boombala PR #41 — fail-closed CRM FastAPI adapter foundation; merge SHA `a615e0e`.

Merged during this cycle:

- [BoomBalaApp PR #29](https://github.com/shodymq/BoomBalaApp/pull/29), merge SHA
  `59e29514769fce6558c868592c8399acf39902a9`. It requires a positive
  `BirthdayPaymentFact.source = manager_manual` for a new confirmation and uses
  the shared Asia/Almaty business date for birthday lead and booking validation.

Still open:

- [boombala PR #42](https://github.com/shodymq/boombala/pull/42), dependency
  security remediation. Local `npm audit` is clean on its branch, but the PR is
  not merged because the Vercel team account returned 403 for production project
  policy inspection. Do not merge it until the owner verifies that a `main` merge
  cannot promote production.
- boombala PRs #31 and #33–#37 remain stacked/legacy or contract-only work. They
  are not a safe production cutover: they do not provide the missing per-staff
  FastAPI identity bridge, and some modify the legacy Platform writer.
- BoomBalaApp PRs #10–#20 and #22 are stale/stacked mobile or contract branches;
  they were not bulk-merged because that would risk duplicate or obsolete
  changes while Claude owns the Flutter recovery.

## What is confirmed by code

### Payments

- New payment creation is server-gated by `online_payments_enabled=False` in
  `backend/app/core/config/settings.py` and the payment gate in
  `backend/app/modules/mobile_payments/gate.py`.
- Ticket checkout/init, pass purchase/init, FreedomPay and Kaspi creation routes
  use the gate; callbacks/reconciliation and historical records remain present.
- The CI negative payment proof and backend tests cover denied new creation and
  preserved historical callback handling. This is not a production payment
  cutover.

### Booking and money provenance

- `backend/app/modules/birthday_bookings/service.py` checks a positive,
  `manager_manual` payment fact before a new confirmation, validates the final
  agreed price, and snapshots it.
- `backend/app/modules/birthday_bookings/router.py` records manual facts with
  actor, source, method, received timestamp, idempotency, and audit data.
- The reservation uniqueness constraint and PostgreSQL proof protect one
  room/date/slot occupancy. Pending leads do not occupy a slot. Release preserves
  history and permits a later booking.
- A manual payment fact is staff evidence of money received; it is not a provider
  webhook or proof of an online transaction.

### Identity and fail-closed boundaries

- `MobileUser` remains the parent identity. No permanent `WebUser` was added.
- Dev login is mounted only for development/test in
  `backend/app/api/router.py`; `DEV_LOGIN_ENABLED=true` is rejected for staging
  and production by `backend/app/core/config/validation.py`.
- `OTP_MOCK_MODE=true` is rejected outside development/test. There is no real
  Kazakhstan SMS provider adapter or credential proof, so production phone OTP
  remains blocked.
- `MobileChild`, mobile sessions, refresh rotation, revocation, owner isolation,
  and non-phone-only matching are covered by the existing backend tests.

### Website and CRM

- `boombala/src/app/api/lead/route.ts` has an OFF-by-default unified lead path,
  explicit provenance, idempotency, and no legacy fallback after a unified write
  is selected.
- `boombala/platform/src/server/fastapi-crm.ts` uses server-side HTTPS requests,
  short timeouts, correlation IDs, a caller-supplied short-lived staff bearer,
  read-after-write, and no fallback to the legacy writer when enabled.
- `platform/src/app/(admin)/requests/actions.ts` and
  `platform/src/app/(admin)/bookings/actions.ts` fail closed when the CRM flag is
  enabled without a per-staff FastAPI actor token.
- This is an adapter foundation, not a proven runtime cutover. The Next.js staff
  session in `boombala/platform/src/server/dal.ts` is not yet safely mapped to a
  native FastAPI admin session in
  `BoomBalaApp/backend/app/modules/admin_auth/dependencies.py`.

## N01–N19 status

| Milestone | Status | Evidence / remaining gate |
|---|---|---|
| N01 | PARTIAL | Backup code/runbook exists; VPS copy and restore drill are not verified. |
| N02 | PARTIAL | SSH ownership was reported by the owner; no live access audit was performed. |
| N03 | PARTIAL | 8 GB RAM was reported by the owner; live metrics were not checked. |
| N04 | BLOCKED | Production VPS/nginx/PostgreSQL/backup/placement audit was not authorized or available in this cycle. |
| N05 | DONE for current backend baseline | Required backend/admin/mobile CI jobs are green for PR #29; boombala has Vercel preview checks, not a repository CI equivalent. |
| N06 | BLOCKED | No isolated VPS staging was deployed; package/runbook is prepared. |
| N07 | PARTIAL | FastAPI target and Next.js CRM ownership are documented; staff auth bridge and final entity mapping are missing. |
| N08 | BLOCKED | No contracted Kazakhstan SMS provider, credentials, or E2E delivery proof. |
| N09 | DONE in code / not released | New payment creation is server-denied; no production switch was performed. |
| N10 | BLOCKED | Real branch/package/room/slot catalog IDs and price rules are not reconciled from production. |
| N11 | PARTIAL | Site adapter and FastAPI lead paths exist; live CRM visibility and one-write E2E are not proven. |
| N12 | PARTIAL | FastAPI booking invariants and PostgreSQL race proof exist; canonical catalog and production writer cutover are not approved. |
| N13 | BLOCKED | Verified identity linking, legal consent ownership, and historical contact reconciliation require owner/legal decisions and data review. |
| N14 | PARTIAL | Next.js Platform CRM is retained; it cannot safely call FastAPI as each staff actor yet. |
| N15 | PARTIAL | Read/lead adapters exist behind flags; public site remains on legacy behavior by default. |
| N16 | PARTIAL | Flutter backend contracts exist; Claude's UI branch and production phone login are not part of this release proof. |
| N17 | BLOCKED | No staging E2E, real backup/restore drill, or rollback rehearsal. |
| N18 | BLOCKED | No staff/test-family pilot on isolated staging. |
| N19 | BLOCKED | Production cutover requires all above gates and owner approval. |

## Tests and proof

### Passed

- BoomBalaApp local backend: `498 passed, 25 skipped` using the repository's
  unittest suite on the remediation branch.
- BoomBalaApp PR #29 GitHub CI: backend, admin, and mobile all PASS. Backend job
  included PostgreSQL migration upgrade, downgrade/re-upgrade, booking proof and
  payment proof.
- boombala platform after a clean `npm ci`: `npm run typecheck` PASS;
  `npm test` reports `291 passed, 0 failed, 0 skipped`.
- boombala PR #42 branch: `npm audit --json` reports zero vulnerabilities after
  Next.js `16.4.3` and Vercel OIDC `3.5.0` lockfile remediation. This branch is
  not in remote `main`.

### Not proven

- Website form → FastAPI lead → live Next.js CRM → manual payment → booking →
  website status → Flutter status on staging.
- Real Kazakhstan SMS request/verify on two devices.
- Production catalog reconciliation, backup copy durability, restore, Caddy
  certificate issuance, Redis limits, or VPS health.
- Vercel production auto-deploy policy after a `main` merge.

## Security and reliability findings

### Fixed

1. **HIGH business-integrity risk, fixed in PR #29:** any positive imported or
   otherwise non-manual `BirthdayPaymentFact` could satisfy the prepayment gate.
   New confirmations now require `source=manager_manual`; regression coverage is
   in `backend/app/tests/test_birthday_booking_endpoints.py`.
2. **MEDIUM time-boundary risk, fixed in PR #29:** lead and booking “past date”
   checks used host/UTC date inconsistently. They now use
   `backend/app/core/time/business_time.py` and have boundary tests.
3. **HIGH/CRITICAL dependency findings, fixed on open PR #42:** Next.js `16.3.8`
   and Vercel OIDC dependency chain findings were removed locally by upgrading
   Next.js to `16.4.3` and pinning OIDC `3.5.0`; CI/Vercel preview checks passed,
   but the security patch is not yet merged.

### Residual risks

- **BLOCKER:** CRM staff identity is not yet delegated per actor to FastAPI. Do
  not set `UNIFIED_FASTAPI_CRM_ENABLED=1` in a live environment until a reviewed
  bridge supplies each staff member's FastAPI authorization and branch scope.
- **BLOCKER:** no SMS provider/credentials/E2E; keep phone OTP and any mobile
  release path fail-closed.
- **BLOCKER:** catalog IDs and historical data have not been read from
  production; do not invent mapping or copy real data to staging.
- **HIGH operational:** no live VPS audit, restore drill, or rollback rehearsal.
- **HIGH release control:** Vercel production promotion policy is not verified;
  PR #42 stays open for this reason.
- **MEDIUM:** boombala still contains the legacy Platform booking writer in
  `platform/src/core/bookings.ts`. The feature flag defaults OFF and its enabled
  path fails closed, but the final cutover must explicitly select one writer.
- **MEDIUM:** staging template contains placeholder secrets by design. Startup
  validation must reject them; never use the template unchanged.

## Safe staging package and exact owner inputs

The reproducible instructions are in `docs/staging-deployment.md` and checked-in
files under `backend/deploy/`. Required inputs before a VPS run:

1. A staging VPS IP, SSH access, and a named operator authorized to run the
   commands; no production root credential is needed for this package.
2. DNS records for `api-staging.boombala.kz` and
   `ops-staging.boombala.kz`, firewall approval for TCP 80/443, and a decision
   on the existing VPS capacity.
3. A separate PostgreSQL database/role, Redis URL, persistent media/backup
   volumes, and an off-host backup destination.
4. Random staging values for `JWT_SECRET_KEY`, `TICKET_QR_SECRET`, database
   password, and provider credentials held outside git.
5. `APP_ENV=staging`, `ONLINE_PAYMENTS_ENABLED=false`,
   `BIRTHDAY_BOOKING_ENABLED=false`, `OTP_MOCK_MODE=false`, and
   `DEV_LOGIN_ENABLED=false`.
6. A real SMS provider decision only if phone OTP is to be tested; do not use
   dev-login or mock OTP on staging.
7. An owner-approved synthetic catalog fixture and legal privacy URL/version.

Staging acceptance is: Alembic upgrade head; `/healthz`; payment init returns
`online_payments_disabled`; booking mutation returns `booking_not_enabled`; dev
login is an HTTP 404; backup is restored into a new database; and no customer data
is present.

## Production cutover plan

1. Owner approves catalog mapping, consent/legal versions, SMS provider, and
   per-staff CRM-to-FastAPI delegation.
2. Export and reconcile legacy contacts/leads/reservations read-only. Any
   ambiguous phone, catalog, price, consent, or payment record is manually
   resolved; no phone-only merge.
3. Deploy isolated staging, run migrations and restore drill, then run the full
   synthetic E2E/race/security suite.
4. Configure the website and CRM flags in staging. Verify that each business
   operation has exactly one writer and that failed FastAPI calls never fall back
   to the legacy writer.
5. Take and verify a production backup. Schedule a reversible maintenance window.
6. Enable new FastAPI lead/booking writes only after a shadow/reconciliation result
   is signed off. Keep old data readable; do not run two mutation writers.
7. Monitor 401/403/409/5xx, availability failures, duplicate keys, audit events,
   and booking/payment reconciliation. Roll back code to the previous known-good
   commit without destructive database downgrade.

This plan still requires separate owner approval for the live writer switch,
production migrations, DNS, secrets, and release.
