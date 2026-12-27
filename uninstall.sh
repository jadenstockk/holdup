#!/bin/bash
# Stops holdup, restores websites, folders and admin rights, then removes it. Run: sudo ./uninstall.sh
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }
cd "$(dirname "$0")"
launchctl bootout system/local.holdup 2>/dev/null || true
/Library/Holdup/holdup release
if [ -f /Library/Holdup/requests.jsonl ]; then cp /Library/Holdup/requests.jsonl ./requests-backup.jsonl; echo "Your request log was saved to requests-backup.jsonl"; fi
rm -f /Library/LaunchDaemons/local.holdup.plist /usr/local/bin/holdup
rm -rf /Library/Holdup
echo "Removed."
