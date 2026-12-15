# Final RC and signing checklist — Android V1 Closed Testing (Option A)

Scope is frozen: local phone+password + recovery key, current stable UI, family/child profiles with approved guardian
consent. Social auth, OTP, online payments, push, request forms stay OFF. No redesign. No merge, no upload without a
scoped owner GO. Passwords are never typed into GitHub, chat or any file; only the owner types the keystore password.

Legend: [x] done and evidenced · [ ] open · owner = Owner · J = Jarvis · A = Antigravity · C = Claude (client)

## 1. Code state (C)
- [x] RC branch `claude/closed-testing-rc`; last evidenced SHA is in the Issue #11 comment. Build only from a pushed SHA.
- [x] `flutter analyze` clean; full `flutter test` green (E2E skipped without `E2E_BASE_URL`).
- [x] Sign-in method guard: production/staging build fails unless social or phone+password is enabled.
- [x] No Google/Apple wording when social auth is off (gate, recovery dialog, key-login, delete-account).
- [x] No runtime font fetching (bundled fonts); no Clerk/Google calls observed in emulator egress capture.
- [ ] Version: bump `pubspec.yaml` versionCode above the last Play upload (`EXPECT_MIN_VERSION_CODE`).
- [ ] Wire the approved adult/guardian consent contract when J publishes it (client must not simulate success).

## 2. Backend / environment (J) — blocks the signed-build acceptance
- [ ] Canonical HTTPS URL and `phoneV2` capabilities (registration, login, resume, passwordReauth, changePassword, deleteWithPassword = on; recovery/verification/OTP = off).
- [ ] Persistent lookup/session secrets (a regenerated lookup key orphans every credential — this was the harness restart bug).
- [ ] Backup/restore + restart persistence proof on the target (login, key resume, live tokens, refresh survive a restart).
- [ ] Rate limit keyed so that one user's failures do not lock other users behind the same IP/NAT (observed in harness: other accounts got 429 during an unrelated account's limit window). Confirm design.
- [ ] Wire or explicitly keep OFF: recovery-key rotation and "sign out other devices" (both return `feature_unavailable` in the accepted binding). Client fails safely (no fake success); decide to ship hidden or wire.
- [ ] Child consent validation (`422 child_consent_version_not_accepted`, append-only events, `409 consent_outdated`).
- [ ] Monitoring receipt; existing site/CRM untouched.

## 3. Release build configuration (C prepares, Owner runs)
Required dart-defines for the signed build (no secrets in the repo):
`MOBILE_APP_ENV=production`, `MOBILE_API_BASE_URL=<https canonical>`, `MOBILE_PRIVACY_POLICY_URL`, `MOBILE_PRIVACY_CONSENT_VERSION`,
`MOBILE_CHILD_CONSENT_VERSION`, `MOBILE_SOCIAL_AUTH_ENABLED=false`, `MOBILE_PHONE_PASSWORD_V2_ENABLED=true`, delete-account URL,
`MOBILE_FIREBASE_ENABLED=false` unless owner decides otherwise; no Clerk/Google ids.
- [ ] Consent versions in the build equal the versions the target backend accepts (harness used `v1-e2e`; production must not).
- [ ] `build_android_release.sh` passes its own guards (HTTPS, no localhost, no dev bypass, social/phone consistency).

## 4. Signing (Owner only)
- [ ] Upload key at `~/BoomBalaKeys/boombala-upload.jks`, alias `upload`; a backup exists in a second safe place.
- [ ] Run `scripts/release/owner_build_android.sh production` locally; type the keystore password only at the hidden prompt.
- [ ] Compare the printed upload-certificate SHA-256 with the value recorded at key creation.
- [ ] Play App Signing enrolled; record the Google app-signing SHA-256 (informational).
- [ ] The script's `verify_release_binary.sh` passes (package `kz.boombala.app`, targetSdk, 16 KB, permissions, no dev bypass strings).

## 5. Acceptance on the final signed RC (C + A)
- [ ] Repeat critical flows against the HTTPS target on the owner-signed build: register, login, key recovery, cold-start restore, password change, logout, deletion + live control login, invalid credentials, rate limit, offline/retry.
- [ ] Physical Android device pass (at least one low-end and one current device).
- [ ] Child add with approved guardian consent (after J contract); denied without consent/capability.
- [ ] Egress: no Clerk/Google auth/fonts requests from the signed build (proxy capture on device).
- Local evidence already collected (synthetic harness): `ANDROID_EMULATOR_ACCEPTANCE_OPTIONA_2026-12-14.md` and `harness/README.md`.

## 6. Play Console (Owner/legal) — see PLAY_CONSOLE_OWNER_ACTIONS_2026-12-14.md
- [ ] Approved RU/KK privacy policy, terms and consents; public deletion path + operator; storage/processor facts.
- [ ] Data Safety form and store listing consistent with what the build really does (no social, no payments, child data with consent).
- [ ] Closed-testing track, tester list, release notes; submit only on scoped owner GO.

## 7. GO / NO-GO
GO to submit only when sections 2–6 are all [x] with evidence. A rehearsal GO is not a Closed Testing GO.
