#!/usr/bin/env bash
# Build the "dev" flavor (bundle kz.boombala.app.dev) in Profile mode, sign it
# with a free Apple Personal Team, install it on a USB-connected iPhone and
# launch it. Profile mode (AOT) runs without the Mac attached; Debug does not.
#
# Development only: never for TestFlight/App Store. Production configurations,
# bundle id and entitlements are untouched (see docs/release/IOS_DEV_DEVICE_BUILD.md).
#
# Required environment (never printed; written only to a temporary 0600 file
# that is deleted on exit):
#   DEVELOPMENT_TEAM               Personal Team ID (Xcode > Settings > Accounts)
#   MOBILE_API_BASE_URL            https staging mobile API (.../api/v1/mobile), never production
#   MOBILE_CLERK_PUBLISHABLE_KEY   pk_test_... (Clerk Development instance)
#   MOBILE_GOOGLE_SERVER_CLIENT_ID Google OAuth Web client ID (the one Clerk uses)
#   MOBILE_GOOGLE_IOS_CLIENT_ID    Google OAuth iOS client ID created for kz.boombala.app.dev
#   MOBILE_PRIVACY_POLICY_URL      https URL of the policy
#   MOBILE_PRIVACY_CONSENT_VERSION consent version to record
# Optional: DEVICE_ID (CoreDevice identifier; default: the only paired iPhone)
# Optional: DEV_LOGIN=1 builds the synthetic-account dev login instead of
#   Google/Clerk: then MOBILE_CLERK_PUBLISHABLE_KEY and both Google client IDs
#   are not needed. Backend uses STAGE_SYNTHETIC_LOGIN_ENABLED and one pinned
#   account UUID, peer, and short-lived credential. No generic dev login.
# Usage: scripts/release/ios_dev_device.sh [--build-only]
set -euo pipefail
set +x
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/mobile_app"
build_only="${1:-}"

missing=0
dev_login="${DEV_LOGIN:-0}"
if [[ "$dev_login" == "1" && "${MOBILE_API_BASE_URL:-}" != 'https://mobile-staging.boombala.kz:18443/api/v1/mobile' ]]; then
  echo "Closed iPhone staging requires its exact private HTTPS API URL" >&2
  exit 2
fi
required="DEVELOPMENT_TEAM MOBILE_API_BASE_URL MOBILE_PRIVACY_POLICY_URL MOBILE_PRIVACY_CONSENT_VERSION"
[[ "$dev_login" == "1" ]] || required="$required MOBILE_CLERK_PUBLISHABLE_KEY MOBILE_GOOGLE_SERVER_CLIENT_ID MOBILE_GOOGLE_IOS_CLIENT_ID"
for v in $required; do
  [[ -n "${!v:-}" ]] || { echo "missing environment variable: $v" >&2; missing=1; }
done
[[ $missing -eq 0 ]] || exit 2

for u in "$MOBILE_API_BASE_URL" "$MOBILE_PRIVACY_POLICY_URL"; do
  [[ "$u" == https://* ]] || { echo "URLs must be https" >&2; exit 2; }
  case "$u" in *localhost*|*127.0.0.1*|*.invalid*|*example*|*PLACEHOLDER*) echo "placeholder or local URL refused" >&2; exit 2;; esac
done
api_host="$(python3 -c 'import sys,urllib.parse;print(urllib.parse.urlparse(sys.argv[1]).hostname or "")' "$MOBILE_API_BASE_URL")"
case "$api_host" in
  api.boombala.kz|boombala.kz|www.boombala.kz) echo "production API refused: dev builds talk to staging only" >&2; exit 2;;
esac
if [[ "$dev_login" != "1" ]]; then
  [[ "$MOBILE_CLERK_PUBLISHABLE_KEY" == pk_test_* ]] || { echo "dev builds need a Clerk Development key (pk_test_...)" >&2; exit 2; }
  for id in "$MOBILE_GOOGLE_SERVER_CLIENT_ID" "$MOBILE_GOOGLE_IOS_CLIENT_ID"; do
    [[ "$id" == *.apps.googleusercontent.com ]] || { echo "Google client IDs must end with .apps.googleusercontent.com" >&2; exit 2; }
  done
  [[ "$MOBILE_GOOGLE_IOS_CLIENT_ID" != "$MOBILE_GOOGLE_SERVER_CLIENT_ID" ]] || { echo "iOS client ID must differ from the Web client ID" >&2; exit 2; }
  reversed="com.googleusercontent.apps.${MOBILE_GOOGLE_IOS_CLIENT_ID%.apps.googleusercontent.com}"
else
  reversed=""
fi

