#!/bin/bash
# Stops holdup, restores websites, folders and admin rights, then removes it. Run: sudo ./uninstall.sh
# Your settings and log are saved here, and install.sh picks them up again. Screen time history stays in your Library.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }
cd "$(dirname "$0")"
D=/Library/Holdup; B=$D/Holdup.app/Contents/MacOS/holdup; [ -x "$B" ] || B=$D/holdup
[ -x "$B" ] || { echo "holdup isn't installed."; exit 1; }
[ -z "${SUDO_UID:-}" ] || launchctl bootout "gui/$SUDO_UID/local.holdup.menubar" 2>/dev/null || true
launchctl bootout system/local.holdup 2>/dev/null || true
"$B" release
keep() {
  [ -f "$D/$1" ] || return 0
  [ ! -f "$2" ] || mv -f "$2" "$2.old"
  cp "$D/$1" "$2"; chmod 600 "$2"; [ -z "${SUDO_UID:-}" ] || chown "$SUDO_UID:${SUDO_GID:-20}" "$2"
}
keep requests.jsonl requests-backup.jsonl; keep config.json config.json
rm -f /Library/LaunchDaemons/local.holdup.plist /Library/LaunchAgents/local.holdup.menubar.plist /usr/local/bin/holdup
rm -rf "$D"
echo "Removed. Your settings and log were saved in this folder."
