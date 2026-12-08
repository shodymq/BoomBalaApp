# Unified account: audit and design (WhatsApp OTP + Google + Apple)

Date: 2026-12-08. Branch `claude/unified-auth-account-linking` (base `5bbd7e0`, merged `1234bd2` in `17b882c`). Production untouched; nothing enabled.

## 1. Current state (facts)

| Area | Where | State |
|---|---|---|
| Remote | `origin/main` = `10c0c975` | Contains none of the following; all work is on branches. |
| Internal user ID | `mobile_users.id` (uuid hex) | Already the only owner key: children, tickets, QR, loyalty, passes, visits, requests, payments, sessions all use `mobile_user_id`. `clerk_user_id` appears only in auth and deletion. Good basis; nothing to migrate. |
| Google / Apple | App: native `google_sign_in` / `sign_in_with_apple` → `idTokenSignIn` in Clerk → Clerk session → `POST /mobile/auth/clerk/exchange` | Clerk verifies the provider ID token (iss, aud, signature, exp). The backend verifies only the Clerk session JWT. **One** `clerk_user_id` per account (unique column). |
| F-03 | `_get_or_create_user_from_clerk_identity` | Anchor = `clerk_user_id`. A verified email links; an unverified email claim is released; a verified email held by another Clerk user → `409`. **Gap:** a verified email is required even for an already known `clerk_user_id` → an Apple user without an email cannot sign in. |
| WhatsApp OTP | `1234bd2` (`mobile_phone_auth`), now in the branch | Verified phone (`phone_verified_at`), explicit linking `/auth/phone/link/*` only from a session, code re-authentication before deletion, purpose-bound HMAC codes, Redis limits, Kazakhstan numbers only. Off by default. Phone-only registration is off. |
| Sign-in by phone code into an account that also has Google/Apple | `mobile_phone_auth/service.py` | **Deliberately forbidden:** `409 use_linked_sign_in` (recycled-number protection). Contradicts the DoD (decision D1). |
| Linking Google ↔ Apple | — | **None.** Apple Hide My Email ≠ the Google email → Clerk creates a second Clerk user → the backend creates a **second account** (duplicate). |
| Unlinking / last-method guard | — | None. |
| Deletion | `mobile_account_deletion` | Clerk user is deleted, Apple is revoked via `authorization_code`, scheduled erasure while obligations exist. |
| **H-01** | `clerk_deleter.revoke_with_authorization_code` | The code is exchanged and the token revoked **without** checking the `id_token` from Apple's response: `iss`, `aud`, signature, `exp`, and `sub` = the Apple subject of the account being deleted. A code from someone else's Apple ID would be accepted. |
| **H-03** | `mobile_account_deletion/service.py:244` | Scheduled deletion whose Apple code revocation failed returns `apple_revocation='not_applicable'` instead of `'not_confirmed'`. |
| Migrations | `0065` (OTP) and `0066` (hardening), both on `0064` | Resolved by empty merge revision `0067` (no rewrite). Verified on PostgreSQL: `0066→head`, `0065→head`. |

## 2. Design (one mechanism, extends what exists)

### 2.1 Identity table
`mobile_user_identities(id, mobile_user_id → mobile_users.id, provider, subject, created_at, last_used_at)`, `UNIQUE(provider, subject)`.
- `provider='clerk'`, `subject=clerk_user_id` (Google and Apple are each a separate Clerk user when emails differ).
- Phone stays where it is (`mobile_users.phone` + `phone_verified_at`, from `1234bd2`): it is already the unique verified attribute; no duplication.
- Migration `0068`: create the table and backfill from `mobile_users.clerk_user_id` (additive; the column stays read-compatible for one release, then a separate cleanup).
- Clerk exchange: find the account by `(clerk, clerk_user_id)` in the table; create a new account **only** when no account exists and the identity was not linked before.

