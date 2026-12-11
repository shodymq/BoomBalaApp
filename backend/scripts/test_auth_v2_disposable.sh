#!/usr/bin/env bash
# Run only with a local Python environment containing backend requirements.
set -euo pipefail
if [[ $# != 3 ]]; then
  echo "Usage: $0 /absolute/pg/bin /absolute/redis/bin /absolute/python" >&2
  exit 2
fi
pg=$1; redis=$2; py=$3
cd "$(dirname "$0")/.."
test ! -e .env
test ! -e ../.env
for f in "$pg/initdb" "$pg/pg_ctl" "$redis/redis-server" "$py"; do
  [[ "$f" = /* && -x "$f" ]]
done
d=$(mktemp -d /tmp/auth-v2-pr1.XXXXXXXX)
cleanup() {
  if [[ -S "$d/redis.sock" ]]; then "$redis/redis-cli" -s "$d/redis.sock" shutdown nosave >/dev/null 2>&1 || true; fi
  "$pg/pg_ctl" -D "$d/pg" -m fast -w stop >/dev/null 2>&1 || true
  if [[ ! -S "$d/redis.sock" && ! -S "$d/.s.PGSQL.54881" && "$d" == /tmp/auth-v2-pr1.* ]]; then
    rm -rf -- "$d"
  fi
}
trap cleanup EXIT
"$pg/initdb" -D "$d/pg" --no-locale -E UTF8 -A trust >/dev/null
"$pg/pg_ctl" -D "$d/pg" -l "$d/pg.log" -o "-k $d -c listen_addresses='' -p 54881" -w start >/dev/null
"$redis/redis-server" --port 0 --unixsocket "$d/redis.sock" --unixsocketperm 700 --save '' --appendonly no --daemonize yes --pidfile "$d/redis.pid" --logfile "$d/redis.log"
base=auth_v2_ci_foundation
restored=auth_v2_ci_restore_proof
"$pg/createdb" -h "$d" -p 54881 "$base"
"$pg/createdb" -h "$d" -p 54881 "$restored"
db="postgresql+psycopg:///$base?host=$d&port=54881"
rd="unix://$d/redis.sock"
run() {
  env -i HOME="$d" PATH="/usr/bin:/bin" APP_ENV=test PYTHONDONTWRITEBYTECODE=1 \
    DATABASE_URL="$db" AUTH_V2_DISPOSABLE_DATABASE_URL="$db" \
    AUTH_V2_DISPOSABLE_RESTORE_URL="postgresql+psycopg:///$restored?host=$d&port=54881" \
    AUTH_V2_DISPOSABLE_REDIS_URL="$rd" AUTH_V2_TEST_PGBIN="$pg" "$py" "$@"
}
run -m alembic upgrade 20261208_0069 >"$d/migration-first.log" 2>&1 || { cat "$d/migration-first.log"; exit 1; }
"$pg/psql" -Xq -v ON_ERROR_STOP=1 -h "$d" -p 54881 -d "$base" -c \
  "INSERT INTO mobile_users(id, is_active, password_hash) VALUES ('f0000000000000000000000000000000', true, 'legacy-sentinel')"
run -m alembic upgrade head
run -m alembic heads
result=$("$pg/psql" -XAt -v ON_ERROR_STOP=1 -h "$d" -p 54881 -d "$base" -c \
  "SELECT password_hash FROM mobile_users WHERE id='f0000000000000000000000000000000'; SELECT version_num FROM alembic_version;")
[[ "$result" == $'legacy-sentinel\n20261211_0072' ]]
echo "MIGRATION PASS: legacy sentinel unchanged; one ledger row"
"$pg/postgres" --version
"$redis/redis-server" --version
run -m unittest app.tests.test_auth_v2_checkpoint_journal app.tests.test_auth_v2_foundation app.tests.test_mobile_account_deletion app.tests.test_account_deletion_journal >"$d/tests.log" 2>&1 || { tail -120 "$d/tests.log"; exit 1; }
tail -5 "$d/tests.log"
run -m scripts.benchmark_auth_v2_admission
