#!/usr/bin/env bash
# Inspect a built store binary (Android .aab, iOS .ipa, or a Runner.app folder)
# and fail if it is not a clean production build. Reads only the artifact; never
# prints secrets (the Clerk publishable key is public, only its host is shown).
#
# Usage: scripts/release/verify_release_binary.sh <artifact> <production|staging> [--allow-unsigned]
#   --allow-unsigned  iOS only: skip the entitlement checks for a --no-codesign
#                     probe build. Never valid for an upload.
# Optional environment: MOBILE_API_BASE_URL  the API URL the build must contain.
#
# What it checks (see docs/release/MOBILE_RELEASE_ENGINEERING.md):
#   - no staging authentication in the compiled Dart code (dev login, closed
#     iPhone staging device login, its signing prefix) or in native code;
#   - no payment-provider strings (online payments are off in V1);
#   - production: Clerk key is pk_live_ for a non-development host, no pk_test_,
#     the API URL is the expected https one and not a staging host;
#   - Android: application id, no debuggable flag, dangerous permissions,
#     targetSdk >= 36, versionCode (> EXPECT_MIN_VERSION_CODE when set) and
#     16 KB page-size alignment of 64-bit native libraries;
#   - iOS: bundle id, production entitlements, no get-task-allow, no local
#     networking ATS exception, Google return URL scheme, privacy manifest.
set -euo pipefail
set +x
artifact="${1:-}"; mode="${2:-}"; allow_unsigned="${3:-}"
[[ -e "$artifact" && ( "$mode" == "production" || "$mode" == "staging" ) ]] || {
  echo "usage: $0 <app-release.aab|Runner.ipa|Runner.app> <production|staging> [--allow-unsigned]" >&2; exit 2; }

fail=0
bad() { echo "FAIL: $*" >&2; fail=1; }
ok() { echo "ok:   $*"; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

platform=""; snapshot=""; native=""; app=""
case "$artifact" in
  *.aab)
    platform=android
    unzip -q -o "$artifact" -d "$tmp/x"
    snapshot="$(ls "$tmp"/x/base/lib/arm64-v8a/libapp.so 2>/dev/null || ls "$tmp"/x/base/lib/*/libapp.so | head -1)"
    ;;
  *.ipa)
    platform=ios
    unzip -q -o "$artifact" -d "$tmp/x"
    app="$(ls -d "$tmp"/x/Payload/*.app | head -1)"
    ;;
  *.app)
    platform=ios; app="$artifact"
    ;;
  *) echo "unsupported artifact type" >&2; exit 2;;
esac
if [[ "$platform" == ios ]]; then
  snapshot="$app/Frameworks/App.framework/App"
  native="$app/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Info.plist")"
fi
[[ -f "$snapshot" ]] || { echo "compiled Dart code not found in the artifact" >&2; exit 1; }
strings - "$snapshot" > "$tmp/dart.txt"

# 1. Staging authentication and payment providers must be absent from Dart code.
#    Endpoint paths are what matters: a build without them cannot call the
#    staging-only routes (which the production server also does not mount).
for pat in '/auth/dev-login' '/auth/staging-device/' '/staging-device/challenge' 'private-iphone-staging' \
           'kz.boombala/stage_device_key' 'kaspi' 'freedompay'; do
  if grep -qiF -- "$pat" "$tmp/dart.txt"; then bad "Dart code contains '$pat'"; fi
done
ok "Dart code: no dev-login / staging-device / payment-provider strings checked"

if [[ -n "$native" ]]; then
  for pat in 'private-iphone-staging' 'stage_device_key' 'stage-device-key'; do
    if strings - "$native" | grep -qiF -- "$pat"; then bad "native binary contains '$pat' (BB_STAGE_DEVICE_KEY compiled in)"; fi
  done
  ok "native binary: no closed-iPhone staging key code"
fi

# 2. Clerk key and API URL.
keys="$(grep -oE 'pk_(live|test)_[A-Za-z0-9+/=]{8,}' "$tmp/dart.txt" | sort -u || true)"
api_urls="$(grep -oE 'https://[A-Za-z0-9.:-]+/api/v1/mobile' "$tmp/dart.txt" | sort -u || true)"
decode_host() { # Clerk key = pk_<kind>_ + base64("<frontend host>$"); AOT strings may glue extra bytes on
  python3 - "$1" <<'PYX' 2>/dev/null || echo "?"
import base64,sys
b=sys.argv[1].split("_",2)[2]
for n in range(len(b),7,-1):
    s=b[:n]+"="*(-n%4)
    try: t=base64.b64decode(s,validate=True).decode()
    except Exception: continue
    if t.endswith("$") and "." in t: print(t[:-1]); break
else: print("?")
PYX
}
if [[ "$mode" == production && "${EXPECT_SOCIAL_AUTH:-true}" == "false" ]]; then
  # Option A: local phone + password only. No Clerk key and no Google client may be compiled in.
  [[ -z "$keys" ]] && ok "social auth off: no Clerk publishable key compiled in" || bad "a Clerk publishable key is compiled into a build that must have social auth off"
  grep -qE '[0-9]{6,}-[a-z0-9]{8,}\.apps\.googleusercontent\.com' "$tmp/dart.txt" && bad "a Google OAuth client ID is compiled into a build that must have social auth off"
