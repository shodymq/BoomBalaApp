# Android internal testing: package, merge order, owner checklist, device QA

Status 2026-12-07. Nothing here deploys, submits or merges. Secrets never go through chat.

## 1. Merge order (needs explicit owner approval for each step)
| Step | Action | Why |
|---|---|---|
| 1 | Merge **#56** (`claude/mobile-rc-integration` -> `main`) with a **merge commit** (not squash, not rebase). | #53 and #55 heads are already ancestors of #56, so they close as merged. A squash would orphan the stacked branches. |
| 2 | Retarget **#57** (store kit) to `main` and merge, merge commit. | Stacked on #56; its diff is only the kit. |
| 3 | After Antigravity's findings are fixed, retarget `claude/whatsapp-otp` to `main`, open its PR and review. Not needed for the December release. | Flag defaults off; deploying it also needs `PRIVACY_CONSENT_ACCEPTED_VERSIONS` (section 6). |
Do not merge #53 or #55 separately. A trial merge of this branch with the OTP branch (`4ca1bdb`) completes without conflicts (both add one flag to `app_environment.dart`).

## 2. What the internal-testing AAB is
Built by `scripts/release/build_android_release.sh staging` (a release-mode AAB against a **staging** API):
- Application ID `kz.boombala.app`. Signed with the owner's upload key; the script fails unless the bundle's actual signer equals both the keystore alias and `ANDROID_UPLOAD_CERT_SHA256` (and is not a debug certificate).
- HTTPS API only, no localhost/example hosts. Staging uses a Clerk **development** key (`pk_test_`, host `*.accounts.dev`), production a `pk_live_` key on a non-development host.
- Flags forced off: online payments, WhatsApp OTP, **request forms** (birthday and contact; the screen explains requests are coming soon). Turn request forms on only after the CRM receiver is accepted, on both sides: backend `MOBILE_LEAD_INTAKE_ENABLED=true` (the actual control; unset means off in staging/production and `/mobile/leads/contact` plus mobile-source `/mobile/leads/birthday` return 503) and app `MOBILE_REQUEST_FORMS_ENABLED=true` (only hides the form; not a security boundary). Website and WhatsApp lead sources are not affected.
- No mock prices or seed data: seed fixtures load only in development builds; the release build shows "prices are not published" until the API has data (`PRODUCTION_CATALOG.md`).
- Evidence file `mobile_app/build/release-evidence-android-<mode>.txt`: git SHA, AAB sha256, signer check result, flags, public fingerprints only.
Keep builds under `mobile_app/build/` (git-ignored). Delete throwaway keystores and AABs after QA; the real keystore never enters the repo or chat.

## 3. Owner checklist
### A. Possible now (no upload needed)
1. Create the upload key (`PLAY_CONSOLE_RUNBOOK.md` step 1). Record its **SHA-256** (for the build check) and **SHA-1** (for Google). Back it up offline.
2. Google Cloud: OAuth consent screen (name, support email, privacy URL); **Web** OAuth client (its ID is `MOBILE_GOOGLE_SERVER_CLIENT_ID`; its secret only goes to Clerk); **Android** OAuth client for package `kz.boombala.app` with the **upload-key SHA-1** (this covers sideloaded and `flutter install` builds).
3. Clerk: **Development** instance for the staging build: Google connection with the custom Web client, native Android app `kz.boombala.app`. Give the engineer the `pk_test_` publishable key only.
4. Provide a real HTTPS staging API host, hosted privacy and deletion URLs, and the approved consent version string (not invented by engineering).
5. Provide the Android phone, then run section 5.
### B. Only after the first upload to Play (needs Play App Signing certificates)
6. Play Console -> App integrity -> App signing: copy the **app signing key SHA-1 and SHA-256**. Add a second **Android** OAuth client in Google Cloud with the app-signing SHA-1; otherwise Google sign-in fails for builds installed from Play even though sideloaded builds work.
7. Internal testing track: tester list, upload the AAB, opt-in link. Closed-testing rules (12 testers / 14 days) depend on the account type.
8. App content declarations, listing, screenshots (section 4).
### C. Blocked by Play identity verification
The account is paid but identity/address verification is pending. Until Google completes it, assume app creation or publishing may be restricted; the owner should check the Console banner. Sideloaded QA (section 5) does not depend on it.

