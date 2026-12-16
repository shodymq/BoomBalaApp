#!/usr/bin/env bash
# Owner-run, read-only readiness check of the LOCAL signing environment.
# Never reads or prints a password. Does not open the keystore.
set -u
ks="${ANDROID_KEYSTORE_PATH:-$HOME/BoomBalaKeys/boombala-upload.jks}"
ok(){ echo "ok    $*"; }; bad(){ echo "FAIL  $*"; rc=1; }; rc=0
[[ -f "$ks" ]] && ok "keystore present" || bad "keystore missing: $ks"
[[ "$(stat -f '%Lp' "$ks" 2>/dev/null)" =~ ^(600|400)$ ]] && ok "keystore mode 600/400" || bad "keystore permissions"
[[ "$(stat -f '%Lp' "$(dirname "$ks")" 2>/dev/null)" == 700 ]] && ok "key dir mode 700" || bad "key dir not 700"
root="$(cd "$(dirname "$0")/../.." && pwd)"; case "$ks" in "$root"/*) bad "keystore inside repo";; *) ok "keystore outside repo";; esac
git -C "$root" ls-files | grep -Ei '\.(jks|keystore|p12)$|key\.properties' >/dev/null && bad "key material tracked by git" || ok "no key material tracked by git"
kt="/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool"; [[ -x "$kt" ]] || kt="$(command -v keytool || true)"; [[ -n "$kt" ]] && ok "keytool found" || bad "keytool missing"
command -v flutter >/dev/null && ok "flutter $(flutter --version 2>/dev/null | head -1 | cut -d' ' -f2)" || bad "flutter missing"
ls "$HOME/Library/Android/sdk/build-tools" >/dev/null 2>&1 && ok "android build-tools: $(ls "$HOME/Library/Android/sdk/build-tools" | tail -1)" || bad "android sdk build-tools missing"
[[ -z "$(git -C "$root" status --porcelain --untracked-files=no)" ]] && ok "working tree clean" || bad "working tree has tracked changes"
echo "HEAD $(git -C "$root" rev-parse HEAD)"
exit $rc
