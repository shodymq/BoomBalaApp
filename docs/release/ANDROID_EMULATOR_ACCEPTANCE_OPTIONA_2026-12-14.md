# Android emulator acceptance — Option A (local phone+password only)

Date: 2026-12-14/15. Synthetic data only. Non-production build. Local backend only.
Not a substitute for acceptance on the real HTTPS target or an owner-signed release build.

## Environment
- Emulator: Android (headless), 1080x2400, debug APK, flavor qa.
- Build flags: `MOBILE_APP_ENV=qa`, `MOBILE_API_BASE_URL=http://10.0.2.2:8795/api/v1/mobile`,
  `MOBILE_PRIVACY_CONSENT_VERSION=v1-e2e`, `MOBILE_SOCIAL_AUTH_ENABLED=false`,
  `MOBILE_PHONE_PASSWORD_V2_ENABLED=true`. No Clerk key, no Google client id, Firebase off.
- Backend: be14 harness (commit e58838d), APP_ENV=test, Postgres 17 + Redis, port 8795.
  Production HTTPS guards are untouched; HTTP is accepted only because env is not production.
- `MOBILE_APP_ENV=development|test` shows seed fixtures without auth, so `qa` is required for auth acceptance.

## Results
| Flow | Result |
|---|---|
| Gate shows only "phone + password", no Google/Apple/Clerk entry | PASS |
| Registration + consent enforcement + onboarding | PASS |
| Account key shown once at registration | PASS (FLAG_SECURE blocks screenshot; read via accessibility tree) |
| Cold-start session restore | PASS |
| Change password (neutral error on wrong current password) | PASS |
| Logout; old password refused; new password works | PASS |
| Recovery by account key + current password | PASS |
| Network failure at cold start (backend down): session kept, retry screen | PASS |
| Retry after backend restart | SEE NOTE 1 |
| Invalid credentials: neutral "Неверный номер или пароль" | PASS |
| Rate limit: countdown message, button disabled | PASS |
| Account deletion (confirm checkbox, password re-entry, success screen) | PASS |
| Deleted account can no longer log in | NOT PROVEN: API returns 401, but the live account also returned 401 (note 2), so this does not discriminate |

Screenshots: `qa-evidence-optionA-2026-12-14/` (numbered in flow order).

## Notes and findings
1. After restarting the harness backend the stored session was rejected ("Вход завершён. Войдите снова.").
   This is expected for this harness (restart rotates server-side state); it is not evidence about production restarts.
   Not independently verified: session survival across a plain network outage without a backend restart.
2. After the 14-attempt rate-limit run, a later correct-password login for the same live phone returned 401 both
   in the app and via API, although key-login with the same password had worked earlier. Likely an account/phone
   lockout window; not root-caused. Needs a re-test on a fresh account after the cooldown. Do not treat as PASS.
3. Copy defects found (Option A shows Google/Apple wording): key-login helper text and password-info dialog
   (fixed in this branch, gated on `socialAuthEnabled`); delete-account list item "вход через Google/Apple"
   (to fix separately).
4. Not run on device: child add flow with guardian consent. The harness backend has no child-consent support;
   the client must not simulate success. Jarvis must supply the server contract.
5. Real-backend E2E suite: some cases fail (syncSession capability, key rotation, revoke-others, 503 outage)
   and are not root-caused; likely harness capability gaps (`feature_unavailable`).

## Network egress
`emulator -tcpdump` capture over the session (guest-side external traffic) contains only 78 packets. DNS queries seen:
`connectivitycheck.gstatic.com`, `www.google.com`, `*.metric.gstatic.com` (Android OS connectivity checks / Private DNS).
No `clerk.*`, no Google OAuth/accounts hosts, no `fonts.googleapis.com` / `fonts.gstatic.com` lookups or connections.
Limits: the capture started at headless boot, and traffic to the host backend (10.0.2.2) is not in it, so this shows the
absence of external lookups, not a full request log. App-level proof of no Clerk/Google/font calls still rests on the
code guards and widget tests; `grep` of the release binary is done by `verify_release_binary.sh`.

## Still required
- Repeat critical flows on the Jarvis HTTPS endpoint with the owner-signed release build.
- Physical Android device pass.
- Guardian-consent child flow once the server contract exists.
