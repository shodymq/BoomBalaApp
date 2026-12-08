# Android V1 release profile check (2026-12-09)

Checked on a production-mode AAB built by `scripts/release/build_android_release.sh production`
with **throwaway** signing and hosts. That bundle is not for upload; the profile is
the same for the real build because only the environment values differ.

## Feature flags (forced or checked by the build script)

| Flag | Value in release | How it is enforced |
| --- | --- | --- |
| `MOBILE_APP_ENV` | `production` | fixed by the script; production refuses placeholder or local URLs and a non-`pk_live_` Clerk key |
| `MOBILE_ONLINE_PAYMENTS_ENABLED` | `false` | forced; the script exits if set to true; the verifier refuses payment-provider strings in the bundle |
| `MOBILE_WHATSAPP_OTP_ENABLED` | `false` | forced; the script exits if set to true |
| `MOBILE_FIREBASE_ENABLED` (push) | `false` | default; Firebase is not initialized from Dart, the notification prompt and profile toggle are hidden |
| `MOBILE_REQUEST_FORMS_ENABLED` | `false` | default; `true` needs `LEAD_INTAKE_ACCEPTANCE_REF` (see `REQUEST_FORMS_ENABLEMENT.md`) |
| `MOBILE_DEV_LOGIN_ENABLED` | absent | the verifier refuses dev-login endpoints in the bundle; dev login also needs a debug build |

Verifier result: `RESULT: PASS (android, production)`.

## Manifest (merged release manifest)

- `allowBackup=false`; not debuggable; no cleartext traffic flag (cleartext is
  off by default for the target SDK).
- **Changed in this round:** `firebase_messaging_auto_init_enabled=false`.
  `google-services.json` (project `boom-bala-production`) is compiled in, and
  FCM by default creates a registration token at launch even when the Dart
  code never touches push. Now a token is created only by the existing
  `PushTokenController` → `getToken()` path, i.e. only when push is enabled
  and allowed. No Firebase Analytics dependency is present.
- Permissions declared by plugins: `INTERNET`, `ACCESS_NETWORK_STATE`,
  `POST_NOTIFICATIONS` and `c2dm RECEIVE` (firebase_messaging; never requested
  while push is off), `USE_BIOMETRIC` / `USE_FINGERPRINT` /
  `USE_CREDENTIALS` / `CREDENTIAL_MANAGER_SET_ORIGIN` (sign-in and secure
  storage plugins; install-time, no prompt), `WAKE_LOCK`. List them as they are
  in the Play Data safety form. Do not claim "no permissions".

## Version

`pubspec.yaml` `0.1.0+1`, so `versionCode 1`. Every Play upload needs a higher
`versionCode`; bump `+N` for each uploaded build, including rejected ones.

## Not covered here

The backend side of the payment flag and lead intake in production (owner:
Antigravity / Jarvis), and a device run of the release build against a real
API (blocked: no production or staging Clerk instance or API host available).
