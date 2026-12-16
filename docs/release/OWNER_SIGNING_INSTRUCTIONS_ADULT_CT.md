# Owner: sign the Adult Closed Testing AAB locally

Run on **your own Mac**, in your own Terminal. The keystore password is typed at a hidden prompt and
is never written to a file, printed, or sent to anyone (GitHub, chat, agents).

## Before you start (all three must be true)
1. The public legal routes answer HTTP 200 (Terms RU/KK, privacy RU/KK, delete-account):
   ```bash
   scripts/release/check_legal_urls.sh
   ```
   Any `FAIL` line means a page is not live yet: do not build the store AAB.
2. You have the real HTTPS API base URL (ends with `/api/v1/mobile`) from Jarvis and the
   **Consent A version** from the final Legal manifest.
3. Your existing upload keystore is at `~/BoomBalaKeys/boombala-upload.jks` (alias `upload`), mode 600,
   outside the repository. Other path/alias: export `ANDROID_KEYSTORE_PATH` / `ANDROID_KEY_ALIAS` first.

## The command
```bash
git fetch origin && git checkout --detach <FINAL_COMMIT_SHA_FROM_ISSUE_11>
MOBILE_API_BASE_URL="https://<real-api-host>/api/v1/mobile" \
scripts/release/owner_build_android.sh production
```
Already pre-filled from `scripts/release/adult_ct_release.env`: privacy/terms RU+KK URLs, delete-account URL,
Terms version `2.4-adult-ct-terms-1`, Consent A version `2.4-adult-ct-consent-a-1`. Before building run
`scripts/release/check_legal_urls.sh`: every route must be HTTP 200 (privacy and consent routes were still 404 at the last check). Edit that file (and commit) if Legal changes a route or version, never
by hand-typing different values at build time.

The script asks, in order: keystore password (hidden) → shows the certificate SHA-256 from the keystore
and asks `yes` only if it equals the one you recorded when the key was created → last uploaded
`versionCode` (type `0` for the first upload).

## What it enforces
- https URLs only; refuses example/localhost/placeholder hosts and draft/pending consent versions.
- Adult scope lock: family, request forms, Firebase/push, loyalty, social auth, avatar upload and online
  payments must be off (the build aborts otherwise).
- Bundle is signed by exactly your keystore certificate; applicationId `kz.boombala.app`, not debuggable,
  targetSdk 36, versionCode above the last upload, 16 KB page-size alignment, no dev-login/payment strings.

## Result
- `mobile_app/build/app/outputs/bundle/release/app-release.aab`
- `mobile_app/build/release-evidence-android-production.txt` (no secrets) and `release-verify-android-production.txt`

Send back only: the **SHA-256 of the AAB** (`shasum -a 256 …/app-release.aab`) and the evidence file.
Never send the keystore, its password, or screenshots of the password prompt.
Nothing is uploaded by the script. Upload to Play Console is a separate step (`docs/release/PLAY_CONSOLE_RUNBOOK.md`).
