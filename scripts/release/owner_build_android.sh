#!/usr/bin/env bash
# Owner-run, interactive production-AAB build. Run it ON THE OWNER'S OWN MAC, in
# their own terminal. The keystore password is typed here, hidden, and lives
# only in this process's memory: it is never an argument, never written to a
# file, never printed, never sent anywhere (not to GitHub, chat or an agent).
#
# Usage:  scripts/release/owner_build_android.sh [production|staging]
#
# What it does, in order:
#   1. Checks the keystore file and permissions.
#   2. Asks for the keystore password (hidden) and proves it opens the store.
#   3. Prints the upload certificate SHA-256 / SHA-1 FROM THE KEYSTORE and asks
#      the owner to confirm the SHA-256 against the value they recorded when
#      the key was created (nothing is taken on trust).
#   4. Reads the remaining (non-secret) build configuration from the existing
#      environment or asks for it; refuses placeholders.
#   5. Calls scripts/release/build_android_release.sh, which rebuilds, checks
#      that the bundle is signed by exactly that certificate, and runs
#      verify_release_binary.sh (targetSdk, 16 KB, package, permissions, dev
#      bypass strings).
#   6. Does NOT upload anything. Upload to Play Console is a separate owner step.
#
# Google's app-signing certificate (the SHA-256 shown in Play Console under App
# integrity) is NOT the key this script signs with; it is only informational
# here and is what Google Cloud / Clerk need for Play-installed builds.
set -euo pipefail
set +x
umask 077

mode="${1:-production}"
[[ "$mode" == "production" || "$mode" == "staging" ]] || { echo "usage: $0 [production|staging]" >&2; exit 2; }
root="$(cd "$(dirname "$0")/../.." && pwd)"

ks="${ANDROID_KEYSTORE_PATH:-$HOME/BoomBalaKeys/boombala-upload.jks}"
alias_name="${ANDROID_KEY_ALIAS:-upload}"
[[ -f "$ks" ]] || { echo "keystore not found: $ks" >&2; exit 2; }
perm="$(stat -f '%Lp' "$ks" 2>/dev/null || stat -c '%a' "$ks")"
[[ "$perm" == "600" || "$perm" == "400" ]] || { echo "keystore permissions are $perm; run: chmod 600 \"$ks\"" >&2; exit 2; }
case "$ks" in
  "$root"/*) echo "refusing: the keystore must live outside the repository" >&2; exit 2;;
esac

jbr="/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin"
keytool_bin="$jbr/keytool"; [[ -x "$keytool_bin" ]] || keytool_bin="$(command -v keytool || true)"
[[ -n "$keytool_bin" ]] || { echo "keytool not found (install Android Studio)" >&2; exit 2; }

# 2. Password: hidden prompt, kept in a shell variable that is exported only to
#    the child build process (the child reads it from its environment).
if [[ -n "${ZSH_VERSION:-}" ]]; then
  read -rs "ANDROID_KEYSTORE_PASSWORD?Keystore password (hidden): "
else
  read -rsp "Keystore password (hidden): " ANDROID_KEYSTORE_PASSWORD
fi
echo
[[ -n "$ANDROID_KEYSTORE_PASSWORD" ]] || { echo "empty password" >&2; exit 2; }
export ANDROID_KEYSTORE_PASSWORD
export ANDROID_KEY_PASSWORD="$ANDROID_KEYSTORE_PASSWORD"   # PKCS12: key password == store password
export ANDROID_KEYSTORE_PATH="$ks" ANDROID_KEY_ALIAS="$alias_name"
trap 'unset ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_PASSWORD' EXIT

# 3. Fingerprints come from the keystore itself. -storepass:env keeps the
#    password out of the process list.
fp="$("$keytool_bin" -list -v -keystore "$ks" -alias "$alias_name" -storepass:env ANDROID_KEYSTORE_PASSWORD 2>/dev/null \
      | grep -E "SHA1:|SHA256:" | sed 's/^ *//')" || true
