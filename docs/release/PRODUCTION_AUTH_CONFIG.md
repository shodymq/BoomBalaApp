# Production Google / Clerk auth configuration (Android V1)

Owner dashboard steps are in `PLAY_CONSOLE_RUNBOOK.md` §3–4; the upload key is
in `ANDROID_UPLOAD_KEY.md`. This page is the single list of **which value goes
where**, plus how to check that the app and the backend agree.

V1 sign-in: Google (native) → Clerk production instance → backend exchanges
the Clerk session for its own session. WhatsApp OTP stays **off**
(`MOBILE_WHATSAPP_OTP_ENABLED=false`; `WHATSAPP_OTP_LINKED_ACCOUNT_SIGN_IN`
must stay disabled). Dev login is not compiled into release builds (the build
verifier checks this).

## Values

| Value | Created in | Goes to | Secret? |
| --- | --- | --- | --- |
| Google OAuth **Web** client ID | Google Cloud → Credentials | app build `MOBILE_GOOGLE_SERVER_CLIENT_ID`; Clerk → Google SSO (custom credentials) | no |
| Google Web client **secret** | Google Cloud | Clerk → Google SSO only | **yes** |
| Google **Android** client (upload key SHA-1) | Google Cloud, package `kz.boombala.app` | nowhere else (authorises package + signature) | no |
| Google **Android** client (Play app-signing SHA-1) | Google Cloud, after the first Play upload | nowhere else | no |
| Clerk publishable key `pk_live_…` | Clerk production → API keys | app build `MOBILE_CLERK_PUBLISHABLE_KEY` | no |
| Clerk secret key `sk_live_…` | Clerk production → API keys | backend `CLERK_SECRET_KEY` | **yes** |
| Clerk issuer `https://<frontend API host>` | Clerk production → API keys / domains | backend `CLERK_ISSUER` (`CLERK_JWKS_URL` optional) | no |
| Allowed `azp` values | see "Risk" below | backend `CLERK_AUTHORIZED_PARTIES` | no |
| Privacy policy URL, consent version | owner / legal | app build `MOBILE_PRIVACY_POLICY_URL`, `MOBILE_PRIVACY_CONSENT_VERSION`; backend `PRIVACY_CONSENT_ACCEPTED_VERSIONS` | no |
| API base URL | infra (Jarvis) | app build `MOBILE_API_BASE_URL` | no |

Secrets live only in the backend secret store and in Clerk. Nothing above is
committed. The app build needs no secret except the keystore password.

## Consistency check (before the AAB build and the backend deploy)

Run with the real values in the environment (the script never prints them):

```bash
python3 scripts/release/check_auth_config.py --online
```

It fails when: the key is not `pk_live_` or points to a Clerk development
instance; the backend `CLERK_ISSUER` is on a different Clerk instance than the
app key; the JWKS URL is on another host; `CLERK_AUTHORIZED_PARTIES` is
empty; the secret key is not `sk_live_`; the Google ID is not a Web client
ID; or (with `--online`) the issuer's JWKS cannot be fetched.
`build_android_release.sh` separately checks the app-side values again.

## Risk to verify before closed testing: `azp` from the native app

The backend (`clerk_verifier.py`) rejects a Clerk session token whose `azp`
claim is not in `CLERK_AUTHORIZED_PARTIES`, and the production config
requires that list to be non-empty. Clerk sets `azp` from the Origin of the
request that created the token. The app uses the native `clerk_flutter` SDK,
which may not send a browser Origin. If the token then has no `azp`, **every
production sign-in would fail** with "authorized party is not allowed".

This has not been verified: no production or staging Clerk instance was available. Required check (backend
owner, Jarvis): on the first device sign-in against the real instance, read
the backend log for the exchange endpoint. If sign-in is refused for `azp`,
decide on the backend side how native tokens are accepted (for example an
explicit allowlist value or a rule for tokens without `azp`). That is a
backend auth decision and is not changed in this client PR.

## Device acceptance (closed-testing build)

1. Install from the Play internal/closed track (app-signing key in use).
2. Sign in with Google → onboarding appears for a new account → finish.
3. Kill and reopen: still signed in.
4. Sign out, sign in again: the same account, no duplicate profile.
5. Account deletion: re-confirm with Google → account is gone; a new sign-in
   starts a fresh onboarding.
6. If Google sign-in shows `DEVELOPER_ERROR` (code 10): the SHA-1 of the key
   that signed the installed build is missing from the Google Android
   clients (most often the Play app-signing SHA-1).
