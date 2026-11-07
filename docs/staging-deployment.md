# Boom Bala staging deployment (Ubuntu VPS)

This runbook describes the first staging deployment on one ordinary Ubuntu VPS:

It is a bootstrap for a staging-only host. On an existing VPS, first inventory
the current services, paths, PostgreSQL clusters, ports, and reverse proxy. Do
not install its generic systemd units or replace `/etc/caddy/Caddyfile` on a
host that already serves production; use the CRM release runbook to isolate
staging services and integrate routes into the existing proxy.

```text
Internet -> Caddy HTTPS -> FastAPI (127.0.0.1:8000) -> PostgreSQL (local)
                     \-> admin_panel/dist (static SPA)
```

The checked-in systemd units assume `/opt/boom-bala` as the checkout and a
dedicated `boom-bala` user. Replace the paths only if the installation uses a
different layout. No payment, ticket, QR, Visit, auth, or loyalty semantics are
changed by this deployment setup.

## 1. External prerequisites

Before touching the VPS, obtain:

- an Ubuntu VPS with a static public IP and SSH access;
- DNS `A`/`AAAA` records for `api-staging.boombala.kz` and
  `ops-staging.boombala.kz` pointing to that IP;
- inbound TCP 80/443 (Caddy uses these for ACME and HTTPS), with PostgreSQL
  bound to loopback only;
- a reviewed FreedomPay sandbox merchant/secret and a public result URL;
- a persistent disk or volume for `/var/lib/boom-bala-staging/media` and
  `/var/backups/boom-bala-staging/postgres`.

Do not put any of these credentials in the repository. The staging release
defaults in the checked-in environment template keep online payments and the
canonical birthday booking writer disabled.

## 2. Install operating-system packages

```bash
sudo apt update
sudo apt install -y git python3 python3-venv python3-dev build-essential \
  libpq-dev postgresql postgresql-client curl ca-certificates nodejs npm
```

Install Caddy from its official Ubuntu package repository, then verify:

```bash
caddy version
```

## 3. Create the service user and checkout

```bash
sudo useradd --system --home /opt/boom-bala --shell /usr/sbin/nologin boom-bala
sudo mkdir -p /opt/boom-bala /etc/boom-bala /var/lib/boom-bala-staging/media \
  /var/backups/boom-bala-staging/postgres
sudo chown -R boom-bala:boom-bala /opt/boom-bala /var/lib/boom-bala-staging \
  /var/backups/boom-bala-staging
sudo -u boom-bala git clone <PRIVATE_REPOSITORY_URL> /opt/boom-bala
cd /opt/boom-bala
sudo -u boom-bala git checkout <KNOWN_GOOD_COMMIT>
```

Pin the exact commit used for the staging smoke test. Rollback is a checkout
of the previous known-good commit followed by dependency installation and a
service restart; never perform an automatic destructive database downgrade.

## 4. Python environment and PostgreSQL

```bash
sudo -u boom-bala python3 -m venv /opt/boom-bala/backend/.venv
sudo -u boom-bala /opt/boom-bala/backend/.venv/bin/pip install --upgrade pip
sudo -u boom-bala /opt/boom-bala/backend/.venv/bin/pip install \
  -r /opt/boom-bala/backend/requirements.txt
```

On a staging-only host, create a separate PostgreSQL cluster on loopback port
55434 before creating the role and database. Do not run these bootstrap
commands on a shared production VPS; use its CRM release runbook instead.

```bash
POSTGRES_VERSION="$(pg_lsclusters --no-header | awk '$2 == "main" {print $1; exit}')"
sudo pg_createcluster --start "${POSTGRES_VERSION}" bb-staging --port=55434
sudo -u postgres createuser --pwprompt --port=55434 boom_bala
sudo -u postgres createdb --port=55434 --owner=boom_bala boom_bala_staging
sudo -u postgres psql --port=55434 -c "ALTER ROLE boom_bala SET statement_timeout = '30s';"
```

Copy the template and fill it on the VPS, never in git:

```bash
sudo install -o root -g boom-bala -m 0640 \
  /opt/boom-bala/backend/deploy/env/staging.env.example \
  /etc/boom-bala/staging.env
sudoedit /etc/boom-bala/staging.env
```

