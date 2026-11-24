# Account deletion: behaviour, data inventory, open items

**Status wording used here.** "Erased" = the code removes the value and a test proves it. "Pseudonymised" = the personal link/value is removed but a row keyed by an opaque id remains. We do **not** claim the data is *fully anonymised*: financial and visit rows stay keyed by the account id, and some copies live outside the database (see "Not covered").

## Components
- `POST /api/v1/mobile/me/account-deletion` (authenticated, re-authenticated) and `AccountDeletionPage` (Profile → «Удалить аккаунт»).
- `POST /api/v1/public/account-deletion-requests` (public web form, queue only) and `docs/account-deletion/web/index.html` (Google Play URL).
- `backend/scripts/delete_mobile_account.py` (staff: list/process web requests, `--maintenance` for retries and escalation).
- `backend/app/db/account_guard.py` (race guard), `AccountDeletionService` (erasure).

## Flow
1. **Re-authentication.** The app runs a NEW Google/Apple sign-in and sends the Clerk session token. The server requires: valid signature/issuer/azp, `iat` ≤ 5 min, **Clerk `fva[0]` (minutes since the first factor was verified) ≤ 5 and ≥ 0, failing closed if absent**, and the same Clerk user as the account. `iat` alone is not enough because a live session gets a fresh token every minute. *UNVERIFIED against a real Clerk instance:* that Clerk issues `fva` in this app's session tokens (needs session token v2) and that a new social sign-in resets it. If it does not, deletion fails closed (403) rather than weakening.
2. **No obligations** → erase now (single DB transaction), then avatar file, then Clerk identity.
3. **Obligations open** (valid ticket, unexpired active pass, open payment, visit in progress, confirmed future birthday) → **scheduled**, never refused forever: the customer stays signed in to use what they paid for; push tokens and OTP rows are removed immediately; the account accepts no new payments, children, devices, leads or birthday requests (409 `account_deletion_pending`); `--maintenance` (cron) erases it automatically when the last obligation ends. Requests pending longer than `ACCOUNT_DELETION_ESCALATION_DAYS` (default 14) are printed as **ESCALATE**: a person settles them with the customer (honour, refund or cancel, with legal guidance) in the normal CRM tools. There is no override flag; the script never refunds, cancels or deletes financial records.
4. **Retries.** Every step is idempotent. DB erasure is atomic. Clerk deletion and avatar file removal are retried by `--maintenance`; the Clerk id / avatar pointer stay on the inactive row until each step is confirmed (sign-in with that identity stays refused meanwhile).

## Concurrency
Account deletion and every creator of user-owned rows serialise on the user row (`SELECT … FOR UPDATE`), enforced in a `before_flush` hook for: payments, children, push devices, contact leads, birthday requests (blocked once deletion is requested) and sessions (blocked once erased). Blockers are evaluated after the lock is taken; a creator that commits first is seen by the check, a later one is refused. Callbacks that update an already-open payment are not blocked, and an open payment blocks erasure, so a paid order cannot lose its ticket. Two simultaneous deletions call Clerk once. Verified against real Postgres (`test_account_deletion_postgres_races.py`): a creator blocked on the lock is refused after the erasure commits; concurrent deletions do not double-erase; full erasure against real foreign keys. Access tokens of an erased user are rejected on every request (`is_active=false`).

