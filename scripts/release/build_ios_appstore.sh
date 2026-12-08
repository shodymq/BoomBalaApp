#!/usr/bin/env bash
# Reproducible App Store / TestFlight build: archive the production Runner
# (bundle kz.boombala.app, Release configuration, Runner.entitlements), export a
# signed .ipa for App Store Connect, verify it, and write an evidence file.
# It does NOT upload: uploading is a separate owner step (see the end of the
# output and docs/release/MOBILE_RELEASE_ENGINEERING.md).
#
# Usage: scripts/release/build_ios_appstore.sh [--skip-tests]
#
# Required environment (never printed; the Dart defines go to a 0600 temp file
# that is deleted on exit):
#   APPLE_TEAM_ID                  10-character Apple Developer Team ID (paid team)
#   MOBILE_API_BASE_URL            https production mobile API (.../api/v1/mobile)
#   MOBILE_PRIVACY_POLICY_URL      https URL of the hosted privacy policy
#   MOBILE_PRIVACY_CONSENT_VERSION approved consent version, e.g. 2026-12
#   MOBILE_CLERK_PUBLISHABLE_KEY   pk_live_... (Clerk production instance)
#   MOBILE_GOOGLE_SERVER_CLIENT_ID Google OAuth Web client ID (the one Clerk uses)
#   MOBILE_GOOGLE_IOS_CLIENT_ID    Google OAuth iOS client ID for kz.boombala.app
# Optional:
#   BUILD_NUMBER                   CFBundleVersion override (default: pubspec +N); must grow per upload
#   MOBILE_FIREBASE_ENABLED=true   only with the approved production Firebase/APNs setup (default false)
#   MOBILE_REQUEST_FORMS_ENABLED=true  only after the CRM receiver is accepted (default false)
#   ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID  App Store Connect API key for automatic signing
#                                  without an Xcode-signed-in account (CI). The .p8 stays outside git.
#   ALLOW_DIRTY=1                  build from a working tree with uncommitted changes (recorded in evidence)
set -euo pipefail
set +x
skip_tests="${1:-}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/mobile_app"
flutter_bin="$(command -v flutter || echo /Users/shody/flutter/bin/flutter)"

missing=0
for v in APPLE_TEAM_ID MOBILE_API_BASE_URL MOBILE_PRIVACY_POLICY_URL MOBILE_PRIVACY_CONSENT_VERSION \
         MOBILE_CLERK_PUBLISHABLE_KEY MOBILE_GOOGLE_SERVER_CLIENT_ID MOBILE_GOOGLE_IOS_CLIENT_ID; do
  [[ -n "${!v:-}" ]] || { echo "missing environment variable: $v" >&2; missing=1; }
done
[[ $missing -eq 0 ]] || exit 2
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "APPLE_TEAM_ID must be the 10-character team id" >&2; exit 2; }

for u in "$MOBILE_API_BASE_URL" "$MOBILE_PRIVACY_POLICY_URL"; do
  [[ "$u" == https://* ]] || { echo "URLs must be https" >&2; exit 2; }
  case "$u" in *example*|*localhost*|*127.0.0.1*|*invalid*|*PLACEHOLDER*|*staging*|*stage*|*:18443*)
    echo "placeholder, local or staging URL refused for an App Store build" >&2; exit 2;; esac
done
case "$(echo "$MOBILE_PRIVACY_CONSENT_VERSION" | tr 'A-Z' 'a-z')" in
  *pending*|*placeholder*|*todo*|*draft*|*tbd*|*changeme*|*example*) echo "consent version looks like a placeholder" >&2; exit 2;;
esac
for id in "$MOBILE_GOOGLE_SERVER_CLIENT_ID" "$MOBILE_GOOGLE_IOS_CLIENT_ID"; do
  [[ "$id" == *.apps.googleusercontent.com ]] || { echo "Google client IDs must end with .apps.googleusercontent.com" >&2; exit 2; }
