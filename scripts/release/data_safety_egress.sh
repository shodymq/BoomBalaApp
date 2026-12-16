#!/usr/bin/env bash
# Runtime egress capture for Data Safety. Runs on the owner's/QA Mac with the emulator.
# Usage: scripts/release/data_safety_egress.sh <signed.apk-or-installed> <avd-name> [seconds]
# Starts the emulator with -tcpdump, you (or the smoke script) exercise the app, then it
# lists every destination IP/DNS name contacted. Expect ONLY the API host (and legal
# pages if opened in a browser). Any other host is a Data Safety finding.
set -euo pipefail
avd="${1:?avd name}"; pcap="${2:-egress.pcap}"
echo "Starting emulator with capture -> $pcap. Run the smoke scenario, then press Enter."
"$HOME/Library/Android/sdk/emulator/emulator" -avd "$avd" -tcpdump "$pcap" -no-snapshot-load >/dev/null 2>&1 &
epid=$!
read -r _
kill "$epid" 2>/dev/null || true; sleep 2
echo "## DNS names queried"; tcpdump -nr "$pcap" 'udp port 53' 2>/dev/null | grep -Eo 'A\? [^ ]+' | sort | uniq -c | sort -rn
echo "## TLS SNI"; tcpdump -nr "$pcap" -A 'tcp port 443' 2>/dev/null | grep -aEo '[a-z0-9.-]+\.(kz|com|net|org|io)' | sort | uniq -c | sort -rn | head -30
echo "## Remote IPs (non-private)"; tcpdump -nr "$pcap" 'tcp' 2>/dev/null | grep -Eo '> [0-9.]+\.443' | sort | uniq -c | sort -rn | head