## Inventory
| Data | Where | Result | Proof |
|---|---|---|---|
| Name, phone, e-mail, avatar pointer, password hash, child birth date field, consent timestamps | `mobile_users` | erased (NULL); row kept inactive with `deleted_at` as anchor for FK RESTRICT from payments/visits/passes/loyalty (**pseudonymised**, not removed) | tests |
| Sign-in identity | Clerk user + `clerk_user_id` | Clerk user deleted via Backend API; id cleared only after Clerk confirms (404 counts as gone) | unit tests with fake Clerk; **real Clerk UNVERIFIED** |
| Apple grant | held at Apple, token held by Clerk | we look up the Clerk user's Apple link; if `APPLE_*` is configured we fetch the provider token from Clerk and call Apple `/auth/revoke`, **before** deleting the Clerk user. Result `revoked` only on Apple HTTP 200; otherwise `not_confirmed` is returned, shown to the user with manual steps (Apple ID → Sign in with Apple → stop using) and printed for staff | mocked tests; **UNVERIFIED**: Clerk does not document that it revokes Apple tokens on deletion, nor that it exposes a usable Apple token, nor which `client_id` it uses. Needs one real Apple sign-in + deletion run |
| Sessions, push tokens, OTP challenges | `mobile_sessions`, `mobile_notification_devices`, `mobile_otp_challenges` | revoked / deleted | tests |
| FCM token copies | `push_campaign_deliveries.token_snapshot` | replaced by `[deleted]`; delivery status kept for stats | Postgres test |
| Avatar file | media storage (local/S3 backend) | deleted after DB commit; pointer kept and retried on failure | test |
| Children | `mobile_children` | deleted, or `[deleted]` / 1900-01-01 where a visit/pass references them (FK) | tests, Postgres |
| Birthday requests | `birthday_requests` | name/phone `[deleted]`; child data, notes, admin note, snapshots, referrer cleared; amounts, status, dates kept | tests, Postgres |
| Booking free text | `birthday_slot_reservations.note/release_reason`, `birthday_payment_facts.note`, JSON in `birthday_booking_commands.response_json`, `birthday_booking_audits.before/after_json` (keys note, customerName, childName, phone, email) | cleared for bookings linked to this account's requests | code; JSON scrubber unit-tested |
| Contact leads | `contact_leads` | name/phone `[deleted]`; e-mail, message cleared | tests, Postgres |
| Payments and provider payloads | `mobile_payments.init_payload/callback_payload`, `mobile_payment_callbacks.payload` | **kept** (financial evidence). Content not audited: provider payloads may hold payer data | **UNVERIFIED**; payments are off in V1; Legal + provider docs |
| Tickets, passes, visits, loyalty ledger, journeys, reminders, campaign opens | various | kept, keyed by opaque account id | by design |

## Not covered by code (found by audit; need an owner decision)
- **Backups.** `backend/deploy/scripts/backup_postgres.sh` writes `pg_dump` files with local retention `BACKUP_RETENTION_DAYS` (default 14). Deleted data therefore persists in backups up to that long (plus any off-host copies, **unknown**). Restoring a backup would resurrect erased people: after any restore, re-run erasure for accounts in `mobile_users.deleted_at IS NOT NULL` (`--maintenance` finishes Clerk/avatar; the DB rows would need `request_deletion` again, which is idempotent for erased users only if `deleted_at` was restored). Document the restore runbook.
- **Unlinked CRM copies.** Website and WhatsApp leads have `mobile_user_id = NULL`, so they are not erased with the account. The staff script prints `REVIEW: N unlinked leads match this phone/e-mail`; staff decide per case (the number may belong to a relative).
- **Logs.** No application log line writes phone, e-mail, name or tokens (one duplicate-e-mail log line that did was removed here). Reverse-proxy/access logs and the Clerk/Firebase/FreedomPay consoles were not inspected.
- **Exports.** No export feature found in the admin panel code; staff spreadsheets and manual CRM exports are outside the system.
- **Third parties.** Clerk (identity), Firebase/FCM (tokens, delivery), FreedomPay/Kaspi (payments), WhatsApp provider: each holds its own copy under its own retention. Not erased by us.
- **Media.** The only user file saved is the avatar (`mobile_profile.service`); no other upload path exists.

## Rules that need a lawyer (nothing decided in code)
1. Retention period and legal basis for payments, tickets, visits, loyalty ledger (KZ accounting/tax). 2. Whether pseudonymised keyed rows count as acceptable erasure or whether the account id must also be unlinked. 3. Birthday amounts/package snapshots after erasure. 4. The `[deleted]` child rows required by FK. 5. Backup retention and restore procedure; processors' retention. 6. Deadline for web requests and how identity is verified out of band; who processes them. 7. **Customers with unused paid tickets/passes:** the system schedules and waits; what refund/cancellation rights apply and the maximum wait before staff must settle (the 14-day escalation is a placeholder). 8. Minors' data; consent text and privacy policy wording.

## Google Play web path
`docs/account-deletion/web/index.html` posts to `/api/v1/public/account-deletion-requests` (throttled: 3 per contact and 100 total per hour; identical reply for any contact, so it cannot reveal which accounts exist; nothing is erased until staff verify identity out of band). Deploy checklist: host the page on an owner HTTPS URL; replace `API_BASE_URL_PLACEHOLDER`, `DELETION_EMAIL_PLACEHOLDER`, `DELETION_PHONE_PLACEHOLDER`, `RETENTION_DAYS_PLACEHOLDER`, `LEGAL_RETENTION_PERIOD_PLACEHOLDER`, `BACKUP_RETENTION_PLACEHOLDER`; add the page origin to `BACKEND_CORS_ORIGINS`; enter the URL in Play Console → Data safety; schedule `--maintenance` (hourly) and a human routine for `--list-requests`. Intake has no e-mail confirmation (no mail sender exists in the backend), so the out-of-band check is manual.
