#!/bin/bash
# Builds holdup, asks a few questions, and installs it as a protected service. Run: ./install.sh
# Run it again to upgrade. Your settings, key and log are kept.
set -euo pipefail
cd "$(dirname "$0")"
D=/Library/Holdup; L=/Library/LaunchDaemons/local.holdup.plist

if [ "${1:-}" != --as-root ]; then
  [ "$(id -u)" != 0 ] || { echo "Run it without sudo: ./install.sh (it asks for your password when needed)"; exit 1; }
  xcode-select -p >/dev/null 2>&1 || { echo "First install Apple's command line tools: xcode-select --install"; exit 1; }
  echo "Building..."; ./build.sh
  [ -f "$D/config.json" ] || ./holdup setup config.json
  echo; echo "  An administrator's password is needed to install."
  exec sudo ./install.sh --as-root
fi

[ "$(id -u)" = 0 ]
install -d -o root -g wheel -m 755 "$D" "$D/new"
install -o root -g wheel -m 755 holdup "$D/new/holdup"
if [ -f "$D/config.json" ]; then cp "$D/config.json" "$D/new/config.json"; else install -o root -g wheel -m 644 config.json "$D/new/config.json"; fi
"$D/new/holdup" --base "$D/new" check

# Replace the early version, which was called unilock.
O=/Library/UniLock
if [ -x "$O/unilock" ]; then
  launchctl bootout system/local.unilock 2>/dev/null || true
  "$O/unilock" release
  for f in openrouter.key requests.jsonl; do if [ -f "$O/$f" ] && [ ! -f "$D/$f" ]; then cp -p "$O/$f" "$D/$f"; fi; done
  rm -f /Library/LaunchDaemons/local.unilock.plist /usr/local/bin/uni /usr/local/bin/unilock
  rm -rf /Library/UniLock
  echo "  Replaced the earlier version and kept its key and log."
fi

[ -f "$D/openrouter.key" ] || { echo "  Create a key at https://openrouter.ai/keys, ideally with a small spending limit."; "$D/new/holdup" key; }
launchctl bootout system/local.holdup 2>/dev/null || true
mv "$D/new/holdup" "$D/holdup"; mv "$D/new/config.json" "$D/config.json"; rmdir "$D/new"
mkdir -p /usr/local/bin; ln -sf "$D/holdup" /usr/local/bin/holdup
cat > "$L" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.holdup</string>
<key>ProgramArguments</key><array><string>/Library/Holdup/holdup</string><string>run</string></array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
<key>StandardOutPath</key><string>/Library/Holdup/service.log</string>
<key>StandardErrorPath</key><string>/Library/Holdup/service.log</string>
</dict></plist>
P
chown root:wheel "$L"; chmod 644 "$L"
for i in 1 2 3 4 5; do launchctl bootstrap system "$L" 2>/dev/null && break; sleep 1; done
launchctl print system/local.holdup >/dev/null
echo; echo "  Installed. Type: holdup"; echo
