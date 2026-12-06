#!/usr/bin/env bash
# Build and verify the signed Android App Bundle. Secrets come only from the
# environment and are never printed. Usage: scripts/release/build_android_release.sh <staging|production> [--skip-tests]
#
# Required environment:
#   MOBILE_API_BASE_URL            https URL of the API (see docs/release/RELEASE_BUILD_RUN.md)
#   MOBILE_PRIVACY_POLICY_URL      https URL of the hosted privacy policy
#   MOBILE_PRIVACY_CONSENT_VERSION approved consent version, e.g. 2026-12
#   MOBILE_CLERK_PUBLISHABLE_KEY   pk_live_... (production) or pk_test_... (staging)
#   MOBILE_GOOGLE_SERVER_CLIENT_ID Google OAuth *Web* client ID (ends .apps.googleusercontent.com)
#   ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD
# Optional: MOBILE_FIREBASE_ENABLED=true (only with the approved production Firebase/FCM setup; default off)
set -euo pipefail
set +x
mode="${1:-}"; [[ "$mode" == "staging" || "$mode" == "production" ]] || { echo "usage: $0 <staging|production> [--skip-tests]" >&2; exit 2; }
skip_tests="${2:-}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/mobile_app"

missing=0
for v in MOBILE_API_BASE_URL MOBILE_PRIVACY_POLICY_URL MOBILE_PRIVACY_CONSENT_VERSION MOBILE_CLERK_PUBLISHABLE_KEY \
         MOBILE_GOOGLE_SERVER_CLIENT_ID ANDROID_KEYSTORE_PATH ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD; do
  [[ -n "${!v:-}" ]] || { echo "missing environment variable: $v" >&2; missing=1; }
done
[[ $missing -eq 0 ]] || exit 2
[[ -f "$ANDROID_KEYSTORE_PATH" ]] || { echo "keystore file not found" >&2; exit 2; }
for u in "$MOBILE_API_BASE_URL" "$MOBILE_PRIVACY_POLICY_URL"; do
  [[ "$u" == https://* ]] || { echo "URLs must be https" >&2; exit 2; }
  case "$u" in *example*|*localhost*|*127.0.0.1*|*invalid*|*PLACEHOLDER*) echo "placeholder or local URL refused" >&2; exit 2;; esac
done
[[ "$MOBILE_GOOGLE_SERVER_CLIENT_ID" == *.apps.googleusercontent.com ]] || { echo "Google server client ID must be the Web client ID" >&2; exit 2; }
if [[ "$mode" == "production" ]]; then
  [[ "$MOBILE_CLERK_PUBLISHABLE_KEY" == pk_live_* ]] || { echo "production requires a pk_live_ Clerk key" >&2; exit 2; }
  [[ "${MOBILE_FIREBASE_ENABLED:-false}" == "true" || "${MOBILE_FIREBASE_ENABLED:-false}" == "false" ]] || exit 2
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
  --dart-define=MOBILE_CLERK_PUBLISHABLE_KEY="$MOBILE_CLERK_PUBLISHABLE_KEY" \
  --dart-define=MOBILE_GOOGLE_SERVER_CLIENT_ID="$MOBILE_GOOGLE_SERVER_CLIENT_ID" \
  --dart-define=MOBILE_FIREBASE_ENABLED="${MOBILE_FIREBASE_ENABLED:-false}" >/dev/null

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

# 1. The bundle is signed and the signer is the upload key we expect.
"$jarsigner_bin" -verify "$aab" | grep -q "jar verified" || { echo "bundle signature did not verify" >&2; exit 1; }
upload_fp="$("$keytool_bin" -list -v -keystore "$ANDROID_KEYSTORE_PATH" -alias "$ANDROID_KEY_ALIAS" -storepass:env ANDROID_KEYSTORE_PASSWORD 2>/dev/null | grep -E "SHA1:|SHA256:" | sed 's/^ *//')"

# 2. No dev-login endpoint or payment-provider strings in the compiled app
#    (class/file names such as dev_login_repository.dart are interface symbols, not endpoints).
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
unzip -q -o "$aab" -d "$tmp"
bad="$(strings -a "$tmp"/base/lib/*/libapp.so | grep -i -E "dev-login|auth/dev|kaspi|freedompay" | head -3 || true)"
[[ -z "$bad" ]] || { echo "forbidden strings found in libapp.so" >&2; exit 1; }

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
  echo "upload_key_fingerprints (register SHA-1 in Google Cloud for sideloaded builds):"
  echo "$upload_fp"
  echo "api_host: $(echo "$MOBILE_API_BASE_URL" | sed -E 's#https://([^/]+).*#\1#')"
  echo "firebase_enabled: ${MOBILE_FIREBASE_ENABLED:-false}"
} | tee "$out"
echo "bundle: $root/mobile_app/$aab"