## 4. Store listing (owner review)
Russian texts and graphics: `store/LISTING_TEXTS.md`, `store/graphics/` (icon crop improved in this change). Kazakh text is **not** approved: it needs a native reviewer before it is entered. Screenshots: `scripts/release/capture_play_screenshots.sh` on the real device after QA, from staging data only; show no real children's data.

## 5. Physical device QA (Android, staging build)
Record for each case: device, Android version, build SHA, pass/fail, screenshot of failures.
1. **Google sign-in** from a fresh install; sign out; sign in again. Wrong network mid-sign-in shows an error, no crash.
2. **Onboarding**: consent screen shows the approved version; decline blocks progress; accept creates the profile. Server rejects a wrong version (422 `consent_version_not_accepted`).
3. **Family profile**: add, edit, delete a child; restart the app, data persists.
4. **Session restoration**: force-stop, reboot, and wait past access-token expiry; the app reopens signed in. Revoke the session server-side (logout elsewhere); the app returns to sign-in without a crash.
5. **Offline**: airplane mode on cold start and mid-use: cached screens or a clear offline message, retry works, no endless spinner.
6. **Logout**: returns to the gate; back button does not reveal account screens; tokens are gone after restart.
7. **Account deletion**: Profile -> Delete account with Google re-authentication; the account cannot sign in afterwards; the same Google account can start a fresh empty profile.
8. **Disabled features**: no purchase or checkout, no WhatsApp sign-in option, the request screen shows the "coming soon" notice, no notification-permission prompt (Firebase off).
9. Rotation, large font size, dark mode, Kazakh locale for layout only (text unreviewed).

## 6. Backend alignment (for Jarvis)
- Alembic head on #56 is `20261206_0064`; the OTP branch adds `20261207_0065` (`mobile_users.phone_verified_at`, nullable). The mobile database must be at `0064` for #56; the OTP migration is not needed for December.
- `scripts/check_runtime_config.py` (this change) runs the startup validation without touching any service: run it with the target environment before restarting on a new release. On this branch it still demands FreedomPay settings in staging/production even though online payments are off; Jarvis to confirm the intended values.
- The OTP branch makes `PRIVACY_CONSENT_ACCEPTED_VERSIONS` mandatory at startup in staging/production. Do not deploy it before the approved value is set, or the API refuses to start.
- Receiver contract: sender treats a 409 as delivered only with body `{"status":"duplicate","idempotencyKey":<same key>}`; a 422 `payload_conflict` is a permanent failure (row `dead`, operator action via `--requeue-dead`). The sender already handles both; the CRM must return the duplicate body only for an identical event, and 422 for the same key with a different payload. No sender change is needed.

## 7. Catalog and brand separation
There is no brand column: the app shows every `is_active` branch from `GET /branches`. Run `backend/scripts/audit_catalog_readonly.sql` read-only (not executed by engineering; no database access here). The owner then deactivates any non-launch (legacy StarKids/Shymkent) branches in the admin panel; no row is deleted and no second app is created. Findings in code: seed branches, prices and contacts for `shymkent-*` load only in development builds (`allowsDevelopmentFixtures`); `HomeService` returns `city='Shymkent'` as a constant stub that the mobile app does not read; `lib/firebase_options.dart` still contains the placeholder iOS bundle id `com.example.starKidsMobile` (inert while Firebase is off; replace with the approved Firebase project before enabling push); backend defaults such as database name `star_kids` and `admin@starkids.kz` are rejected in staging/production by validation.
