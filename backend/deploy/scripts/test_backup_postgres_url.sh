#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Source the functions without running a real database backup.
# shellcheck source=backup_postgres.sh
source "${script_dir}/backup_postgres.sh"

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT

backup_dir="${temporary_dir}/backups"
capture_args="${temporary_dir}/pg_dump_args"
capture_password="${temporary_dir}/pg_dump_password"
capture_database_url="${temporary_dir}/pg_dump_database_url"
mkdir -p "${backup_dir}"
printf 'old backup' > "${backup_dir}/boom-bala-old.sql.gz"
chmod 644 "${backup_dir}/boom-bala-old.sql.gz"

cat > "${temporary_dir}/pg_dump" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$@" > "${CAPTURE_ARGS}"
printf '%s' "${PGPASSWORD-}" > "${CAPTURE_PASSWORD}"
if [[ -n "${DATABASE_URL+x}" ]]; then
	printf 'DATABASE_URL reached pg_dump' > "${CAPTURE_DATABASE_URL}"
fi
printf 'synthetic dump\n'
SH
chmod 700 "${temporary_dir}/pg_dump"

PATH="${temporary_dir}:${PATH}" \
CAPTURE_ARGS="${capture_args}" \
CAPTURE_PASSWORD="${capture_password}" \
CAPTURE_DATABASE_URL="${capture_database_url}" \
DATABASE_URL='postgresql+psycopg://backup-user:synthetic%40secret%3Avalue@db.internal:5432/boom_bala_staging' \
	BACKUP_DIR="${backup_dir}" run_backup

expected_args=$'--no-owner\n--no-privileges\n--dbname=postgresql://backup-user@db.internal:5432/boom_bala_staging'
[[ "$(cat "${capture_args}")" == "${expected_args}" ]]
[[ "$(cat "${capture_password}")" == 'synthetic@secret:value' ]]
[[ ! -e "${capture_database_url}" ]]
if [[ "$(cat "${capture_args}")" == *'synthetic'* ]]; then
	echo 'the database password reached pg_dump argv' >&2
	exit 1
fi

backup_file="$(find "${backup_dir}" -type f -name 'boom-bala-*.sql.gz' ! -name 'boom-bala-old.sql.gz' -print -quit)"
python3 - "${backup_dir}" "${backup_file}" "${backup_dir}/boom-bala-old.sql.gz" <<'PY'
import os
import stat
import sys

expected_modes = (0o700, 0o600, 0o600)
actual_modes = tuple(stat.S_IMODE(os.stat(path).st_mode) for path in sys.argv[1:])
if actual_modes != expected_modes:
    raise SystemExit(f'backup permissions were {actual_modes!r}, expected {expected_modes!r}')
PY
[[ "$(gzip -dc "${backup_file}")" == 'synthetic dump' ]]

PATH="${temporary_dir}:${PATH}" \
CAPTURE_ARGS="${capture_args}" \
CAPTURE_PASSWORD="${capture_password}" \
CAPTURE_DATABASE_URL="${capture_database_url}" \
DATABASE_URL='postgresql://backup-user@db.internal:5432/boom_bala_staging?sslmode=verify-full&application_name=crm+worker&password=query+plus%40secret%3Avalue' \
	BACKUP_DIR="${temporary_dir}/query-backups" run_backup

expected_query_args=$'--no-owner\n--no-privileges\n--dbname=postgresql://backup-user@db.internal:5432/boom_bala_staging?sslmode=verify-full&application_name=crm%2Bworker'
[[ "$(cat "${capture_args}")" == "${expected_query_args}" ]]
[[ "$(cat "${capture_password}")" == 'query+plus@secret:value' ]]
[[ ! -e "${capture_database_url}" ]]

if DATABASE_URL='postgresql://backup-user@db.internal:5432/boom_bala_staging?sslpassword=synthetic-ssl-secret' \
	PATH="${temporary_dir}:${PATH}" run_pg_dump >/dev/null 2>&1; then
	echo 'an SSL key password was accepted in DATABASE_URL' >&2
	exit 1
fi
if [[ "$(cat "${capture_args}")" == *'synthetic-ssl-secret'* ]]; then
	echo 'the SSL key password reached pg_dump argv' >&2
	exit 1
fi

if DATABASE_URL='mysql://backup-user@db.internal/boom_bala_staging' \
	PATH="${temporary_dir}:${PATH}" run_pg_dump >/dev/null 2>&1; then
	echo 'unsupported database scheme was accepted' >&2
	exit 1
fi

echo 'backup credentials and file permissions: PASS'
