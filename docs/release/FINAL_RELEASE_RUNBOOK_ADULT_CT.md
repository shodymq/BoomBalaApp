# Final release runbook, Adult Closed Testing (Android)

Applies to the owner-signed AAB built from the accepted RC. No new features, no redesign.
Trigger: Jarvis posts in Issue #11 (a) working HTTPS API base URL, (b) reviewer account (credentials go to the owner out of band, never into the issue).

## A. Owner command sequence (HTTPS URL to AAB)
```bash
cd <repo>                                   # BoomBalaApp checkout
git fetch origin && git checkout --detach <FINAL_SHA_FROM_ISSUE_11>
scripts/release/check_signing_env.sh        # read-only, prints no secrets: all lines "ok"
scripts/release/check_legal_urls.sh         # all 7 routes HTTP 200
curl -sS -o /dev/null -w '%{http_code}\n' "https://<api-host>/api/v1/mobile/health"   # route per Jarvis; expect 200 over valid TLS
MOBILE_API_BASE_URL="https://<api-host>/api/v1/mobile" scripts/release/owner_build_android.sh production
#   prompts: keystore password (hidden) -> confirm SHA-256 of upload cert -> last uploaded versionCode
scripts/release/data_safety_static.sh mobile_app/build/app/outputs/bundle/release/app-release.aab
shasum -a 256 mobile_app/build/app/outputs/bundle/release/app-release.aab
```
Send back: AAB SHA-256, `mobile_app/build/release-verify-android-production.txt`, `release-evidence-android-production.txt`, `data-safety-static.txt`, and the AAB itself for the smoke run. Never send the keystore, password or the `.env` with secrets.
Stop and report if any step prints FAIL. The temporary QA key (`throwaway/t.jks`) must never be used for the store.

## B. Final Android smoke scenario (signed build on a clean device or emulator)
Install: `bundletool build-apks --mode=universal` with the owner key (or `adb install` of an APK produced from the same AAB), `adb shell pm clear kz.boombala.app` first. Record the screen. Language RU, then repeat 4 and 11 in KK.

1. Cold start: no crash, no permission dialog (notifications must NOT be requested).
2. Welcome/onboarding: Terms + Consent A + Privacy links open the 200 pages, versions `2.4-adult-ct-terms-1`, `2.4-adult-ct-consent-a-1`, `2.4-adult-ct-privacy-1`.
3. Registration is blocked until consents are ticked; adult-only wording; no birthday/child/family fields.
4. Register a NEW test account (phone + password) on the target; recovery key shown and must be acknowledged.
5. Home / Prices / Birthdays / Profile tabs open; no Family, Loyalty, QR, Payments, Social, Notifications toggle, avatar camera badge, Requests section.
6. Log out, log in with phone + password: success. Wrong password: clear error, no crash.
7. Kill the app, relaunch: session restored (or login screen) without error.
8. Reviewer account: log in with the supplied credentials, repeat 5, confirm it persists (no expiry/reset on relaunch).
9. Password recovery with the recovery key (new test account): reset works, old password rejected.
10. Delete account in app: confirmation, success, login with deleted credentials fails; `/delete-account` page matches.
11. Airplane mode: friendly offline error, no crash. KK pass over screens 2, 5, 10.
12. Back button and rotate/background-resume on each tab: no crash.
Pass criterion: all 12 green on a physical Android device (FL-P1-03); emulator run is supporting evidence only.

## C. SDK and network check for Data Safety
1. Static: `scripts/release/data_safety_static.sh <aab>` (permissions via `verify_release_binary.sh`). Expect: no ads/analytics/crash/attribution/payment SDK markers; Firebase messaging library present but disabled (`MOBILE_FIREBASE_ENABLED=false`, no token, no POST_NOTIFICATIONS); embedded hosts limited to the API host and `boombala.kz` legal pages.
2. Runtime: `scripts/release/data_safety_egress.sh <avd> egress.pcap` (emulator `-tcpdump`), run smoke steps 1-10, press Enter. Expect DNS/SNI only for the API host (browser opens of legal pages add `boombala.kz`). Any other name (Google, Firebase, Unsplash, fonts, analytics) is a finding. Attach the printed lists.
3. Declare in Data Safety only what the capture and the backend confirm (phone number, account credentials hash/recovery key on server, technical logs per Legal Batch 2); retention/recipients per Legal, not guessed.

## D. Release evidence checklist for Antigravity
- [ ] FINAL_SHA and that it equals the SHA the AAB was built from (`release-evidence-*.txt`)
- [ ] AAB SHA-256 (owner-reported) matches the file smoke-tested
- [ ] applicationId `kz.boombala.app`, versionCode > last uploaded, targetSdk 36, not debuggable, minSdk 24
- [ ] Signed by the upload certificate (SHA-256 equals owner-recorded value); not the QA key `C2:29:B3:A3`
- [ ] 16 KB page-size alignment PASS
- [ ] Merged manifest: no POST_NOTIFICATIONS, no c2dm RECEIVE, no CAMERA/storage/location/contacts/SMS, no AD_ID
- [ ] No dev-login/bypass, Kaspi/Freedom, Clerk key strings; `MOBILE_APP_ENV=production`
- [ ] API host is https, real, not example/localhost; legal URLs 7x HTTP 200, versions match Legal manifest
- [ ] Feature flags all false (build script lock; `ALLOW_BEYOND_ADULT_CT` unset)
- [ ] Data Safety static report + runtime egress report attached, only expected hosts
- [ ] Smoke 12/12 on device, reviewer account persistent, deletion verified server-side
- [ ] Store screenshots (8 files RU/KK) match this build; Play Console App Access credentials filled by owner
- [ ] Open items acknowledged: KK native review, photo rights, `POST_NOTIFICATIONS` decision (resolved: removed)
