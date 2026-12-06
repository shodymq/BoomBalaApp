# Birthday requests from the app: where they go and how they reach the working CRM

Status 2026-12-06, read from `main` `10c0c97` and `boombala/docs/platform/UNIFIED-CRM-FASTAPI-CUTOVER-V1.md`. Nothing here was run against production.

## Facts
1. The app sends `POST /api/v1/mobile/leads/birthday` (`mobile_app/lib/features/requests/data/birthday_request_api_contract.dart`). The FastAPI service stores one row in `birthday_requests` (linked to the signed-in parent, child, branch, package) and answers `201 {requestId, submittedAt, nextStep}`. A repeated `idempotencyKey` returns the same request, so a retry after a timeout does not create a duplicate.
2. **Nothing else happens.** `leads/service.py` has no notification, outbox, Telegram or WhatsApp call. A new request is visible only to someone who opens the FastAPI lead inbox (`GET /api/v1/admin/leads`, roles `super_admin`, `operator`, `sales_manager`; an operator sees only the own branch).
3. The employee CRM in production is the Next.js Platform. Per the cutover contract it still uses its own database and its own writer; the FastAPI adapter is **disabled** (`UNIFIED_FASTAPI_CRM_ENABLED=false`) and has no per-staff service credential yet.

**Consequence: a request submitted in the store build lands in the FastAPI database and no manager is told.** That is the single largest functional gap for a public release, ahead of any UI item.

## Contract to agree with Jarvis / Codex (CRM owners)
Proposal, smallest safe step, read-only first (no writer switch, no production data move):
| Step | Owner | What |
|---|---|---|
| 1 | CRM | Server-side job in the Platform reads `GET /admin/leads?status=new` (and detail `GET /admin/leads/{id}/birthday`) through the approved per-staff bridge session. No browser token, no shared owner token. |
| 2 | CRM | Show the rows in the existing lead inbox as source `mobile_app`, keyed by the FastAPI `requestId` (idempotent upsert, never create twice). Read-only: status changes stay in the Platform until the cutover is approved. |
| 3 | CRM | Alert managers on a new `mobile_app` lead (channel the owner already uses; the backend has none). |
| 4 | Mobile | No change. The app already tells the parent that a manager will call; keep that text only while step 3 is live. |
Fields the app guarantees: parent name and phone, `branchId`, optional `preferredDate`, `guestCount`, `comment`, `packageId`, `childId`; consent is the in-app privacy consent (`MOBILE_PRIVACY_CONSENT_VERSION`). Erased accounts keep the row with name and phone replaced by `[deleted]` (PR #53), so the CRM job must tolerate that value.

## Until step 1 to 3 exist (interim, owner decision)
A named person opens the FastAPI admin lead inbox at least twice a day and calls the parent. If nobody can commit to that, do not publish the request form: change the store build to the contact screen (call / WhatsApp) only. This is an owner decision, recorded in `OWNER_ACTIONS.md`.

## Not verified
Whether the Platform inbox already reads FastAPI leads (the adapter file exists; its flag is off). Whether the FastAPI admin panel is deployed anywhere staff can reach. Both need the CRM owners.