### 2.2 Linking (only explicit, only from a session, with fresh proof)
- `POST /mobile/me/identities/clerk`: current session + a **fresh** Clerk session of the second provider (`fva` ≤ 5 min, the same check as for deletion). Atomically: `SELECT … FOR UPDATE` on the account, insert the identity; `UNIQUE` catches concurrent registration.
- The phone is linked by the existing `/auth/phone/link/*`.
- **Conflict:** if the second Clerk user already has an account → `409 identity_belongs_to_other_account` without merging; the app explains it (see D2).
- **Verified email matching:** only Clerk-side (Clerk's account-linking setting, verified email); the backend does not merge by email. Apple Hide My Email (`@privaterelay.appleid.com`) is never a matching key. It is stored as a contact.
- Apple without a name or email on later sign-ins: the account is found by `clerk_user_id`; a verified email is not required for an existing identity (fixes the F-03 gap and keeps F-03 for new accounts and for email linking).

### 2.3 Unlinking and the last method
- `DELETE /mobile/me/identities/{id}` and unlinking the phone: only after fresh re-authentication; refused with `409 last_sign_in_method` if no other **working** method would remain (an identity in the table or a verified phone, per D1).
- An unlinked Clerk user is deleted through the Backend API (`ClerkIdentityDeleter`), and for Apple, revoked. Otherwise the next sign-in with it would create a duplicate account.

### 2.4 Recovery
- Losing one method: sign in with another linked one.
- Losing all methods: the existing public deletion form and staff process; a staff access-restore tool is a separate decision (D3).

### 2.5 Apple (ready for real credentials)
- `AppleIdentityTokenVerifier`: Apple JWKS (`https://appleid.apple.com/auth/keys`, cached by `kid`), RS256, `iss=https://appleid.apple.com`, `aud=APPLE_CLIENT_ID` (bundle id), `exp`/`iat` with skew, `nonce` = SHA-256 of the app's raw nonce (when provided), `sub`.
- **H-01:** revocation accepts the code only if the response `id_token` passes the verifier and its `sub` equals the Apple subject of this account (from Clerk `external_accounts[provider=oauth_apple].provider_user_id`). Otherwise `apple_revocation='not_confirmed'`; nothing is revoked.
- **H-03:** scheduled deletion with a submitted but unconfirmed code → `'not_confirmed'`.
- Tests with locally generated RSA keys and a fake JWKS; no real Apple calls. After the Apple Developer Program: `APPLE_CLIENT_ID/TEAM_ID/KEY_ID/PRIVATE_KEY` + runtime QA.

## 3. Owner decisions (needed before implementing §2.2–2.4)

- **D1. Sign-in by WhatsApp code into an account that also has Google/Apple.** Today it is forbidden (recycled numbers). The DoD requires it.
  Options: (a) keep forbidding it (phone = contact, re-authentication, phone-only accounts only); (b) allow it if the phone was linked by the explicit authenticated flow and the account was active within `WHATSAPP_OTP_DORMANT_DAYS` (90); otherwise `phone_recovery_review_required`.
  Recommendation: **(b)**.
- **D2. Two existing accounts with data (for example Google and Apple created separately).** Options: (a) no automatic or self-service merge, `409` with explanation, staff merge later; (b) self-service merge with fresh proof of both accounts (moving children, tickets, bonuses, passes, payments; separate design and review).
  Recommendation: **(a)** now, (b) as a separate task.
- **D3. Staff restore of access for a lost phone-only account.** Recommendation: not now (phone-only registration is forbidden anyway).
- **D4. Clerk dashboard:** turn on account linking by verified email (owner, Clerk configuration).

## 4. Order of work
1. Done: merge `1234bd2` + `0067`, a single consent policy.
2. Apple verifier + H-01 + H-03 + email not required for a known `clerk_user_id` (no decisions needed).
3. After D1/D2: identity table `0068`, link/unlink, the last-method guard, app screens "Способы входа" (outside the designer's presentation layer: a separate profile screen, minimal widgets).
4. Tests (unit, PostgreSQL concurrency), simulator, Antigravity review. Physical iPhone only for the RC.

## 5. Implemented (branch `claude/unified-auth-account-linking`)

| Item | State |
|---|---|
| Apple id_token verifier, H-01, H-03, sign-in without email for a known identity | done, tests |
| `mobile_user_identities` + migration `0068` (additive, backfill, downgrade verified on PostgreSQL) | done |
| `GET /mobile/me/sign-in-methods` | `{identities:[{id, method, createdAt}], phone, phoneSignIn}` |
| `POST /mobile/me/sign-in-methods/clerk` `{clerkSessionToken}` | links a fresh Google/Apple Clerk session; `409 identity_belongs_to_other_account` (no merge, D2(a)); `403 reauthentication_failed` |
| `POST /mobile/me/sign-in-methods/{id}/unlink` `{clerkSessionToken}` or `{phoneVerificationId, phoneCode}` | fresh re-auth by any linked method; `409 last_sign_in_method`; Clerk user deleted (Apple revoked) before the row goes, else `503 sign_in_method_removal_pending` |
| Account deletion | re-auth by any linked identity; Apple code bound to the re-authenticated identity; every linked Clerk identity deleted at erasure |
| D1(b) | `WHATSAPP_OTP_LINKED_ACCOUNT_SIGN_IN` (default false); the verified phone counts as a sign-in method only when it is on |
| Dependencies | FastAPI 0.165.2 / Starlette 1.10.0, PyJWT 2.15.1, python-dotenv 1.2.2, explicit python-multipart; `pip-audit`: no known vulnerabilities |

Not done: app screen "Способы входа" (contract above; built together with the redesign to avoid presentation conflicts), Clerk dashboard D4, real Apple/Google/Meta credentials and runtime acceptance.

## 6. Recovery, phone change, sessions, recycled numbers (check 2026-12-08)

| Scenario | Behaviour |
|---|---|
| Lost one method | sign in with another linked one |
| New SIM / number recycled by operator | `POST /mobile/me/sign-in-methods/phone/change`: fresh Google/Apple sign-in + code to the NEW number; a code to the old number is never accepted |
| Recycled number reaches a Google/Apple/e-mail account | refused (`use_linked_sign_in`) while `WHATSAPP_OTP_LINKED_ACCOUNT_SIGN_IN=false` (stays off until independent security acceptance) |
| Recycled number reaches a dormant phone-only account | refused (`phone_recovery_review_required`, 90 days) |
| New owner of a number still held by an old account | `409 phone_already_in_use`; support/staff path (D3) |
| Method removed or phone changed | every other session of the account revoked |
| Re-authentication | fresh Clerk session (`fva` ≤ 5 min, token ≤ 120 s) of a linked identity, or a purpose-bound WhatsApp code to the account's own number |
| Lost all methods | public deletion form and staff process; no self-service takeover |
| Phone-only accounts | cannot be created (`WHATSAPP_OTP_REGISTRATION_ENABLED=false`) |