fi
if [[ "$mode" == production && "${EXPECT_SOCIAL_AUTH:-true}" != "false" ]]; then
  [[ -n "$keys" ]] || bad "no Clerk publishable key compiled in"
  for k in $keys; do
    h="$(decode_host "$k")"
    [[ "$h" != "?" ]] || bad "could not decode the Clerk key host"
    [[ "$k" == pk_live_* ]] || bad "a pk_test_ Clerk key is compiled into a production build (host $h)"
    [[ "$h" != *.accounts.dev ]] || bad "Clerk key points at a development instance ($h)"
  done
  [[ -z "$keys" ]] || ok "Clerk key host(s): $(for k in $keys; do decode_host "$k"; done | tr '\n' ' ')"
  # Release AOT drops the closed-iPhone staging origin (verified on a probe build),
  # so any staging host or port in a production binary is a failure.
  grep -qiE 'mobile-staging|:18443' "$tmp/dart.txt" && bad "closed-iPhone staging origin compiled in"
  for u in $api_urls; do
    case "$u" in *staging*|*stage*|*localhost*|*127.0.0.1*|*.invalid*|*example*) bad "non-production API URL compiled in: $u";; esac
  done
  if [[ -n "${MOBILE_API_BASE_URL:-}" ]]; then
    grep -qF -- "$MOBILE_API_BASE_URL" "$tmp/dart.txt" && ok "expected API URL present" || bad "expected MOBILE_API_BASE_URL is not in the binary"
  fi
fi
echo "info: API URLs in Dart code: $(echo $api_urls)"

# 3. Platform metadata.
if [[ "$platform" == android ]]; then
  # The bundle manifest is protobuf: dump it with aapt2 (Android SDK build-tools).
  sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
  aapt2="$(ls "$sdk"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1)"
  [[ -x "$aapt2" ]] || { echo "aapt2 not found (install Android SDK build-tools or set ANDROID_HOME)" >&2; exit 1; }
  mkdir "$tmp/proto"
  cp "$tmp/x/base/manifest/AndroidManifest.xml" "$tmp/x/base/resources.pb" "$tmp/proto/"
  (cd "$tmp/proto" && zip -q ../proto.apk AndroidManifest.xml resources.pb)
  "$aapt2" dump xmltree --file AndroidManifest.xml "$tmp/proto.apk" > "$tmp/manifest.txt"
  python3 - "$tmp/manifest.txt" > "$tmp/manifest.kv" <<'PYX'
import re,sys
lines=open(sys.argv[1]).read().splitlines()
elem=None
for l in lines:
    m=re.match(r'\s*E: (\S+)',l)
    if m: elem=m.group(1); continue
    a=re.match(r'\s*A: (?:\S*:)?([A-Za-z]+)(?:\(0x[0-9a-f]+\))?=(.*?)(?: \(Raw:.*)?$',l)
    if not a: continue
    k,v=a.group(1),a.group(2).strip('"')
    if elem=='manifest' and k=='package': print('package',v)
    if elem=='uses-permission' and k=='name': print('perm',v)
    if elem=='application' and k=='debuggable': print('debuggable',v)
