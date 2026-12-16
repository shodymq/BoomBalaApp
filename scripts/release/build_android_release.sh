#!/usr/bin/env bash
# Build and verify the signed Android App Bundle. Secrets come only from the
# environment and are never printed. Usage: scripts/release/build_android_release.sh <staging|production> [--skip-tests]
#
# Required environment:
#   MOBILE_API_BASE_URL            https URL of the API (see docs/release/RELEASE_BUILD_RUN.md)
#   MOBILE_PRIVACY_POLICY_URL      https URL of the hosted privacy policy
#   MOBILE_PRIVACY_CONSENT_VERSION approved consent version, e.g. 2026-12
#   MOBILE_CHILD_CONSENT_VERSION   approved parent/guardian (children's data) consent version
#   MOBILE_SOCIAL_AUTH_ENABLED     default false (Option A: phone + password only, no Clerk/Google)
#   MOBILE_CLERK_PUBLISHABLE_KEY   only when social is enabled: pk_live_... (production) or pk_test_... (staging)
#   MOBILE_GOOGLE_SERVER_CLIENT_ID Google OAuth *Web* client ID (ends .apps.googleusercontent.com)
#   ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD
#   ANDROID_UPLOAD_CERT_SHA256    the upload certificate SHA-256 the owner recorded when the key was
#                                 created (AA:BB:... or plain hex). The built bundle must be signed by exactly it.
# Optional: MOBILE_REQUEST_FORMS_ENABLED=true (default false; needs LEAD_INTAKE_ACCEPTANCE_REF, see docs/release/REQUEST_FORMS_ENABLEMENT.md)
# Optional: EXPECT_MIN_VERSION_CODE=<last versionCode uploaded to Play>; the build fails unless pubspec's versionCode is greater.
# Optional: MOBILE_FIREBASE_ENABLED=true (only with the approved production Firebase/FCM setup; default off)
set -euo pipefail
set +x
mode="${1:-}"; [[ "$mode" == "staging" || "$mode" == "production" ]] || { echo "usage: $0 <staging|production> [--skip-tests]" >&2; exit 2; }
skip_tests="${2:-}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/mobile_app"

# Option A (V1): local phone + password only. Social sign-in (Google/Apple via Clerk)
# is OFF unless MOBILE_SOCIAL_AUTH_ENABLED=true, and then needs its own credentials.
social="${MOBILE_SOCIAL_AUTH_ENABLED:-false}"
[[ "$social" == "true" || "$social" == "false" ]] || { echo "MOBILE_SOCIAL_AUTH_ENABLED must be exactly true or false" >&2; exit 2; }
if [[ "$social" == "true" ]]; then
  : "${MOBILE_CLERK_PUBLISHABLE_KEY:?missing environment variable: MOBILE_CLERK_PUBLISHABLE_KEY}"
  : "${MOBILE_GOOGLE_SERVER_CLIENT_ID:?missing environment variable: MOBILE_GOOGLE_SERVER_CLIENT_ID}"
else
  # Nothing of the social stack may reach the binary, even if exported by mistake.
  MOBILE_CLERK_PUBLISHABLE_KEY=""; MOBILE_GOOGLE_SERVER_CLIENT_ID=""
fi
export EXPECT_SOCIAL_AUTH="$social"
# Phone + password (Auth V2) is the sign-in method of Option A: on by default when
# social is off, and a build with neither method is refused (nobody could sign in).
phone_v2="${MOBILE_PHONE_PASSWORD_V2_ENABLED:-$([[ "$social" == "false" ]] && echo true || echo false)}"
[[ "$phone_v2" == "true" || "$phone_v2" == "false" ]] || { echo "MOBILE_PHONE_PASSWORD_V2_ENABLED must be exactly true or false" >&2; exit 2; }
if [[ "$social" == "false" && "$phone_v2" != "true" ]]; then echo "Option A needs MOBILE_PHONE_PASSWORD_V2_ENABLED=true (no other sign-in method)" >&2; exit 2; fi

# Adult Closed Testing lock (Option A). Everything beyond phone + password is refused unless the
# caller deliberately sets ALLOW_BEYOND_ADULT_CT=true (not for the Google Play submission of 17 Dec).
if [[ "${ALLOW_BEYOND_ADULT_CT:-false}" != "true" ]]; then
  for f in MOBILE_FAMILY_ENABLED MOBILE_REQUEST_FORMS_ENABLED MOBILE_FIREBASE_ENABLED MOBILE_LOYALTY_VISIBLE \
           MOBILE_SOCIAL_AUTH_ENABLED MOBILE_AVATAR_UPLOAD_ENABLED MOBILE_ONLINE_PAYMENTS_ENABLED; do
    [[ "${!f:-false}" == "false" ]] || { echo "$f=${!f} is outside the Adult Closed Testing scope (set ALLOW_BEYOND_ADULT_CT=true only for a non-store build)" >&2; exit 2; }
  done