`APP_ENV=staging` enables production-like fail-closed checks while allowing
`FREEDOMPAY_TESTING_MODE=true`; `FREEDOMPAY_MOCK_MODE` must remain `false`.
Keep `ONLINE_PAYMENTS_ENABLED=false` and `BIRTHDAY_BOOKING_ENABLED=false` for
the release foundation. No new payment or canonical booking can be created
until a separately approved cutover changes those flags. Existing payment
callbacks/reconciliation code remains installed for historical obligations.
Set unique values for `JWT_SECRET_KEY` and `TICKET_QR_SECRET`. The QR secret
must be random, at least the length enforced by the backend, kept outside git,
and stable across restarts of this environment. Replacing it invalidates
existing signed QR payloads.

Before CRM staging UAT, keep exactly one active branch and exactly four active
birthday rooms under it. Set that branch's `booking_buffer_minutes` to `30`;
staging rejects booking, block, and reschedule writes when the value differs.
The API checks the global branch count before filtering a branch-specific
catalog request, so a second active branch cannot be hidden by the UI.

The 30-minute value is explicitly test-only. Production booking, block, and
reschedule writes remain disabled until the owner and banquet manager approve a
buffer. After approval, set `BIRTHDAY_BOOKING_PRODUCTION_BUFFER_MINUTES` in the
protected production environment to the same approved value stored on the
branch. An unset or mismatched value keeps those writes closed and is reported
as `approval_required` in the CRM. This value must not be copied from staging
without approval.

Run migrations as an explicit deploy step, not from every web process:

```bash
cd /opt/boom-bala/backend
sudo -u boom-bala sh -c 'set -a; . /etc/boom-bala/staging.env; set +a; \
  /opt/boom-bala/backend/.venv/bin/python -m alembic upgrade head'
```

This loads secrets from the protected file without placing them in the shell
command line. For secrets containing shell metacharacters, use a protected
environment-file loader with equivalent behavior. Verify the migration result
with `alembic current` through the same loader.

## 5. Build the admin SPA

```bash
cd /opt/boom-bala/admin_panel
sudo -u boom-bala npm ci
sudo -u boom-bala env \
  VITE_API_BASE_URL=https://api-staging.boombala.kz/api/v1 \
  npm run build
```

The production config rejects localhost, loopback, placeholder, and tunnel
hosts. The static output is `/opt/boom-bala/admin_panel/dist`; it contains no
backend secrets.

## 6. Install Caddy

```bash
sudo install -o root -g root -m 0644 \
  /opt/boom-bala/backend/deploy/caddy/Caddyfile /etc/caddy/Caddyfile
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl enable --now caddy
```

Caddy obtains and renews HTTPS certificates automatically once DNS and ports
80/443 are correct. The admin site uses an SPA fallback to `index.html`.

## 7. Install and start systemd services

```bash
sudo install -o root -g root -m 0644 \
  /opt/boom-bala/backend/deploy/systemd/boom-bala-api.service \
  /etc/systemd/system/
sudo install -o root -g root -m 0644 \
  /opt/boom-bala/backend/deploy/systemd/boom-bala-finalize-visits.service \
  /opt/boom-bala/backend/deploy/systemd/boom-bala-finalize-visits.timer \
  /opt/boom-bala/backend/deploy/systemd/boom-bala-postgres-backup.service \
  /opt/boom-bala/backend/deploy/systemd/boom-bala-postgres-backup.timer \
  /etc/systemd/system/
sudo chown boom-bala:boom-bala /opt/boom-bala/backend/deploy/scripts/backup_postgres.sh
sudo systemctl daemon-reload
sudo systemctl enable --now boom-bala-api.service
sudo systemctl enable --now boom-bala-finalize-visits.timer
sudo systemctl enable --now boom-bala-postgres-backup.timer
```

The API and Visit finalizer run as `boom-bala`, use the same protected
`/etc/boom-bala/staging.env`, and never use `--reload`. The API binds only to
loopback. Existing optional cleanup/reminder units in this directory use the
same environment-file convention; enable them only when their feature config
is complete.

## 8. Backups and logs

The backup timer runs `pg_dump`, gzip-compresses a timestamped file, and
retains the configured number of days (14 by default). The database password
is supplied only through the protected environment file, never through this
script or git.

```bash
sudo systemctl start boom-bala-postgres-backup.service
sudo systemctl list-timers 'boom-bala-*'
sudo journalctl -u boom-bala-api --since today
sudo journalctl -u boom-bala-finalize-visits --since today
sudo journalctl -u boom-bala-postgres-backup --since today
```

Confirm that the backup directory is on persistent storage and is itself
included in the VPS backup policy. Repository configuration cannot prove an
off-host copy.

### Restore drill (staging only)

Restore a selected archive into a new database name. Never restore over
`boom_bala_staging` or any production database during a drill:

```bash
BACKUP_FILE=/var/backups/boom-bala-staging/postgres/boom-bala-<timestamp>.sql.gz
RESTORE_DB=boom_bala_staging_restore_<timestamp>

sudo -u postgres createdb --port=55434 --owner=boom_bala "${RESTORE_DB}"
gunzip -c "${BACKUP_FILE}" \
  | sudo -u postgres psql --port=55434 --dbname="${RESTORE_DB}" -v ON_ERROR_STOP=1
sudo -u postgres psql --port=55434 --dbname="${RESTORE_DB}" -c \
  "SELECT current_database(), count(*) FROM information_schema.tables WHERE table_schema = 'public';"
```

Record the archive checksum, restore timestamp, database name, table count and
the `alembic_version` value. Run the API smoke checks against this restored
database only after wiring a temporary protected environment file; remove the
temporary database after the drill using its exact name. A restore is not
accepted until a real row count/spot-check and `/healthz` both succeed.

### Dev-login safety check

The local developer-login route is intentionally not included in the staging
or production application router. `DEV_LOGIN_ENABLED=true` also causes
startup configuration validation to fail for `APP_ENV=staging` or
`APP_ENV=production`; Flutter flags cannot change this server-side boundary.
Before starting the service, verify the protected environment file:

```bash
sudo awk -F= '/^(APP_ENV|DEV_LOGIN_ENABLED|OTP_MOCK_MODE|ONLINE_PAYMENTS_ENABLED|BIRTHDAY_BOOKING_ENABLED)=/ {print $1 "=" $2}' /etc/boom-bala/staging.env
```

The expected values are `APP_ENV=staging`, `DEV_LOGIN_ENABLED=false`,
`OTP_MOCK_MODE=false`, `ONLINE_PAYMENTS_ENABLED=false`, and
`BIRTHDAY_BOOKING_ENABLED=false`. After Caddy is live, this request must be a
plain 404 (the route is absent, not merely hidden by Flutter):

```bash
curl --silent --show-error --output /tmp/dev-login-response.json \
  --write-out '%{http_code}\n' \
  -X POST https://api-staging.boombala.kz/api/v1/mobile/auth/dev-login \
  -H 'content-type: application/json' \
  --data '{"phone":"+70000000000","verification_id":"dev_probe","credential":"invalid-invalid-invalid-invalid-invalid-invalid"}'
```

Do not run the local credential-issuing script on staging. It is a developer
workstation command and refuses non-development/test environments.

## 9. Smoke checks

```bash
curl --fail --silent --show-error \
  https://api-staging.boombala.kz/healthz
curl --fail --silent --show-error \
  https://ops-staging.boombala.kz/login
```

Expected health response is HTTP 200 with `{"status":"ok"}`. Verify that
new payment quote/init routes return `503 online_payments_disabled` and that
canonical booking mutations return `503 booking_not_enabled`; do not perform
a payment or booking in this release foundation. A mobile staging release
uses the centralized environment config, but is blocked until Legal
supplies an approved HTTPS privacy URL and consent version. Do not substitute
the ops domain or another placeholder. Server and admin staging deployment do
not depend on this mobile release blocker. Once Legal has approved both values,
export them and run:

```bash
: "${MOBILE_PRIVACY_POLICY_URL:?set the approved HTTPS privacy URL}"
: "${MOBILE_PRIVACY_CONSENT_VERSION:?set the approved consent version}"
flutter build apk --release \
  --dart-define=MOBILE_APP_ENV=production \
  --dart-define=MOBILE_API_BASE_URL=https://api-staging.boombala.kz/api/v1/mobile \
  --dart-define=MOBILE_PRIVACY_POLICY_URL="${MOBILE_PRIVACY_POLICY_URL}" \
  --dart-define=MOBILE_PRIVACY_CONSENT_VERSION="${MOBILE_PRIVACY_CONSENT_VERSION}"
```

## 10. Rollback basics

1. Stop or drain the API before switching code.
2. Checkout the previous known-good commit.
3. Reinstall requirements if `requirements.txt` changed.
4. Run only forward migrations required by that commit.
5. Restart `boom-bala-api.service` and verify `/healthz`.

Do not delete the database or run an automatic `alembic downgrade` as a
rollback mechanism. Preserve the current backup before any schema operation.

## External blockers and ownership

DNS records, VPS IP/SSH access, firewall rules, Caddy certificate issuance,
PostgreSQL disk/backup durability, FreedomPay sandbox credentials, Firebase
runtime values, and mobile signing credentials are external deployment inputs.
They are intentionally represented as placeholders in the repository template.
