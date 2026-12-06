# WhatsApp OTP sign-in: identity architecture decision

Status: implemented on branch `claude/whatsapp-otp`, **disabled by default** (`WHATSAPP_OTP_ENABLED=false`; app build flag `MOBILE_WHATSAPP_OTP_ENABLED` off). Google/Apple sign-in through Clerk is unchanged and is the independent fallback. The December release does not depend on Meta approval.

## Question
FastAPI already exchanges a verified Clerk session (`/auth/clerk/exchange`) for its own access/refresh tokens (`mobile_sessions`). Where should a phone identity proven by a WhatsApp code live?

## Option A: Clerk-backed phone identity (sign-in tokens)
Backend would create a Clerk user per phone through the Backend API, mint a Clerk sign-in token ("ticket" strategy), the app would redeem it with the Clerk SDK, then exchange the resulting Clerk session as today.
- (+) One identity provider; the existing exchange and `fva` re-authentication would work unchanged.
- (-) Every login becomes three hops (our API -> Clerk API -> app -> Clerk -> our API) and depends on Clerk Backend API availability and rate limits for a flow Clerk does not verify (the code is ours, Clerk only trusts our assertion).
- (-) Creates a duplicate Clerk user for people who already have a Google/Apple user, with no safe way to merge them (Clerk merges by verified identifier, which is exactly the automatic merge the owner forbids).
- (-) Deletion must also delete the Clerk user; more places for PII to linger; each Clerk user may count against plan limits.
- (-) The sign-in token endpoint is a bearer capability: a bug or leak mints sessions for arbitrary Clerk users.

## Option B: native verified-phone identity on FastAPI sessions (CHOSEN)
`MobileUser.phone` + `phone_verified_at`. The code is generated, stored (keyed HMAC) and consumed on our side; after proof the existing `MobileAuthService` issues the normal token pair. No third party sees the identity.
- (+) Minimal: one nullable column, one module, existing sessions/refresh/logout/revocation/deletion paths reused (`open_session_for_verified_user`).
- (+) Account linking is an explicit authenticated action, never inferred.
- (+) No new vendor, no subscription, fewer failure points; Clerk remains only for Google/Apple.
- (-) We own OTP abuse controls and spend limits (implemented below).

## Rules that make B safe
1. **Proof, not claim.** A phone is trusted for sign-in only when `phone_verified_at` is set. Legacy rows with a phone but no stamp (only the removed mock-OTP flow could create them) are never used to open an account; sign-in answers `409 phone_not_verified_owner`.
2. **No automatic merge.** Phone sign-in opens the account that already owns the verified phone, or creates a new phone-only account. It never attaches to an e-mail/Google/Apple account. Joining is `POST /mobile/auth/phone/link/*` from an authenticated session; it fails with `409 phone_already_in_use` if another account owns the phone and `409 phone_already_linked` if this account already has a different verified phone (changing a phone is out of scope).
3. **Purpose-bound codes.** The HMAC covers `verification_id | purpose | phone | account id | code` with a dedicated key (`WHATSAPP_OTP_HMAC_KEY`, never `JWT_SECRET_KEY`). A sign-in code cannot link a phone or authorise deletion.
4. **Atomic, single-use, bounded.** Redis Lua script: attempt count, compare and delete in one step; TTL 5 min; 5 attempts; a new request invalidates the previous code for the same purpose/phone/account. Verified against real Redis with 20 concurrent correct submissions (exactly one wins) and 30 concurrent guesses (none win; budget shared).
5. **Spend and abuse limits** (Redis sliding windows, fail-closed with 503 in staging/production when Redis is down): global per hour and per day caps (spend), 60 s resend cooldown, per phone per hour, per client IP per hour. A denied request does not consume the global budget. Delivery failure revokes the code.
6. **Kazakhstan-only numbers.** `+7` plus an explicit Kazakhstan mobile prefix list (`kz_phone.py`, mirrored in the app); Russian `+7 9xx`, landlines and malformed numbers are rejected before any message is sent. The list must be reviewed against the operators' current numbering plan before enabling.
7. **Re-authentication for deletion.** `POST /mobile/auth/phone/reauth/request` sends a fresh `delete_account` code to the account's own verified phone; `POST /mobile/me/account-deletion` accepts either `clerkSessionToken` or `phoneVerificationId`+`phoneCode` (exactly one). Phone-only accounts therefore can delete themselves; before this they got `reauthentication_unavailable`.
8. **Session revocation and deletion.** Unchanged: sessions are rows in `mobile_sessions`; erasure clears `phone` and `phone_verified_at` and frees the number; OTP records live in Redis for at most the TTL.
9. **No oracle for accounts.** Sign-in request/response are identical whether or not the phone has an account. Only authenticated link requests reveal that a phone is taken (limited and logged).
10. **Logging.** Never the code, token or full phone; only masked phone, purpose, HTTP status and Meta error code.

## Known residual risks (accepted, documented)
- Recycled phone numbers: a new holder of a reassigned number can sign in to the previous holder's phone-only account. Mitigation if needed later: show last-login age and require re-verification of children data; not implemented.
- WhatsApp account takeover or SIM swap gives access to the phone-only account. Google remains available; accounts that also use Google/Apple should link both.
- "Not on WhatsApp" (Meta 131026) is disclosed to the requester (needed for usable UX), rate limited.

## Meta delivery
`whatsapp_sender.py` calls the official Graph API `POST /{version}/{phone_number_id}/messages` with an approved AUTHENTICATION template (code in the body parameter and in the copy-code button parameter, per Meta docs). Redirects are not followed, timeout 8 s, 4xx/5xx are mapped to `not_on_whatsapp | rejected | unavailable`. Template, language codes (`ru`, `kk`), API version, phone-number ID and token are owner configuration (see `docs/release/WHATSAPP_OTP_OWNER_CONFIG.md`).

## Endpoints (`/api/v1/mobile/auth/phone`)
`GET /config` -> `{enabled}`; `POST /otp/request`; `POST /otp/verify` -> normal auth response; `POST /link/request` and `/link/verify` (authenticated); `POST /reauth/request` (authenticated). Disabled = `503 phone_auth_disabled`; nothing is sent.

## Consent (related fix, same branch)
`POST /mobile/onboarding/complete` no longer stores whatever `privacyConsentVersion` the client sends. The server checks it against `PRIVACY_CONSENT_ACCEPTED_VERSIONS` (comma separated, approved by Legal). Staging/production refuse to start when it is empty or contains a placeholder (`pending`, `placeholder`, `todo`, `example`, ...); onboarding without configured versions answers 503. Engineering did not invent a version or a legal text.