fi

# Adult build: the family module is off, so no child-data consent version applies.
export MOBILE_FAMILY_ENABLED="${MOBILE_FAMILY_ENABLED:-false}"
if [[ "$MOBILE_FAMILY_ENABLED" != "true" ]]; then
  export MOBILE_CHILD_CONSENT_VERSION="${MOBILE_CHILD_CONSENT_VERSION:-family-off}"
fi
[[ -n "${MOBILE_TERMS_URL:-}" ]] || { echo "missing environment variable: MOBILE_TERMS_URL (approved Terms of Use URL)" >&2; exit 2; }
[[ -n "${MOBILE_TERMS_VERSION:-}" ]] || { echo "missing environment variable: MOBILE_TERMS_VERSION (approved Terms version; must equal the server release document pair)" >&2; exit 2; }

missing=0
for v in MOBILE_API_BASE_URL MOBILE_PRIVACY_POLICY_URL MOBILE_PRIVACY_CONSENT_VERSION MOBILE_CHILD_CONSENT_VERSION \
         ANDROID_KEYSTORE_PATH ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD \
         ANDROID_UPLOAD_CERT_SHA256; do
  [[ -n "${!v:-}" ]] || { echo "missing environment variable: $v" >&2; missing=1; }
done
[[ $missing -eq 0 ]] || exit 2
[[ -f "$ANDROID_KEYSTORE_PATH" ]] || { echo "keystore file not found" >&2; exit 2; }
for u in "$MOBILE_API_BASE_URL" "$MOBILE_PRIVACY_POLICY_URL" ${MOBILE_TERMS_URL:+"$MOBILE_TERMS_URL"} ${MOBILE_DELETE_ACCOUNT_URL:+"$MOBILE_DELETE_ACCOUNT_URL"}; do
  [[ "$u" == https://* ]] || { echo "URLs must be https" >&2; exit 2; }
  case "$u" in *example*|*localhost*|*127.0.0.1*|*invalid*|*PLACEHOLDER*) echo "placeholder or local URL refused" >&2; exit 2;; esac
done
[[ "$social" == "false" || "$MOBILE_GOOGLE_SERVER_CLIENT_ID" == *.apps.googleusercontent.com ]] || { echo "Google server client ID must be the Web client ID" >&2; exit 2; }
# Boolean flags must be exactly true/false (a typo like "True" or "1" would silently mean off or on).
check_bool() { local n="$1" v="${!1:-false}"; [[ "$v" == "true" || "$v" == "false" ]] || { echo "$n must be exactly true or false" >&2; exit 2; }; }
check_bool MOBILE_FIREBASE_ENABLED
# Flags that must stay off in this release candidate (payments, WhatsApp OTP). The live request forms are
# forced off below until the CRM receiver is accepted; set MOBILE_REQUEST_FORMS_ENABLED=true only after that.
check_bool MOBILE_REQUEST_FORMS_ENABLED
# Request forms send leads that only reach a manager once the backend intake
# (MOBILE_LEAD_INTAKE_ENABLED) and the CRM receiver are accepted. Enabling them
# needs a recorded acceptance reference (ticket, date or PR), kept in the evidence.
if [[ "${MOBILE_REQUEST_FORMS_ENABLED:-false}" == "true" && -z "${LEAD_INTAKE_ACCEPTANCE_REF:-}" ]]; then
  echo "MOBILE_REQUEST_FORMS_ENABLED=true requires LEAD_INTAKE_ACCEPTANCE_REF (backend intake + CRM receiver acceptance)" >&2; exit 2
fi
for off in MOBILE_ONLINE_PAYMENTS_ENABLED MOBILE_WHATSAPP_OTP_ENABLED; do
  check_bool "$off"
  [[ "${!off:-false}" == "false" ]] || { echo "$off must not be enabled in this release candidate" >&2; exit 2; }
done
# Placeholders are refused for the consent version, the Google client ID and the Clerk key.
for cv in "$MOBILE_PRIVACY_CONSENT_VERSION" "$MOBILE_CHILD_CONSENT_VERSION"; do
case "$(echo "$cv" | tr 'A-Z' 'a-z')" in
  *pending*|*placeholder*|*todo*|*changeme*|*change_me*|*example*|*draft*|*tbd*) echo "consent version looks like a placeholder or draft" >&2; exit 2;;
esac
done
if [[ "$social" == "true" ]]; then
case "$MOBILE_GOOGLE_SERVER_CLIENT_ID$MOBILE_CLERK_PUBLISHABLE_KEY" in *PLACEHOLDER*|*placeholder*|*xxxx*) echo "placeholder credential refused" >&2; exit 2;; esac
# Clerk key: pk_live_ for production, pk_test_ for staging; its encoded frontend host must match that kind.
if [[ "$mode" == "production" ]]; then
  [[ "$MOBILE_CLERK_PUBLISHABLE_KEY" == pk_live_* ]] || { echo "production requires a pk_live_ Clerk key" >&2; exit 2; }
