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
| Retry after backend restart | Superseded: see Re-test below |
| Invalid credentials: neutral "Неверный номер или пароль" | PASS |
| Rate limit: countdown message, button disabled | PASS |
| Account deletion (confirm checkbox, password re-entry, success screen) | PASS |
| Deleted account can no longer log in | Superseded: see Re-test below |

Screenshots: `qa-evidence-optionA-2026-12-14/` (numbered in flow order).

## Re-test on separate fresh accounts (2026-12-15, RC 4502136 + harness fixes)
Root cause of the earlier "restart" and "401 on the live account" results: the harness regenerated its phone-lookup key on every
start (`token_bytes(32)`), so after any restart every stored credential's lookup digest stopped matching and all phone logins
returned `invalid_credentials`; `start.sh` also wiped the run dir and the checkpoint journal could not be reopened. It was a
harness defect, not a lockout and not an app defect. Fixed in `docs/release/harness/` (key persisted, `resume=True` journal).

| Check (fresh accounts, API; control account logs in before AND after) | Result |
|---|---|
| Control login before; victim login before | PASS |
| Victim deletes (reauth + DELETE) -> `deleted/completed` | PASS |
| Deleted account: password login 401; key-login 401; old access token 401 | PASS |
| Control account login and token still valid after the deletion | PASS |
| Rate limit: 429 after 3 wrong attempts, Retry-After 47s, correct password also blocked while limited, recovers after the window | PASS |
| Restart persistence (new accounts, harness restarted): password login, key resume, pre-restart access token, refresh token | PASS (after limiter reset) |
| In-app: log in on emulator, restart backend, cold-start app -> session kept (screenshots 20-21) | PASS |
| Another account behind the same client IP during one account's rate-limit window | FAIL/OPEN: got 429 too. IP-level bucket; Jarvis to confirm design (shared mobile NAT risk) |

## E2E failures root-caused (real backend, harness e58838d)
| Case | Cause | Class |
|---|---|---|
| revoke-others (`DELETE other`) | Shared rate-limit counters across cases; setUp calls `/__e2e/reset-limits` which the harness lacked. Passes in isolation. | harness |
| 503 outage | Needs `/__e2e/outage`, which the harness lacked. Added: makes the real checkpoint authority raise its own `V2AuthorityUnavailable`. Now passes. | harness |
| syncSession | Test asserted `changePassword == false`, true only for an older harness binding. Now asserts the capability is explicit. Passes. | stale test |
| key rotation | `get_handle_rotation_checkpoint` raises `feature_unavailable` in the accepted backend binding: rotation is not wired. Test now skips with that reason. | backend capability gap (J) |
| `/me/sessions/revoke-others` (profile_a_full) | `get_bulk_session_checkpoint` raises `feature_unavailable`: not wired in the binding. Client surfaces the error, never fakes success. | backend capability gap (J) |

After the fixes all three E2E files run green against the harness except the two backend-capability cases (skip / J decision).

## Notes and findings
1. Not run on device: child add with guardian consent (harness has no child-consent support; the client does not simulate success).
2. Copy defects found and fixed: key-login helper, password-info dialog and delete-account list mentioned Google/Apple;
   now gated on `socialAuthEnabled` (tests added).
3. The security center shows "sign out other devices" whenever other sessions exist, not by a server capability. On a backend
   without bulk revoke it fails with an error. Either J wires it or we hide it before the RC (open item).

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
