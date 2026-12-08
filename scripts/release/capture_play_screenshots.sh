#!/usr/bin/env bash
# Capture clean Play Store phone screenshots from a connected physical device or emulator
# running a release build against the approved staging/production catalog.
# Usage: scripts/release/capture_play_screenshots.sh [output_dir]   (default: ./play_screenshots)
# It enables Android demo mode (clean status bar), then pauses for you to open each screen.
set -euo pipefail
adb="${ADB:-$HOME/Library/Android/sdk/platform-tools/adb}"; command -v "$adb" >/dev/null || adb=adb
out="${1:-./play_screenshots}"; mkdir -p "$out"
"$adb" get-state >/dev/null || { echo "no device connected" >&2; exit 1; }
"$adb" shell settings put global sysui_demo_allowed 1
"$adb" shell am broadcast -a com.android.systemui.demo -e command enter >/dev/null
"$adb" shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 1000 >/dev/null
"$adb" shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false >/dev/null
"$adb" shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 >/dev/null
"$adb" shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false >/dev/null
trap '"$adb" shell am broadcast -a com.android.systemui.demo -e command exit >/dev/null' EXIT
names=(01_home 02_prices_rules 03_tickets 04_ticket_qr 05_birthdays 06_birthday_request_sent 07_profile_children 08_promotions_news)
for n in "${names[@]}"; do
  read -r -p "Open screen '$n' on the device, then press Enter to capture... "
  "$adb" exec-out screencap -p > "$out/$n.png"
  echo "saved $out/$n.png"
done
echo "Check: no test branch names, no fixture tickets, no real customer data, prices match the approved catalog."
