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
| G5 | Clerk production instance, `pk_live_` key, Google Web client ID | owner | open |
| G6 | Signed AAB by the owner via `scripts/release/owner_build_android.sh production` (password typed locally) | owner | open |
| G7 | Physical Android acceptance (login, restore, deletion, no push prompt) on a dedicated device | owner device + engineering | open |
| G8 | Data Safety form from `DATA_SAFETY_EVIDENCE_2026-12-14.md`; Clerk contacts its server at start (observed), child module collects data while ON | owner + legal | decision needed |
| G9 | Target audience / content declaration | owner + legal | decision needed, not engineering |
| G10 | Reviewer account with synthetic data on production | owner | open |
| G11 | Store listing (address, screenshots from the stable UI) | owner | open |
| G12 | Closed-test track, tester list, 14-day clock | owner | testers ready |

## Open decisions that change the build

- Child module ON or OFF for the first candidate (`MOBILE_CHILD_PROFILES_ENABLED`
  exists on the functional branch only; this RC keeps the current behaviour).
  OFF removes children's data from Data Safety and from the consent scope.
- Lazy Clerk initialisation: not done on this branch; it changes the Data Safety
  answer (no network call to Clerk at start for signed-out users).
- Request forms: stay OFF until the CRM receiver is accepted.