else
  [[ "$MOBILE_CLERK_PUBLISHABLE_KEY" == pk_test_* ]] || { echo "staging requires a pk_test_ Clerk key (the Clerk development instance)" >&2; exit 2; }
fi
clerk_host="$(printf '%s' "${MOBILE_CLERK_PUBLISHABLE_KEY#pk_*_}" | python3 -c 'import sys,base64; s=sys.stdin.read().strip(); s+="="*(-len(s)%4); print(base64.b64decode(s).decode().rstrip("$"))' 2>/dev/null || true)"
[[ -n "$clerk_host" && "$clerk_host" == *.* ]] || { echo "Clerk publishable key is malformed" >&2; exit 2; }
if [[ "$mode" == "production" && "$clerk_host" == *.accounts.dev ]]; then echo "production Clerk key points at a development instance" >&2; exit 2; fi
if [[ "$mode" == "staging" && "$clerk_host" != *.accounts.dev ]]; then echo "staging Clerk key must belong to the development instance" >&2; exit 2; fi
fi
if [[ "$(git -C "$root" status --porcelain | wc -l | tr -d ' ')" != "0" ]]; then echo "warning: working tree has uncommitted changes; the evidence file records the dirty state" >&2; fi

flutter pub get >/dev/null
flutter analyze
[[ "$skip_tests" == "--skip-tests" ]] || flutter test

flutter build appbundle --release \
  --dart-define=MOBILE_APP_ENV=production \
  --dart-define=MOBILE_API_BASE_URL="$MOBILE_API_BASE_URL" \
  --dart-define=MOBILE_PRIVACY_POLICY_URL="$MOBILE_PRIVACY_POLICY_URL" \
  --dart-define=MOBILE_PRIVACY_CONSENT_VERSION="$MOBILE_PRIVACY_CONSENT_VERSION" \
  --dart-define=MOBILE_CHILD_CONSENT_VERSION="$MOBILE_CHILD_CONSENT_VERSION" \
  --dart-define=MOBILE_TERMS_URL="${MOBILE_TERMS_URL:-}" \
  --dart-define=MOBILE_TERMS_URL_KK="${MOBILE_TERMS_URL_KK:-}" \
  --dart-define=MOBILE_PRIVACY_POLICY_URL_KK="${MOBILE_PRIVACY_POLICY_URL_KK:-}" \
  --dart-define=MOBILE_TERMS_VERSION="${MOBILE_TERMS_VERSION:-}" \
  --dart-define=MOBILE_FAMILY_ENABLED="$MOBILE_FAMILY_ENABLED" \
  --dart-define=MOBILE_LOYALTY_VISIBLE=false \
  --dart-define=MOBILE_AVATAR_UPLOAD_ENABLED="${MOBILE_AVATAR_UPLOAD_ENABLED:-false}" \
  --dart-define=MOBILE_DELETE_ACCOUNT_URL="${MOBILE_DELETE_ACCOUNT_URL:-}" \
  --dart-define=MOBILE_SOCIAL_AUTH_ENABLED="$social" \
  --dart-define=MOBILE_PHONE_PASSWORD_V2_ENABLED="$phone_v2" \
  --dart-define=MOBILE_CLERK_PUBLISHABLE_KEY="$MOBILE_CLERK_PUBLISHABLE_KEY" \
  --dart-define=MOBILE_GOOGLE_SERVER_CLIENT_ID="$MOBILE_GOOGLE_SERVER_CLIENT_ID" \
  --dart-define=MOBILE_FIREBASE_ENABLED="${MOBILE_FIREBASE_ENABLED:-false}" \
  --dart-define=MOBILE_ONLINE_PAYMENTS_ENABLED=false \
  --dart-define=MOBILE_WHATSAPP_OTP_ENABLED=false \
  --dart-define=MOBILE_REQUEST_FORMS_ENABLED="${MOBILE_REQUEST_FORMS_ENABLED:-false}" >/dev/null

aab="build/app/outputs/bundle/release/app-release.aab"
[[ -f "$aab" ]] || { echo "bundle not produced" >&2; exit 1; }

jbr="/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin"
pick_tool() { # prefer a working JDK tool; the macOS /usr/bin stubs exist even without Java
  local t="$1"
  if [[ -x "$jbr/$t" ]]; then echo "$jbr/$t"; return; fi
  if [[ -n "${JAVA_HOME:-}" && -x "$JAVA_HOME/bin/$t" ]]; then echo "$JAVA_HOME/bin/$t"; return; fi
  command -v "$t" || true
}
keytool_bin="$(pick_tool keytool)"; jarsigner_bin="$(pick_tool jarsigner)"
[[ -n "$keytool_bin" && -n "$jarsigner_bin" ]] || { echo "JDK keytool/jarsigner not found (install Android Studio or set JAVA_HOME)" >&2; exit 1; }

# 1. The bundle is signed, and the certificate that actually signed it is the intended upload key.
"$jarsigner_bin" -verify "$aab" | grep -q "jar verified" || { echo "bundle signature did not verify" >&2; exit 1; }
norm() { tr -d ': \n' | tr 'a-f' 'A-F'; }
upload_fp="$("$keytool_bin" -list -v -keystore "$ANDROID_KEYSTORE_PATH" -alias "$ANDROID_KEY_ALIAS" -storepass:env ANDROID_KEYSTORE_PASSWORD 2>/dev/null | grep -E "SHA1:|SHA256:" | sed 's/^ *//')"
ks_sha256="$(printf '%s\n' "$upload_fp" | grep SHA256: | sed 's/.*SHA256: *//' | norm)"
aab_cert="$("$keytool_bin" -printcert -jarfile "$aab" 2>/dev/null || true)"
aab_sha256="$(printf '%s\n' "$aab_cert" | grep -m1 'SHA256:' | sed 's/.*SHA256: *//' | norm)"
want_sha256="$(printf '%s' "$ANDROID_UPLOAD_CERT_SHA256" | norm)"
[[ ${#want_sha256} -eq 64 ]] || { echo "ANDROID_UPLOAD_CERT_SHA256 must be a 64-hex-digit SHA-256 fingerprint" >&2; exit 2; }
[[ -n "$aab_sha256" ]] || { echo "could not read the signing certificate from the bundle" >&2; exit 1; }
if printf '%s' "$aab_cert" | grep -qi 'CN=Android Debug'; then echo "bundle is signed with a debug certificate" >&2; exit 1; fi
[[ "$aab_sha256" == "$want_sha256" ]] || { echo "bundle signing certificate does not match ANDROID_UPLOAD_CERT_SHA256" >&2; exit 1; }
[[ "$aab_sha256" == "$ks_sha256" ]] || { echo "bundle signing certificate does not match the keystore alias" >&2; exit 1; }
cert_check="MATCH (bundle signer == keystore alias == expected upload certificate)"

# 2. No dev-login endpoint or payment-provider strings in the compiled app
#    (class/file names such as dev_login_repository.dart are interface symbols, not endpoints).
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
unzip -q -o "$aab" -d "$tmp"
bad="$(strings -a "$tmp"/base/lib/*/libapp.so | grep -i -E "dev-login|auth/dev|kaspi|freedompay" | head -3 || true)"
[[ -z "$bad" ]] || { echo "forbidden strings found in libapp.so" >&2; exit 1; }
# Shared store-binary checks (staging auth endpoints, Clerk key kind, API host,
# applicationId, debuggable, permissions). Staging mode skips the production-only ones.
verify_out="$root/mobile_app/build/release-verify-android-$mode.txt"
MOBILE_API_BASE_URL="$MOBILE_API_BASE_URL" "$root/scripts/release/verify_release_binary.sh" "$aab" "$mode" | tee "$verify_out"

# 3. Evidence file: no secrets, only identifiers and public fingerprints.
out="$root/mobile_app/build/release-evidence-android-$mode.txt"
{
  echo "mode: $mode"
  echo "git_sha: $(git -C "$root" rev-parse HEAD)"
  echo "git_dirty_files: $(git -C "$root" status --porcelain | wc -l | tr -d ' ')"
  echo "built_at_utc: $(date -u +%FT%TZ)"
  echo "version: $(grep '^version:' pubspec.yaml | awk '{print $2}')"
  echo "aab_sha256: $(shasum -a 256 "$aab" | awk '{print $1}')"
  echo "aab_size_bytes: $(stat -f%z "$aab" 2>/dev/null || stat -c%s "$aab")"
  echo "signing_certificate_check: $cert_check"
  echo "upload_key_fingerprints (register SHA-1 in Google Cloud for sideloaded builds):"
  echo "$upload_fp"
  echo "api_host: $(echo "$MOBILE_API_BASE_URL" | sed -E 's#https://([^/]+).*#\1#')"
  echo "firebase_enabled: ${MOBILE_FIREBASE_ENABLED:-false}"
  echo "online_payments_enabled: false"
  echo "whatsapp_otp_enabled: false"
  echo "request_forms_enabled: ${MOBILE_REQUEST_FORMS_ENABLED:-false}"
  echo "lead_intake_acceptance_ref: ${LEAD_INTAKE_ACCEPTANCE_REF:-none}"
  echo "verify: $(tail -1 "$verify_out")"
} | tee "$out"
echo "bundle: $root/mobile_app/$aab"
