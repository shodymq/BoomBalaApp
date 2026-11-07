#!/usr/bin/env bash
set -euo pipefail

run_pg_dump() {
	python3 - <<'PY'
import os
import subprocess
from urllib.parse import quote, unquote, urlsplit, urlunsplit

database_url = os.environ.get('DATABASE_URL', '')
parsed = urlsplit(database_url)
if parsed.scheme not in {'postgresql', 'postgresql+psycopg'}:
    raise SystemExit('DATABASE_URL must use postgresql:// or postgresql+psycopg://')

query = []
query_passwords = []
for item in parsed.query.split('&') if parsed.query else []:
    key_text, separator, value_text = item.partition('=')
    key = unquote(key_text)
    value = unquote(value_text)
    if key.lower() == 'sslpassword':
        raise SystemExit('DATABASE_URL must not contain an SSL key password')
    if key.lower() == 'password':
        query_passwords.append(value)
    else:
        query.append((key, value, separator))
if len(query_passwords) > 1 or (parsed.password is not None and query_passwords):
    raise SystemExit('DATABASE_URL must contain at most one password')

password = unquote(parsed.password) if parsed.password is not None else None
if query_passwords:
    password = query_passwords[0]

host_port = parsed.netloc.rsplit('@', 1)[-1]
safe_netloc = host_port
if parsed.username is not None:
    safe_netloc = f'{quote(unquote(parsed.username), safe="")}@{host_port}'
safe_query = '&'.join(
    f'{quote(key, safe="")}={quote(value, safe="")}' if separator else quote(key, safe="")
    for key, value, separator in query
)
if parsed.fragment:
    raise SystemExit('DATABASE_URL must not contain a URL fragment')
safe_url = urlunsplit(('postgresql', safe_netloc, parsed.path, safe_query, ''))

environment = os.environ.copy()
environment.pop('DATABASE_URL', None)
environment.pop('PGPASSWORD', None)
if password is not None:
    environment['PGPASSWORD'] = password

result = subprocess.run(
    ['pg_dump', '--no-owner', '--no-privileges', f'--dbname={safe_url}'],
    env=environment,
    check=False,
)
raise SystemExit(result.returncode)
PY
}

run_backup() (
	umask 077
	: "${DATABASE_URL:?DATABASE_URL must be provided by the protected environment file}"

	local backup_dir="${BACKUP_DIR:-/var/backups/boom-bala-staging/postgres}"
	local retention_days="${BACKUP_RETENTION_DAYS:-14}"
	local timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
	local backup_file="${backup_dir}/boom-bala-${timestamp}.sql.gz"
	local temporary_file="${backup_file}.tmp"

	mkdir -p "${backup_dir}"
	chmod 700 "${backup_dir}"
	find "${backup_dir}" -type f -name 'boom-bala-*.sql.gz' -exec chmod 600 {} +
	trap 'rm -f "${temporary_file:-}"' EXIT

	# libpq receives the password through its environment, not pg_dump's argv.
	if ! run_pg_dump | gzip -9 > "${temporary_file}"; then
		rm -f "${temporary_file}"
		return 1
	fi
	chmod 600 "${temporary_file}"
	mv "${temporary_file}" "${backup_file}"
	trap - EXIT

	find "${backup_dir}" -type f -name 'boom-bala-*.sql.gz' \
	  -mtime "+${retention_days}" -delete

	printf 'PostgreSQL backup written: %s\n' "${backup_file}"
)

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
	run_backup
fi
