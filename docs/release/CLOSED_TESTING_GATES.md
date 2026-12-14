# Closed Testing: first functional Android release candidate

Branch: `claude/closed-testing-rc` (based on `024be5e`, the accepted state before
the Play Hub redesign; includes Auth V2, session, deletion, ownership and
security fixes). The redesign lives on `claude/play-hub-functional` and will be
shipped as an update during the 14-day closed test. Nothing here is uploaded,
rolled out or merged without the owner's GO.

## What the candidate contains (features OFF)

Payments, WhatsApp OTP, push/Firebase and live request forms are off by the
release script. No new child-data flow is activated. No dev login in the binary.

## Gates: who closes them

| # | Gate | Owner | Status |
|---|---|---|---|
| G1 | Backend: dedicated HTTPS URL, production-compatible, contract confirmed (auth V2, deletion, birthday request without child) | Jarvis | open: URL and confirmation requested on Issue #11 |
| G2 | Privacy policy page live over HTTPS and approved; consent version approved (not a draft) | owner + lawyer | open; build refuses draft/placeholder values |
| G3 | Delete-account web page live (same URL in Play Console and `MOBILE_DELETE_ACCOUNT_URL`) | owner + lawyer | open; app side done |
| G4 | Terms URL (optional for the app, needed if shown) | owner + lawyer | open |
| G5 | ~~Clerk production instance, `pk_live_` key, Google Web client ID~~ | — | **Not a V1 blocker (owner decision): V1 is local phone + password only. No Clerk, no Google, no WhatsApp OTP.** Kept in code behind `MOBILE_SOCIAL_AUTH_ENABLED` (default false) for a later release |
| G6 | Signed AAB by the owner via `scripts/release/owner_build_android.sh production` (password typed locally). Option A asks for no Clerk key or Google client ID | owner | open |
| G7 | Physical Android acceptance (login, restore, deletion, no push prompt) on a dedicated device | owner device + engineering | open |
| G8 | Data Safety form from `DATA_SAFETY_EVIDENCE_2026-12-14.md`; Clerk contacts its server at start (observed), child module collects data while ON | owner + legal | decision needed |
| G9 | Target audience / content declaration | owner + legal | decision needed, not engineering |
| G10 | Reviewer account with synthetic data on production | owner | open |
| G11 | Store listing (address, screenshots from the stable UI) | owner | open |
| G12 | Closed-test track, tester list, 14-day clock | owner | testers ready |

## Open decisions that change the build

- Child module: decided ON for the first RC (owner), subject to approved legal consent
  and the backend recording it (see the last section).
- Clerk/Google: removed from V1 (Option A). Clerk is never mounted, so there is no Clerk
  request at start; Data Safety must not list Clerk/Google sign-in for this release.
- Request forms: stay OFF until the CRM receiver is accepted.

## Child profiles stay ON: consent mechanics (client, this branch)

Decision (owner): child profiles stay enabled in the first RC, subject to approved
legal consent. Implemented as mechanics only; **the wording is a working text and
legal must supply the final copy and the version**.

- Separate parent/legal-guardian checkbox (unchecked by default, never merged with the
  account consent): onboarding (only when children are added) and the profile "add
  child" sheet. Submission is blocked without it.
- New build setting `MOBILE_CHILD_CONSENT_VERSION` (draft/placeholder refused at start
  in production and by both release scripts, like the account consent version).
- Request fields sent with children (onboarding `/onboarding/complete`, `POST /me/children`):
  `guardianConfirmed: true`, `childConsentAccepted: true`, `childConsentVersion`.
- Gender is optional end-to-end: default "not specified"; an absent or unknown server
  value is no longer read as "male".

**Needs Jarvis (backend not changed by this branch; backend e58838d has no child consent):**
accept and validate those three fields against an allow-list of approved child-consent
versions (422 `child_consent_version_not_accepted`), reject children without them,
store an append-only event (user, child, version, locale, time, idempotency key), and
return 409 `consent_outdated` / `consentRequired` on a version change. Until then the
fields are ignored by the server and the evidence is not stored: **do not enable child
profiles for testers on a backend that does not record the consent.**

Not built yet (needs the server contract): re-consent screen on version change,
withdrawal of the child consent, per-child consent history in the app.

## Option A (Android V1): local phone + password only

Owner decision. `MOBILE_SOCIAL_AUTH_ENABLED=false` (default): no Google/Apple button,
no Clerk mounting or request, no provider linking in the Security Center, no
"social sign-in not configured" hint, no `pk_`/Google client ID needed or compiled in
(`verify_release_binary.sh` with `EXPECT_SOCIAL_AUTH=false` fails if one is found).
WhatsApp OTP, payments, push and request forms stay off. Fonts are bundled and
`GoogleFonts.config.allowRuntimeFetching = false` (the `fonts.gstatic.com` string in
the binary is the library's own constant, never requested).

Runtime contract needed from Jarvis for Option A: Auth V2 phone+password enabled
(register, login, refresh/session restore, change password, recovery key, logout,
account deletion) reported through the public `phoneV2` capability; consent versions
for the adult and the guardian; the dedicated HTTPS URL.
