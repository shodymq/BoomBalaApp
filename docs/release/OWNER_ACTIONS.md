# Owner action list for the store release

Mobile release candidate, V1 without online payments. Nothing here has been done on the owner's behalf. Production deploy, paid services and store submission need the owner's go-ahead.

## 1. Decisions
| # | Decision | Recommendation |
|---|---|---|
| D1 | SMS provider | Not needed for V1. Production sign-in is Clerk Google and Apple only; the phone OTP and password routes are disabled outside dev/test. Buy SMS only if you want phone sign-in later; confirm Clerk's Kazakhstan SMS coverage first (unconfirmed). |
| D2 | Who reads birthday requests | Name one person to check the FastAPI admin inbox twice a day until Jarvis/Codex wire requests into the CRM (`BIRTHDAY_REQUEST_TO_CRM.md`). If nobody can, unpublish the request form. |
| D3 | Account deletion (PR #53) | Give permission to merge after Legal confirms retention rules. Not merged without it. |
| D4 | Brand and branches | Final app name, StarKids decision, branch addresses, hours, phones. |

## 2. Accounts and signing
1. Apple Developer Program team. Create the App ID with Push Notifications and Sign in with Apple. Create an APNs auth key and upload it to Firebase. Create the App Store Connect record.
2. Google Play Console account and app record. Create the upload keystore (keep it offline, back it up) and enrol in Play App Signing. Build with `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
3. Clerk production instance and publishable key. Google OAuth client IDs: server, iOS, iOS reversed client ID, Android with SHA-1/SHA-256. Apple Services ID configured in Clerk.
4. A Firebase project for staging, separate from production.

## 3. Legal and content
1. Hosted privacy policy URL and approved consent version (the release build refuses to start without them).
2. Account deletion retention text and a web deletion link for Google Play.
3. Support email and URL, review contact, demo account with sample data for App Review.
4. Name, subtitle, description, keywords, category, age rating answers (do not choose a Kids category; the data subject is the parent). Drafts: `STORE_METADATA_DRAFT.md`.
5. Screenshots, icon, Play feature graphic. Confirm you hold the rights to the bundled photos.
6. Kazakh texts need native review.

## 4. Backend and data (DevOps/Jarvis/Codex)
1. Production env: `ONLINE_PAYMENTS_ENABLED=false`, no mock or dev flags, Redis for rate limits, `TRUSTED_PROXY_CIDRS`, Clerk secret and issuer. Not read by me.
2. Per-branch prices, rules, packages and branches in the production database. The smoke run returned 404 on prices-rules with an empty database.
3. For PR #53: the deletion journal, a maintenance timer, and backup/restore rules.
4. Staging URL and synthetic seed data. Do not copy production customer data.

## 5. Verified by me and not verified
Verified: analyze and 381 Flutter tests, 537 backend tests, signed release APK and unsigned iOS build with no dev-login, localhost or payment strings, live API smoke (onboarding, children, profile, lead, refresh, logout, payments 503).
Not verified, needs your assets: real Google and Apple sign-in, session restore on devices, push, deletion end to end, staging backend, store review.