PYX
  pkg="$(awk '$1=="package"{print $2}' "$tmp/manifest.kv")"
  [[ "$pkg" == kz.boombala.app ]] && ok "applicationId kz.boombala.app" || bad "applicationId is '$pkg', expected kz.boombala.app"
  grep -qE '^debuggable (true|0xffffffff)' "$tmp/manifest.kv" && bad "manifest declares android:debuggable=true" || ok "not debuggable"
  perms="$(awk '$1=="perm"{print $2}' "$tmp/manifest.kv" | sort -u)"
  echo "info: uses-permission: $(echo $perms)"
  for p in CAMERA RECORD_AUDIO ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION ACCESS_BACKGROUND_LOCATION READ_CONTACTS \
           READ_PHONE_STATE READ_PHONE_NUMBERS READ_SMS RECEIVE_SMS SEND_SMS READ_CALL_LOG READ_EXTERNAL_STORAGE \
           WRITE_EXTERNAL_STORAGE READ_MEDIA_IMAGES READ_MEDIA_VIDEO MANAGE_EXTERNAL_STORAGE SYSTEM_ALERT_WINDOW \
           REQUEST_INSTALL_PACKAGES QUERY_ALL_PACKAGES; do
    if grep -qx "android.permission.$p" <<<"$perms"; then bad "unexpected permission android.permission.$p"; fi
  done
  # Adult Closed Testing ships without push: no notification permission.
  if [[ "${ALLOW_BEYOND_ADULT_CT:-false}" != "true" ]]; then
    if grep -qx "android.permission.POST_NOTIFICATIONS" <<<"$perms"; then bad "POST_NOTIFICATIONS present (push is off in Adult CT)"; fi
    if grep -qx "com.google.android.c2dm.permission.RECEIVE" <<<"$perms"; then bad "c2dm RECEIVE present (push is off in Adult CT)"; fi
  fi
  if grep -q 'AD_ID' <<<"$perms"; then bad "AD_ID permission present (Play ads declaration says no ads)"; fi
  ok "permission review done"
  # targetSdk >= 36, versionCode (> EXPECT_MIN_VERSION_CODE when given) and Google Play's
  # 16 KB page-size rule for 64-bit native libraries (see check_android_platform.py).
  if python3 -I "$(dirname "$0")/check_android_platform.py" "$artifact" > "$tmp/platform.txt" 2>&1; then
    sed 's/^/      /' "$tmp/platform.txt"; ok "targetSdk / versionCode / 16 KB page size"
  else
    sed 's/^/      /' "$tmp/platform.txt" >&2; bad "android platform checks failed (targetSdk / versionCode / 16 KB page size)"
  fi
else
  plist="$app/Info.plist"
  pb() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist" 2>/dev/null; }
  bid="$(pb CFBundleIdentifier)"
  [[ "$bid" == kz.boombala.app ]] && ok "bundle id $bid" || bad "bundle id is $bid, expected kz.boombala.app"
  echo "info: version $(pb CFBundleShortVersionString) ($(pb CFBundleVersion))"
  pb NSAppTransportSecurity:NSAllowsLocalNetworking >/dev/null && bad "NSAllowsLocalNetworking present in a store build" || ok "no local-networking ATS exception"
  pb NSAppTransportSecurity:NSAllowsArbitraryLoads >/dev/null && bad "NSAllowsArbitraryLoads present"
  schemes="$(pb CFBundleURLTypes:0:CFBundleURLSchemes | tr -d ' ' | grep -v '^Array\|^[{}]$' || true)"
  grep -q '^com\.googleusercontent\.apps\.' <<<"$schemes" && ok "Google return URL scheme present" || bad "Google reversed client id URL scheme missing"
  echo "info: usage descriptions: $(grep -oE 'NS[A-Za-z]+UsageDescription' "$plist" 2>/dev/null | sort -u | tr '\n' ' ' || plutil -p "$plist" | grep -oE 'NS[A-Za-z]+UsageDescription' | sort -u | tr '\n' ' ')"
  [[ -f "$app/PrivacyInfo.xcprivacy" ]] && ok "PrivacyInfo.xcprivacy bundled" || bad "PrivacyInfo.xcprivacy missing"
  enc="$(pb ITSAppUsesNonExemptEncryption || echo absent)"
  echo "info: ITSAppUsesNonExemptEncryption = $enc (owner decision, see CREDENTIALS_AND_EXTERNAL_SETTINGS.md)"
  if codesign -d "$app" >/dev/null 2>&1; then
    codesign --verify --strict "$app" 2>/dev/null && ok "code signature verifies" || bad "code signature does not verify"
    codesign -d --entitlements - --xml "$app" 2>/dev/null > "$tmp/ent.plist" || true
    ent() { /usr/libexec/PlistBuddy -c "Print :$1" "$tmp/ent.plist" 2>/dev/null; }
    [[ "$(ent aps-environment)" == production ]] && ok "aps-environment production" || bad "aps-environment is '$(ent aps-environment)', expected production"
    ent com.apple.developer.applesignin | grep -q Default && ok "Sign in with Apple entitlement" || bad "Sign in with Apple entitlement missing"
    [[ "$(ent get-task-allow)" == true ]] && bad "get-task-allow=true (development-signed build)"
    team="$(ent com.apple.developer.team-identifier || true)"; echo "info: signing team ${team:-unknown}"
  elif [[ "$allow_unsigned" == "--allow-unsigned" ]]; then
    echo "warn: unsigned app, entitlement checks skipped (probe only, not uploadable)"
  else
    bad "app is not code-signed"
  fi
fi

[[ $fail -eq 0 ]] && echo "RESULT: PASS ($platform, $mode)" || { echo "RESULT: FAIL ($platform, $mode)" >&2; exit 1; }
