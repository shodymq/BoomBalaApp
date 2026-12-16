#!/usr/bin/env bash
# Read-only: confirms the public legal routes used by the build answer HTTP 200 and
# are not placeholders. Usage: scripts/release/check_legal_urls.sh [env-file]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
set -a; . "${1:-$here/adult_ct_release.env}"; set +a
rc=0
for n in MOBILE_PRIVACY_POLICY_URL MOBILE_PRIVACY_POLICY_URL_KK MOBILE_TERMS_URL MOBILE_TERMS_URL_KK MOBILE_DELETE_ACCOUNT_URL MOBILE_CONSENT_URL MOBILE_CONSENT_URL_KK; do
  u="${!n}"
  code="$(curl -s -o /tmp/_legal_body -w '%{http_code}' -L --max-time 20 "$u" || echo 000)"
  bad=""; grep -qiE 'placeholder|\bTODO\b|draft' /tmp/_legal_body 2>/dev/null && bad=" (contains draft/placeholder text)"
  [[ "$code" == 200 && -z "$bad" ]] && echo "ok    $code $n $u" || { echo "FAIL  $code $n $u$bad"; rc=1; }
done
rm -f /tmp/_legal_body
exit $rc
