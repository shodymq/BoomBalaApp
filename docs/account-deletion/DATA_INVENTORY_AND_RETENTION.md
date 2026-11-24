# Account deletion: data inventory, behaviour and retention rules

Implementation: `POST /api/v1/mobile/me/account-deletion` (backend), `AccountDeletionPage` (app, Profile → «Удалить аккаунт»), `backend/scripts/delete_mobile_account.py` (staff-processed web requests and Clerk retries), `docs/account-deletion/web/index.html` (public page for Google Play).

## Inventory of user-linked data and what deletion does
| Data | Table / place | Action | Why |
|---|---|---|---|
| Name, phone, e-mail, avatar, password hash, deprecated child birth date, consent timestamps | `mobile_users` | set to NULL; `is_active=false`; `deleted_at` set | PII removed; the row remains because payments, visits, passes and loyalty rows reference it (FK RESTRICT) |
| Sign-in identity | Clerk user; `mobile_users.clerk_user_id` | Clerk user deleted via Backend API, then id cleared; if Clerk is unreachable the id stays on the inactive row (sign-in refused) and `delete_mobile_account.py --finalize-pending` retries | needs a Clerk secret key |
| Apple credentials | held by Clerk's Apple connection | **UNVERIFIED**: confirm with Clerk that deleting the user revokes the Apple refresh token (Apple requires revocation on deletion); otherwise implement Apple's revoke endpoint with the team key | not in our systems |
| Sessions | `mobile_sessions` | all revoked | access and refresh become invalid at once |
| Push tokens | `mobile_notification_devices` | rows deleted | |
| OTP challenges | `mobile_otp_challenges` | rows deleted | |
| Avatar file | media storage | deleted | |
| Children | `mobile_children` | deleted; if a visit or pass references the child the row is anonymised (name `[deleted]`, date 1900-01-01) | FK RESTRICT from visits/passes |
| Birthday requests | `birthday_requests` | customer name/phone replaced by `[deleted]`; child name/age, notes, admin note, snapshots, referrer cleared; amounts, status, dates and package snapshots kept | PII removed, business and financial facts kept |
| Contact leads | `contact_leads` | name/phone `[deleted]`, e-mail and message cleared | |
| Payments, ticket orders | `mobile_payments`, `issued_tickets` | kept | financial records |
| Visits | `visits` | kept | operational and financial evidence |
| Passes | `customer_passes` | kept (active passes block deletion) | |
| Loyalty ledger | `loyalty_accounts`, `loyalty_transactions` | kept | ledger integrity; no PII |
| Campaign deliveries/opens | `push_campaign_deliveries`, `push_campaign_opens` | kept, no PII beyond the pseudonymous user id; device link is set NULL | analytics |
| Reminders, lifecycle journeys, revenue cycles | `birthday_reminders`, `lifecycle_journey_executions`, `birthday_revenue_cycles` | kept (pseudonymous) | |
| WhatsApp conversations, CRM exports, backups, logs, staff spreadsheets | outside `mobile_users` | **NOT covered by code** | ops and Legal must define handling |

## Blocking conditions (409 `account_deletion_blocked`, nothing changes)
Valid unused ticket (visit date today or later, or undated), active pass, payment in `created`/`pending`, visit in progress, confirmed future birthday (`booked`/`paid`/`confirmed`). The app shows the reasons; staff can resolve them or, with legal sign-off, use `--force`.

## Re-confirmation of identity
The request must carry a Clerk session token minted by a NEW sign-in (the app re-runs Google/Apple) with `iat` ≤ 5 minutes, and its Clerk user must equal the account's `clerk_user_id`. Accounts without a Clerk identity (legacy email/OTP) get 409 `reauthentication_unavailable` and must use the staff path. Limitation: the strength depends on the app really forcing a fresh provider sign-in; Clerk-side reverification (e.g. `fva` claims) is not used. UNVERIFIED against a real Clerk instance.

## Rules that need a lawyer (nothing was decided in code)
1. Retention period and legal basis for payments, tickets, visits and the loyalty ledger (Kazakhstan accounting and tax rules).
2. Whether birthday request amounts and package snapshots may stay once the person is anonymised.
3. Whether the `[deleted]` anonymised child rows (needed by FK) are acceptable, or visits need a different design.
4. Treatment of data outside the DB: backups (retention and restore-time re-deletion), logs, WhatsApp conversations, CRM exports, analytics, Firebase.
5. Response deadline for web requests, how identity is verified out of band, who processes them.
6. Position on deleting accounts with unused paid tickets or passes (refund obligations).
7. Wording of the consent text and privacy policy to match the above; minors' data handling.

## Google Play web path
Publish `docs/account-deletion/web/index.html` on an owner-controlled HTTPS URL (replace the `*_PLACEHOLDER` values) and enter it in Play Console → App content → Data safety → account deletion. Requests are processed by staff with `delete_mobile_account.py --identity-verified`.
