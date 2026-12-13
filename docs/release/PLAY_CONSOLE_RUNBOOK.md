# Owner runbook: Google Cloud, Clerk, Play Console (Android first)

Do the steps in this order. Never paste a secret, keystore, password or client secret into chat, a ticket or git.
Dashboard labels change; if a label differs, use the nearest one and the linked official docs.
Official sources: Clerk Google social connection
https://clerk.com/docs/guides/configure/auth-strategies/social-connections/google ; Google Play testing requirements
https://support.google.com/googleplay/android-developer/answer/14151465 ; Play App Signing
https://support.google.com/googleplay/android-developer/answer/9842756

Fixed identifiers: Android package `kz.boombala.app`. The app signs in with Google, then exchanges the Clerk session at the backend.

## 0. Decide first (5 minutes)
- Play account type: **organization** accounts are exempt from the 12-testers/14-days rule; **personal** accounts created after 13 Nov 2023 need a closed test with at least 12 testers opted in for 14 continuous days before production access. For a 31 Dec 2026 demo from a personal account, closed testing must start by about 10 Dec.
- Production API host (HTTPS) and the hosted privacy policy URL must exist (see `PRIVACY_AND_DELETION_REQUIREMENTS.md`). Without them the release build refuses to start.

## 0.5 Platform requirements (verified 2026-12-13 against Google's pages; recheck before each upload)
- **Target API**: new apps and updates must target Android 16 (API 36); the 31 Aug 2026 date has passed ([Play Console Help](https://support.google.com/googleplay/android-developer/answer/11926878)). Flutter 3.44 sets `targetSdk 36`, `minSdk 24`, NDK 28.2.
- **16 KB page size**: apps with native code targeting Android 15+ must support 16 KB pages on 64-bit devices; updates that do not will be blocked from 1 Feb 2027 ([Android docs](https://developer.android.com/guide/practices/page-sizes)). NDK r28+ and AGP 8.5.1+ (we use 8.11.1) align by default; `extractNativeLibs=false` is set.
- **Personal accounts created after 13 Nov 2023**: closed test with at least 12 testers opted in for 14 continuous days before production access ([help](https://support.google.com/googleplay/android-developer/answer/14151465)).
- **versionCode** must exceed the last uploaded code. Set `EXPECT_MIN_VERSION_CODE` to it when building.
- `scripts/release/build_android_release.sh` now runs `scripts/release/check_android_platform.py` through `verify_release_binary.sh`: targetSdk >= 36, versionCode, 16 KB ELF alignment of arm64-v8a/x86_64 libraries (an APK is also zip-aligned). It was checked against a throwaway-key APK/AAB, `zipalign -c -P 16 4` and three negative fixtures. A real Play upload and a device run remain owner gates.
- The Firebase file `mobile_app/android/app/google-services.json` lists no Android OAuth client; the Google Android OAuth clients (upload and Play App Signing SHA-1) live in Google Cloud (step 3.5) and must exist before Google sign-in works from a Play build.

## 1. Upload key (your machine, offline)
Run once, keep the file and passwords in your password manager and an offline backup. Losing it needs a Play reset request.
```bash
keytool -genkeypair -v -keystore ~/boombala-upload.jks -alias upload \
  -keyalg RSA -keysize 2048 -validity 10000
```
Record the certificate fingerprints (`keytool -list -v -keystore ~/boombala-upload.jks -alias upload`): the **SHA-256** becomes `ANDROID_UPLOAD_CERT_SHA256` for the build, the **SHA-1** goes to Google Cloud. Tell the engineer only: keystore path, alias and the SHA-256 (not passwords). The build script reads `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` from your shell.

## 2. Play Console: create the app
1. Play Console -> Create app: name "Boom Bala", default language Russian, App (not game), Free, accept declarations.
2. Setup -> App signing: choose **Play App Signing** (default). On the first AAB upload Google holds the app signing key; your keystore is the upload key.
3. After the first upload, open Test and release -> App integrity -> App signing and copy the **SHA-1 of the app signing key certificate** and the **SHA-1 of the upload key certificate**. Both go to Google Cloud (step 3).

## 3. Google Cloud Console (one project for the app)
1. Create or select a project (APIs & Services).
2. OAuth consent screen (Google Auth platform -> Branding/Audience): app name Boom Bala, support email, authorized domain of the privacy page, privacy policy link. Set publishing status to **In production** (a "Testing" app only allows listed test users and tokens expire).
3. Scopes: only `openid`, `email`, `profile`. Do not add sensitive scopes.
4. Credentials -> Create OAuth client ID -> **Web application** ("Boom Bala Web / Clerk"). Add the redirect URI that Clerk shows you in step 4 (Clerk Dashboard -> SSO connections -> Google -> custom credentials). Save the Client ID and Client secret. The Client ID is `MOBILE_GOOGLE_SERVER_CLIENT_ID`. The secret goes only into Clerk.
5. Credentials -> Create OAuth client ID -> **Android**, three times (or one per fingerprint), package `kz.boombala.app`:
   - SHA-1 of the **upload key** (from `keytool -list -v`, or printed by the build script) for sideloaded and internal builds.
   - SHA-1 of the **Play app signing key** (from Play Console step 2.3) for builds installed from Play.
   - Optional: SHA-1 of your debug key for developer devices only.
   Android clients have no secret and are not placed in the app; they only authorise the package+signature.
6. If the iOS app is shipped later, create an iOS client (Bundle ID, Team ID); not needed for Android.

## 4. Clerk Dashboard (production instance)
1. Switch to the **Production** instance (not Development). Domains: the production domain you own.
2. Configure -> SSO connections -> Add connection -> Google -> enable **Use custom credentials**; paste the Web Client ID and secret from Google step 3.4 and copy the Authorized redirect URI Clerk shows back into the Google Web client.
3. Native applications: add the Android app (package `kz.boombala.app`) and, later, the iOS app (Team ID + Bundle ID). Enable the native API if the dashboard asks.
4. API keys: copy the **Publishable key** (`pk_live_...`). The backend needs the Secret key and Issuer/JWKS on the server only; do not send either to anyone.
5. Sessions: keep the default session lifetime; the backend verifies the Clerk JWT issuer and authorised parties (`CLERK_ISSUER`, `CLERK_AUTHORIZED_PARTIES`).
6. Attack protection/bot protection: leave defaults; if native sign-in is blocked by them in a device test, report the exact error code.

## 5. Build the AAB (engineer, on your machine or CI with secrets in the environment)
```bash
export MOBILE_API_BASE_URL=...            # https://<prod-api-host>/api/v1/mobile
export MOBILE_PRIVACY_POLICY_URL=...
export MOBILE_PRIVACY_CONSENT_VERSION=...  # approved by Legal, not "pending"
export MOBILE_CLERK_PUBLISHABLE_KEY=pk_live_...
export MOBILE_GOOGLE_SERVER_CLIENT_ID=...apps.googleusercontent.com
export ANDROID_KEYSTORE_PATH=~/boombala-upload.jks ANDROID_KEY_ALIAS=upload
export ANDROID_UPLOAD_CERT_SHA256=...      # from step 1; the build fails if the AAB is signed by anything else
read -s ANDROID_KEYSTORE_PASSWORD; read -s ANDROID_KEY_PASSWORD; export ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_PASSWORD
scripts/release/build_android_release.sh production
```
The script refuses http/placeholder hosts, a non-`pk_live_` key (staging requires `pk_test_`), non-boolean or enabled payment/OTP flags and a bundle whose signing certificate differs from `ANDROID_UPLOAD_CERT_SHA256`, runs analyze and tests, verifies the AAB signature, scans for dev-login/payment strings and writes `mobile_app/build/release-evidence-android-production.txt` (git SHA, AAB sha256, public upload-key fingerprints, no secrets). Bump `version:` in `mobile_app/pubspec.yaml` for every upload (versionCode must increase).
Request forms stay off in the built app until `MOBILE_REQUEST_FORMS_ENABLED=true` is set after CRM receiver acceptance. See `ANDROID_INTERNAL_TESTING_PACKAGE.md` for the internal-testing split (now vs after first upload).
Staging build: copy `docs/release/staging.defines.example`, use `staging` as the first argument and a `pk_test_` key and staging API.

## 6. Play Console: Internal testing
1. Test and release -> Testing -> Internal testing -> Testers: create a list with up to 100 emails (Google accounts) -> Save.
2. Create new release, upload the `.aab`, release name = version, release notes from `store/LISTING_TEXTS.md`. Save, review, **Start rollout to Internal testing**.
3. Copy the opt-in link; each tester opens it on the phone, accepts, installs from Play.
4. Run the physical device matrix (`DEVICE_QA_MATRIX.md`): Google sign-in, session restore after kill and reboot, onboarding, children, birthday request (one lead reaches the CRM inbox), account deletion, offline. Log pass/fail with device model and Android version.

## 7. Play Console: required declarations (App content)
Fill from `PRIVACY_AND_DELETION_REQUIREMENTS.md` and `STORE_READINESS.md`:
- Privacy policy URL. Data safety: collected name, email, phone, user IDs, children's names/dates of birth (user-provided), photos (optional avatar), app interactions, device or other IDs (push token only if Firebase is enabled); encrypted in transit; users can request deletion. Account deletion: in-app path (Profile -> Delete account) and the web URL.
- App access: provide a demo/test login if reviewers cannot sign in with their own Google account (owner creates a synthetic account; do not share credentials in chat).
- Ads: no. Content rating questionnaire: answers in `STORE_METADATA_DRAFT.md`. Target audience: **adults/parents (18+)**, not children; do not choose a Kids/Families program. Government/financial/health apps: no. News app: no.
- Store listing: texts from `store/LISTING_TEXTS.md` (Kazakh only after native review), icon 512, feature graphic 1024x500 (`store/graphics/`), at least 2 phone screenshots captured with `scripts/release/capture_play_screenshots.sh`.

## 8. Closed testing (if the 12-tester rule applies)
Create a Closed testing track, add at least 12 testers (a Google Group works), promote the tested AAB, and keep all 12 opted in for 14 continuous days. Then Dashboard -> "Apply for production". Production release and store submission only after you agree in chat.

## Owner minimum (what only you can do)
1. Play developer account (organization preferred) and app record. 2. Generate and back up the upload key. 3. Google Cloud: consent screen to production, Web client, Android clients with both SHA-1. 4. Clerk production: Google connection with custom credentials, native Android app, publishable key. 5. Provide HTTPS API host, hosted privacy and deletion pages, approved consent version, support contact. 6. Create tester list and a synthetic review account. 7. Approve catalog and Kazakh text. 8. Give go/no-go for production rollout.

## Status checklist (2026-12-13; update in place, do not copy elsewhere)
| Item | State | Owner |
|---|---|---|
| targetSdk 36, minSdk 24, NDK 28 16 KB alignment | verified on throwaway-key APK/AAB (PR #73) | done |
| Release script refuses placeholders, http, debug cert, wrong upload SHA-256 | in `build_android_release.sh` | done |
| versionCode above last Play upload (`EXPECT_MIN_VERSION_CODE`) | pubspec is `0.1.0+1`; bump before each upload | engineering |
| Upload key + Play App Signing, upload cert SHA-256 recorded | not created | owner |
| Google OAuth Android clients (upload + Play signing SHA-1), Web client ID | not created | owner |
| Clerk production instance, `pk_live_` key, `check_auth_config.py` clean | not created | owner |
| Privacy policy URL, consent version, data-safety form, content rating | not provided | owner/Legal |
| Account deletion URL for Play (web path) | depends on backend deletion PRs | owner/Jarvis |
| Closed test 12 testers x 14 days (personal account) or organization account | undecided | owner |
| Physical-device acceptance FL-P1-03 | protocol ready: `qa-evidence-auth-v2/ANDROID_DEVICE_ACCEPTANCE.md` on PR #62 | needs a phone |
| Production signing, upload, rollout | not started | owner gate |