done
[[ "$MOBILE_GOOGLE_IOS_CLIENT_ID" != "$MOBILE_GOOGLE_SERVER_CLIENT_ID" ]] || { echo "iOS client ID must differ from the Web client ID" >&2; exit 2; }
case "$MOBILE_GOOGLE_SERVER_CLIENT_ID$MOBILE_GOOGLE_IOS_CLIENT_ID$MOBILE_CLERK_PUBLISHABLE_KEY" in
  *PLACEHOLDER*|*placeholder*|*xxxx*) echo "placeholder credential refused" >&2; exit 2;; esac
[[ "$MOBILE_CLERK_PUBLISHABLE_KEY" == pk_live_* ]] || { echo "App Store builds require a pk_live_ Clerk key" >&2; exit 2; }
clerk_host="$(printf '%s' "${MOBILE_CLERK_PUBLISHABLE_KEY#pk_live_}" | python3 -c 'import sys,base64; s=sys.stdin.read().strip(); s+="="*(-len(s)%4); print(base64.b64decode(s).decode().rstrip("$"))' 2>/dev/null || true)"
[[ -n "$clerk_host" && "$clerk_host" == *.* && "$clerk_host" != *.accounts.dev ]] || { echo "Clerk key is malformed or points at a development instance" >&2; exit 2; }
check_bool() { local v="${!1:-false}"; [[ "$v" == true || "$v" == false ]] || { echo "$1 must be exactly true or false" >&2; exit 2; }; }
check_bool MOBILE_FIREBASE_ENABLED; check_bool MOBILE_REQUEST_FORMS_ENABLED
for off in MOBILE_ONLINE_PAYMENTS_ENABLED MOBILE_WHATSAPP_OTP_ENABLED MOBILE_DEV_LOGIN_ENABLED MOBILE_CLOSED_IPHONE_STAGING; do
  check_bool "$off"
  [[ "${!off:-false}" == false ]] || { echo "$off must not be enabled in an App Store build" >&2; exit 2; }
done
[[ -z "${BUILD_NUMBER:-}" || "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || { echo "BUILD_NUMBER must be a positive integer" >&2; exit 2; }
asc_auth=()
if [[ -n "${ASC_KEY_PATH:-}${ASC_KEY_ID:-}${ASC_ISSUER_ID:-}" ]]; then
  [[ -f "${ASC_KEY_PATH:-}" && -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]] || { echo "ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER_ID go together" >&2; exit 2; }
  case "$(cd "$(dirname "$ASC_KEY_PATH")" && pwd)/" in "$root"/*) echo "the App Store Connect key must live outside the repository" >&2; exit 2;; esac
  asc_auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi
dirty="$(git -C "$root" status --porcelain | wc -l | tr -d ' ')"
if [[ "$dirty" != 0 && "${ALLOW_DIRTY:-0}" != 1 ]]; then
  echo "working tree has $dirty uncommitted change(s); commit them or set ALLOW_DIRTY=1" >&2; exit 2
fi
reversed="com.googleusercontent.apps.${MOBILE_GOOGLE_IOS_CLIENT_ID%.apps.googleusercontent.com}"

work="$(mktemp -d)"; chmod 700 "$work"; trap 'rm -rf "$work"' EXIT
defs="$work/defines.json"
python3 - "$defs" "$reversed" <<'PY'
import json,os,sys
keys=["MOBILE_API_BASE_URL","MOBILE_PRIVACY_POLICY_URL","MOBILE_PRIVACY_CONSENT_VERSION",
      "MOBILE_CLERK_PUBLISHABLE_KEY","MOBILE_GOOGLE_SERVER_CLIENT_ID","MOBILE_GOOGLE_IOS_CLIENT_ID"]
d={k:os.environ[k] for k in keys}
d["MOBILE_GOOGLE_IOS_REVERSED_CLIENT_ID"]=sys.argv[2]
# Forced for every store build: production env, no payments, no WhatsApp OTP,
# no dev or closed-iPhone staging login, no mock data. Apple sign-in stays on.
d.update({"MOBILE_APP_ENV":"production","MOBILE_ONLINE_PAYMENTS_ENABLED":"false",
          "MOBILE_WHATSAPP_OTP_ENABLED":"false","MOBILE_DEV_LOGIN_ENABLED":"false",
          "MOBILE_CLOSED_IPHONE_STAGING":"false","MOBILE_USE_MOCK_BIRTHDAY_REQUESTS":"false",
          "MOBILE_APPLE_SIGN_IN_ENABLED":"true",
          "MOBILE_FIREBASE_ENABLED":os.environ.get("MOBILE_FIREBASE_ENABLED","false"),
          "MOBILE_REQUEST_FORMS_ENABLED":os.environ.get("MOBILE_REQUEST_FORMS_ENABLED","false")})
fd=os.open(sys.argv[1],os.O_WRONLY|os.O_CREAT|os.O_TRUNC,0o600)
with os.fdopen(fd,"w") as f: json.dump(d,f)
PY

"$flutter_bin" pub get >/dev/null
"$flutter_bin" analyze
[[ "$skip_tests" == "--skip-tests" ]] || "$flutter_bin" test

build_args=(--release --config-only --dart-define-from-file="$defs")
[[ -z "${BUILD_NUMBER:-}" ]] || build_args+=(--build-number="$BUILD_NUMBER")
echo "== flutter config (Release, production defines)"
"$flutter_bin" build ios "${build_args[@]}" >/dev/null

out="$root/mobile_app/build/ios-appstore"
rm -rf "$out"; mkdir -p "$out"
archive="$out/BoomBala.xcarchive"
echo "== xcodebuild archive (Runner / Release / team $APPLE_TEAM_ID)"
(cd ios && xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
  -destination generic/platform=iOS -archivePath "$archive" -allowProvisioningUpdates ${asc_auth[@]+"${asc_auth[@]}"} \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_STYLE=Automatic GOOGLE_IOS_REVERSED_CLIENT_ID="$reversed" \
  archive -quiet)

cat > "$work/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>export</string>
  <key>teamID</key><string>$APPLE_TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
echo "== export signed .ipa"
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out/export" \
  -exportOptionsPlist "$work/ExportOptions.plist" -allowProvisioningUpdates ${asc_auth[@]+"${asc_auth[@]}"} -quiet
ipa="$(ls "$out"/export/*.ipa | head -1)"
[[ -f "$ipa" ]] || { echo "no .ipa exported" >&2; exit 1; }

echo "== verify the exported binary"
MOBILE_API_BASE_URL="$MOBILE_API_BASE_URL" "$root/scripts/release/verify_release_binary.sh" "$ipa" production | tee "$out/verify.txt"

pb() { /usr/libexec/PlistBuddy -c "Print :$1" "$archive/Products/Applications/Runner.app/Info.plist"; }
evidence="$out/release-evidence-ios-production.txt"
{
  echo "git_sha: $(git -C "$root" rev-parse HEAD)"
  echo "git_dirty_files: $dirty"
  echo "built_at_utc: $(date -u +%FT%TZ)"
  echo "xcode: $(xcodebuild -version | tr '\n' ' ')"
  echo "flutter: $("$flutter_bin" --version 2>/dev/null | head -1)"
  echo "bundle_id: $(pb CFBundleIdentifier)"
  echo "version: $(pb CFBundleShortVersionString) ($(pb CFBundleVersion))"
  echo "team_id: $APPLE_TEAM_ID"
  echo "ipa_sha256: $(shasum -a 256 "$ipa" | awk '{print $1}')"
  echo "ipa_size_bytes: $(stat -f%z "$ipa")"
  echo "api_host: $(echo "$MOBILE_API_BASE_URL" | sed -E 's#https://([^/]+).*#\1#')"
  echo "clerk_frontend_host: $clerk_host"
  echo "firebase_enabled: ${MOBILE_FIREBASE_ENABLED:-false}"
  echo "request_forms_enabled: ${MOBILE_REQUEST_FORMS_ENABLED:-false}"
  echo "online_payments_enabled: false"
  echo "whatsapp_otp_enabled: false"
  echo "dev_login_enabled: false"
  echo "verify: $(tail -1 "$out/verify.txt")"
} | tee "$evidence"
echo "ipa: $ipa"
echo "Not uploaded. After owner approval: Transporter app, or"
echo "  xcrun altool --upload-app -f <ipa> -t ios --apiKey <ASC_KEY_ID> --apiIssuer <ASC_ISSUER_ID>"
