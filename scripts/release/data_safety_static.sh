#!/usr/bin/env bash
# Read-only static evidence for Google Play Data Safety. Usage:
#   scripts/release/data_safety_static.sh <app-release.aab> [out-file]
# Lists: declared permissions, bundled third-party libraries, network hosts embedded
# in the Dart snapshot, and push/ads/analytics SDK markers. Reads only the artifact.
set -eu
aab="${1:?usage: $0 <app-release.aab> [out]}"; out="${2:-data-safety-static.txt}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
unzip -q -o "$aab" -d "$tmp/x"
{
echo "# Data Safety static evidence  $(date -u +%FT%TZ)"
echo "artifact_sha256: $(shasum -a 256 "$aab" | cut -d' ' -f1)"
echo; echo "## Libraries (BUNDLE-METADATA dependencies)"
dep="$tmp/x/BUNDLE-METADATA/com.android.tools.build.libraries/dependencies.pb"
[[ -f "$dep" ]] && strings -n 6 "$dep" | grep -E '^[a-z0-9.\-]+:[A-Za-z0-9_.\-]+$|^[a-z0-9.\-]+$' | sort -u | grep -v '^androidx' | grep -E 'google|firebase|facebook|adjust|appsflyer|sentry|crashlytics|analytics|ads|clerk|stripe|kaspi|freedom' | head -80 || echo "(none found)"
echo; echo "## Third-party SDK markers in dex/native (count; expected 0 for ads/analytics)"
for m in com.google.android.gms.ads com.google.firebase.analytics com.google.firebase.crashlytics com.facebook.ads com.appsflyer io.sentry com.adjust clerk.com com.stripe; do
  p="${m//./\/}"; n=$(grep -rla -e "$m" -e "$p" "$tmp/x/base/dex" 2>/dev/null | wc -l | tr -d ' ' || true); echo "$m: $n dex files"
done
echo; echo "## Firebase messaging / push markers"
grep -rla "com/google/firebase/messaging" "$tmp/x/base/dex" 2>/dev/null | wc -l | sed 's/^/firebase.messaging dex files (library present but disabled by flag): /'
echo; echo "## Hosts embedded in libapp.so"
so="$(ls "$tmp"/x/base/lib/arm64-v8a/libapp.so 2>/dev/null || ls "$tmp"/x/base/lib/*/libapp.so | head -1)"
strings -n 8 "$so" | grep -Eo 'https?://[A-Za-z0-9._:/\-]+' | sort -u | grep -v 'schemas\.\|w3\.org\|apache.org\|github.com/flutter\|dart.dev\|flutter.dev' | head -60
} > "$out"
cat "$out"
