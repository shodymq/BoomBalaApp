# Local Option A acceptance harness (DEV ONLY, synthetic data, APP_ENV=test)

Wraps the backend repo's own `ProfileABinding` rehearsal (be14 @ e58838d). No dependency overrides, no response rewriting.
Loopback only; refuses to start unless `APP_ENV=test` and DB/Redis are 127.0.0.1. Never for production.

Changes vs the first version (root causes of the "restart" and "E2E" failures):
- `lookup_key` is now persisted in `run/lookup.key` (mode 0600). Before, it was random on every start, so after any restart
  every stored phone-lookup digest stopped matching and ALL phone logins returned `invalid_credentials`.
- `start.sh` no longer wipes `run/` unless `FRESH=1`; the witnessed checkpoint journal is reopened with `resume=True`.
- Added `/__e2e/reset-limits` (clears only the `be14-flutter-e2e*` Redis keys) which the E2E setUp already called.
- Added `/__e2e/outage?on=1|0` that makes the real checkpoint authority raise its own `V2AuthorityUnavailable`.

`accept_fresh_accounts.py <delete|ratelimit|persist-before|persist-after> <2-digit run>` runs the fresh-account checks via HTTP.
You supply `e2e.env` (synthetic JWT/QR secrets, 127.0.0.1 DB/Redis) yourself; it is intentionally not committed.