[[ -n "$fp" ]] || { echo "could not open the keystore with that password/alias" >&2; exit 2; }
echo "Certificate in the keystore (public data):"; echo "$fp"
sha256_ks="$(printf '%s\n' "$fp" | grep SHA256: | sed 's/.*SHA256: *//')"
read -r -p "Does this SHA256 equal the one you recorded when you created the key? [yes/NO] " ok
[[ "$ok" == "yes" ]] || { echo "aborted: fingerprint not confirmed" >&2; exit 2; }
export ANDROID_UPLOAD_CERT_SHA256="$sha256_ks"

# 4. Non-secret configuration. Values already in the environment win.
# Pre-filled non-secret Adult CT configuration (legal routes, Terms version). Values already in the
# environment win; anything missing is asked for below.
cfg="$root/scripts/release/adult_ct_release.env"
if [[ -f "$cfg" ]]; then
  while IFS='=' read -r k v; do
    [[ "$k" =~ ^MOBILE_[A-Z_]+$ ]] || continue
    v="${v%\"}"; v="${v#\"}"
    [[ -n "${!k:-}" ]] || export "$k=$v"
  done < <(grep -E '^MOBILE_[A-Z_]+=' "$cfg")
fi
ask() { # name, prompt
  local n="$1"
  if [[ -z "${!n:-}" ]]; then read -r -p "$2: " "$n"; fi
  [[ -n "${!n}" ]] || { echo "$n is required" >&2; exit 2; }
  export "$n"
}
ask MOBILE_API_BASE_URL "API base URL (https)"
ask MOBILE_PRIVACY_POLICY_URL "Hosted privacy policy URL (https)"
ask MOBILE_PRIVACY_CONSENT_VERSION "Approved consent version (from legal, not a draft)"
ask MOBILE_TERMS_URL "Approved Terms of Use URL (https, RU)"
ask MOBILE_TERMS_VERSION "Approved Terms version (must match the server Legal 2.3 document set)"
export MOBILE_FAMILY_ENABLED="${MOBILE_FAMILY_ENABLED:-false}"
if [[ "$MOBILE_FAMILY_ENABLED" == "true" ]]; then
  ask MOBILE_CHILD_CONSENT_VERSION "Approved child-data (parent/guardian) consent version (from legal, not a draft)"
else
  export MOBILE_CHILD_CONSENT_VERSION="${MOBILE_CHILD_CONSENT_VERSION:-family-off}"
fi
export MOBILE_SOCIAL_AUTH_ENABLED="${MOBILE_SOCIAL_AUTH_ENABLED:-false}"
if [[ "$MOBILE_SOCIAL_AUTH_ENABLED" == "true" ]]; then
  ask MOBILE_CLERK_PUBLISHABLE_KEY "Clerk publishable key (pk_live_... for production)"
  ask MOBILE_GOOGLE_SERVER_CLIENT_ID "Google OAuth Web client ID"
fi
if [[ -z "${EXPECT_MIN_VERSION_CODE:-}" ]]; then
  read -r -p "Last versionCode already uploaded to Play (0 if none): " EXPECT_MIN_VERSION_CODE
  export EXPECT_MIN_VERSION_CODE
fi
export MOBILE_FIREBASE_ENABLED="${MOBILE_FIREBASE_ENABLED:-false}"
export MOBILE_REQUEST_FORMS_ENABLED="${MOBILE_REQUEST_FORMS_ENABLED:-false}"

# A draft legal package must never reach a store build.
for cv in "$MOBILE_PRIVACY_CONSENT_VERSION" "$MOBILE_CHILD_CONSENT_VERSION"; do
case "$(printf '%s' "$cv" | tr 'A-Z' 'a-z')" in
  *draft*|*pending*|*placeholder*|*todo*|*tbd*) echo "consent version looks like a draft/placeholder; legal approval is required first" >&2; exit 2;;
esac
done

# 5. Build and verify. This script never uploads.
"$root/scripts/release/build_android_release.sh" "$mode"

echo
echo "Done. Evidence (no secrets): mobile_app/build/release-evidence-android-$mode.txt"
echo "Artifact: mobile_app/build/app/outputs/bundle/release/app-release.aab"
echo "Nothing was uploaded. Upload to Play Console only after the checklist in docs/release/PLAY_CONSOLE_RUNBOOK.md."
