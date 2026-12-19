# Star Kids Mobile App

Flutter client for parents.

## Local development

Run the app with the Clerk publishable key passed through the Flutter
dart-define that the app reads:

```bash
flutter run --dart-define=MOBILE_CLERK_PUBLISHABLE_KEY=pk_test_ZnVua3ktc2Vhc25haWwtOTcuY2xlcmsuYWNjb3VudHMuZGV2JA
```

Social sign-in also requires the Google client defines used by the native
gateway (`MOBILE_GOOGLE_SERVER_CLIENT_ID`, plus the iOS client and reversed
client ID on iOS). On iOS, enable Sign in with Apple for the app target and
configure the Apple connection in Clerk; the app passes the native Apple ID
token to the same Clerk exchange endpoint.

The backend Clerk secret stays backend-only. Configure these backend variables
locally with placeholder-free values in your private environment:

```bash
CLERK_SECRET_KEY=private-value
CLERK_ISSUER=https://your-instance.clerk.accounts.dev
CLERK_JWKS_URL=https://your-instance.clerk.accounts.dev/.well-known/jwks.json
CLERK_AUTHORIZED_PARTIES=your-mobile-client-azp
```

## Current foundation

- app shell
- route map
- theme
- environment config
- core infrastructure placeholders
- first feature slice structure for `branches`

## Initial slice order

1. onboarding
2. branch selection
3. home
4. branch details
5. birthdays request flow

## Local dev login (debug builds only)

For visual QA of signed-in screens without Clerk or SMS. It reuses the existing
backend `POST /api/v1/mobile/auth/dev-login` (see
`docs/architecture/DEV_LOGIN_LOCAL_V1.md`) and the normal `MobileSession`
(refresh, logout and restore are unchanged).

Client conditions, all required: debug build, `--dart-define=MOBILE_DEV_LOGIN_ENABLED=true`,
`MOBILE_APP_ENV=development`, and an `http` loopback `MOBILE_API_BASE_URL`
(`localhost`, `127.0.0.1`, `10.0.2.2`). See `AppEnvironment.isDevLoginAvailable`.
Release builds contain none of this code. The server has its own guard
(`APP_ENV`, `DEV_LOGIN_ENABLED`, allowed CIDR) and rejects staging/production.

```bash
# 1. isolated local backend + synthetic data (never a shared or production DB)
cd backend && python scripts/seed_local_qa_data.py
APP_ENV=development DEV_LOGIN_ENABLED=true python scripts/issue_dev_login.py --phone +77000000001
# 2. app
flutter run --dart-define=MOBILE_DEV_LOGIN_ENABLED=true \
  --dart-define=MOBILE_API_BASE_URL=http://127.0.0.1:8100/api/v1/mobile
```

On the auth screen tap "Dev-вход (локально)", enter the phone and paste the
`verification_id=` / `credential=` lines. The credential is single-use and
expires after the configured TTL; nothing is stored.

Debug-only note: `MobileAuthSessionStorage` uses a 100 ms Keychain read timeout in
debug builds (2 s otherwise), so on a cold start the first Home requests can show
"sign in" error states until you tap Retry. Release builds are not affected.