device="${DEVICE_ID:-}"
if [[ -z "$device" && "$build_only" != "--build-only" ]]; then
  list="$(mktemp)"; xcrun devicectl list devices --json-output "$list" >/dev/null 2>&1 || true
  device="$(python3 - "$list" <<'PY'
import json,sys
d=json.load(open(sys.argv[1])).get("result",{}).get("devices",[])
ok=[x["identifier"] for x in d if x.get("hardwareProperties",{}).get("platform")=="iOS"
    and x.get("connectionProperties",{}).get("pairingState")=="paired"]
print(ok[0] if len(ok)==1 else "")
PY
)"; rm -f "$list"
  [[ -n "$device" ]] || { echo "no single paired iPhone found; connect by USB, unlock, Trust this Mac, or set DEVICE_ID" >&2; exit 2; }
fi

defs="$(mktemp -t bb-dev-defines)"; chmod 600 "$defs"
trap 'rm -f "$defs"' EXIT
python3 - "$defs" <<'PY'
import json,os,sys
keys=["MOBILE_API_BASE_URL","MOBILE_CLERK_PUBLISHABLE_KEY","MOBILE_GOOGLE_SERVER_CLIENT_ID",
      "MOBILE_GOOGLE_IOS_CLIENT_ID","MOBILE_PRIVACY_POLICY_URL","MOBILE_PRIVACY_CONSENT_VERSION"]
d={k:os.environ[k] for k in keys if os.environ.get(k)}
if d.get("MOBILE_GOOGLE_IOS_CLIENT_ID"):
    d["MOBILE_GOOGLE_IOS_REVERSED_CLIENT_ID"]="com.googleusercontent.apps."+d["MOBILE_GOOGLE_IOS_CLIENT_ID"].removesuffix(".apps.googleusercontent.com")
dev_login=os.environ.get("DEV_LOGIN")=="1"
# Forced for the dev device build: no payments, no live request intake, no push,
# dev login only with DEV_LOGIN=1, no Sign in with Apple (Personal Team cannot sign it), no WhatsApp OTP.
d.update({"MOBILE_APP_ENV":"staging","MOBILE_ONLINE_PAYMENTS_ENABLED":"false",
          "MOBILE_REQUEST_FORMS_ENABLED":"false","MOBILE_FIREBASE_ENABLED":"false",
          "MOBILE_CLOSED_IPHONE_STAGING":"true" if dev_login else "false",
          "MOBILE_DEV_LOGIN_ENABLED":"true" if dev_login else "false","MOBILE_APPLE_SIGN_IN_ENABLED":"false",
          "MOBILE_WHATSAPP_OTP_ENABLED":"false","MOBILE_USE_MOCK_BIRTHDAY_REQUESTS":"false"})
json.dump(d,open(sys.argv[1],"w"))
PY

echo "== flutter config (dev flavor, profile)"
flutter build ios --flavor dev --profile --config-only --dart-define-from-file="$defs" >/dev/null
dd="$root/mobile_app/build/ios-dev-dd"
echo "== xcodebuild (Profile-dev, Personal Team)"
(cd ios && xcodebuild -workspace Runner.xcworkspace -scheme dev -configuration Profile-dev \
  -destination generic/platform=iOS -derivedDataPath "$dd" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CODE_SIGN_STYLE=Automatic \
  GOOGLE_IOS_REVERSED_CLIENT_ID="$reversed" BB_DEV_LOGIN_BUILD="$([[ "$dev_login" == "1" ]] && echo YES || echo NO)" \
  -allowProvisioningDeviceRegistration build -quiet)
app="$dd/Build/Products/Profile-dev-iphoneos/Runner.app"

echo "== verify bundle, URL scheme and entitlements"
bid="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")"
[[ "$bid" == "kz.boombala.app.dev" ]] || { echo "unexpected bundle id $bid" >&2; exit 1; }
if [[ -n "$reversed" ]]; then
  /usr/libexec/PlistBuddy -c 'Print :CFBundleURLTypes:0:CFBundleURLSchemes' "$app/Info.plist" | grep -q "^ *$reversed\$" \
    || { echo "reversed client id missing from Info.plist" >&2; exit 1; }
fi
ents="$(codesign -d --entitlements - --xml "$app" 2>/dev/null || true)"
if grep -q "aps-environment\|com.apple.developer.applesignin" <<<"$ents"; then
  echo "dev build carries push or Sign in with Apple entitlements" >&2; exit 1
fi
echo "bundle $bid ok; Google return URL ok; no push / Apple entitlements"

[[ "$build_only" == "--build-only" ]] && { echo "built: $app"; exit 0; }
echo "== install and launch on $device"
xcrun devicectl device install app --device "$device" "$app"
xcrun devicectl device process launch --device "$device" kz.boombala.app.dev
