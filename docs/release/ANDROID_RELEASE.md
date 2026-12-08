# Android-first release (Google Play), target: working app presented on 31 December 2026

Online payments are off, the redesign is unchanged, iOS is untouched. Nothing was submitted or deployed.

## Verified on the current integration branch
- `flutter analyze`: no issues. `flutter test`: 402 pass.
- Release App Bundle builds: `flutter build appbundle --release` with production defines and a **throwaway** upload key (66.5 MB). applicationId `kz.boombala.app`, targetSdk 36, minSdk from Flutter, label "Boom Bala".
- No signing fallback: without `ANDROID_KEYSTORE_PATH/PASSWORD`, `ANDROID_KEY_ALIAS/PASSWORD` the production build fails.
- Permissions in the release manifest: INTERNET, POST_NOTIFICATIONS, WAKE_LOCK, ACCESS_NETWORK_STATE, biometric/credential (from sign-in libraries), FCM receive. No location, contacts, camera, storage or phone permissions.
- Scan of `libapp.so`: no dev-login, QA fixtures, Kaspi/FreedomPay strings. The only hits for "localhost"/"127.0.0.1" are the guard that makes a production build refuse such an API URL.
- The inert `starkids://payments` intent filter was removed from `AndroidManifest.xml` (payments are off; the Dart handler and tests stay).

## Owner steps in order (Play Console)
1. Create the Google Play developer account (organization account preferred). **Check the current testing requirement for your account type**: personal accounts created recently must run a closed test with a minimum number of testers for 14 continuous days before production access. If it applies, the closed test must start by about 10 December to leave room for review before 31 December.
2. Generate the **upload keystore** (keep offline, back up two copies, never commit): `keytool -genkeypair -v -keystore boombala-upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000`. Enrol in Play App Signing.
3. Google Cloud / Clerk: production Clerk publishable key, Google OAuth server client ID, and an Android OAuth client with the **Play App Signing SHA-1** (from Play Console, App integrity) and the upload key SHA-1.
4. Hosted privacy policy URL and approved consent version; web account-deletion URL (Play requires a link outside the app as well as in-app deletion, PR #53).
5. Build: `flutter build appbundle --release $DEFS` with the production defines from `RELEASE_BUILD_RUN.md` and the four `ANDROID_*` variables. `MOBILE_FIREBASE_ENABLED=true` only when the production Firebase project and APNs/FCM setup are approved; push stays off otherwise.
6. Upload to **Internal testing**, install on at least two physical phones, run the matrix in `DEVICE_QA_MATRIX.md` (Google sign-in, session restore, birthday request reaching a manager, account deletion, no purchase UI).
7. Store listing, from `STORE_METADATA_DRAFT.md`: Russian and Kazakh texts (Kazakh needs native review), screenshots from a release build, icon 512 px, feature graphic 1024x500.
8. Policy forms:
   - **Data safety**: collected and linked to the user: name, email, phone, user ids, children's names and birth dates, optional photo, request details, purchase/visit history, push token and device info. Not collected: location, contacts, payments. Data is encrypted in transit; deletion is available in app and on the web. Final answers need Legal.
   - **Content rating** questionnaire; **target audience**: parents/adults (do not select children or Families).
   - **Account deletion** declaration with the web link.
   - Ads: none. App access: provide a demo/reviewer account with sample data.
9. Promote Internal -> Closed -> Production only after the owner approves each step.

## Blocking items for 31 December (all on the owner or ops side)
1. Developer account and (if applicable) the 14-day closed test.
2. Clerk production, Google client IDs, privacy policy URL, deletion web link.
3. Staging then production backend with approved catalog (`PRODUCTION_CATALOG.md`) and the CRM receiver (`BIRTHDAY_REQUEST_TO_CRM.md`). Without the receiver, publish without the birthday request form (call/WhatsApp only).
4. Real-device proof of Google sign-in. Apple/iOS follows after Android; nothing was removed.
5. Merge approval for #56 (including #53) and production migrations `20261125_0063`, `20261206_0064`.

## Hardening added
`allowBackup=false`, `fullBackupContent=false` and `data_extraction_rules.xml` exclude all app data from cloud backup and device transfer, so Keystore-bound tokens are never restored onto another device (which would break session restore). The release APK is not debuggable. Cleartext HTTP is off by default for targetSdk 36 and the production build already refuses a non-HTTPS API URL.

## Physical-device test script (nobody has run it; needs a phone and the owner's test Google account)
```bash
adb devices                                   # phone listed as "device"
adb install -r app-release.apk                # release build signed with the upload or test key
adb shell am start -n kz.boombala.app/com.example.star_kids_mobile.MainActivity
adb logcat -s flutter:V AndroidRuntime:E      # watch for crashes while testing
```
1. First launch: onboarding, consent screen shows the privacy link; sign in with Google; parent profile, add a child.
2. Session persistence: swipe the app away (`adb shell am force-stop kz.boombala.app`), reopen: still signed in. Airplane mode, reopen: cached state or a clear offline message, no crash. Wait for access-token expiry (or revoke on the server) and open tickets/loyalty: refreshes silently.
3. Sign out, reopen: back at sign-in. Sign in again with the same account: same profile.
4. Birthday request: submit with a dropped connection, then retry: one request only (idempotency); with the CRM receiver live, a manager is alerted.
5. Account deletion: Profile, Delete account, re-authenticate: the account is gone, sign-in creates a fresh empty account, the request history is empty.
6. Prices and rules for each branch match `PRODUCTION_CATALOG.md`; there is no purchase or payment UI anywhere.
7. Record device model, Android version and result per step in `DEVICE_QA_MATRIX.md`. Two devices minimum, one low-end.
