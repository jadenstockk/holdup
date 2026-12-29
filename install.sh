#!/bin/bash
# Builds holdup, asks a few questions, and installs it as a protected service. Run: ./install.sh
# Run it again to upgrade. Your settings, key and log are kept.
set -euo pipefail
cd "$(dirname "$0")"
D=/Library/Holdup; B=Holdup.app/Contents/MacOS/holdup
L=/Library/LaunchDaemons/local.holdup.plist; G=/Library/LaunchAgents/local.holdup.menubar.plist

if [ "${1:-}" != --as-root ]; then
  [ "$(id -u)" != 0 ] || { echo "Run it without sudo: ./install.sh (it asks for your password when needed)"; exit 1; }
  xcode-select -p >/dev/null 2>&1 || { echo "First install Apple's command line tools: xcode-select --install"; exit 1; }
  echo "Building..."; ./build.sh
  # Setup says whether Apple Intelligence is ready. When there are settings already, say it here.
  if [ -f "$D/config.json" ]; then ./holdup --base "$D" _ready; else ./holdup setup config.json; fi
  echo; echo "  An administrator's password is needed to install."
  exec sudo ./install.sh --as-root
fi

[ "$(id -u)" = 0 ]
install -d -o root -g wheel -m 755 "$D" "$D/new"
rm -rf "$D/new/Holdup.app"; cp -R Holdup.app "$D/new/"; chown -R root:wheel "$D/new/Holdup.app"; chmod -R go-w "$D/new/Holdup.app"
if [ -f "$D/config.json" ]; then cp "$D/config.json" "$D/new/config.json"; else install -o root -g wheel -m 644 config.json "$D/new/config.json"; fi
"$D/new/$B" --base "$D/new" check

# Bring back the log an earlier uninstall saved.
if [ ! -f "$D/requests.jsonl" ] && [ -f requests-backup.jsonl ]; then install -o root -g wheel -m 600 requests-backup.jsonl "$D/requests.jsonl"; fi

# Only people who chose OpenRouter need a key.
[ -f "$D/openrouter.key" ] || ! "$D/new/$B" --base "$D/new" needs-key || { echo "  Create a key at https://openrouter.ai/keys, ideally with a small spending limit."; "$D/new/$B" --base "$D" key; }
launchctl bootout system/local.holdup 2>/dev/null || true
rm -rf "$D/Holdup.app" "$D/holdup"; mv "$D/new/Holdup.app" "$D/"; mv "$D/new/config.json" "$D/config.json"; rmdir "$D/new"
mkdir -p /usr/local/bin; ln -sf "$D/$B" /usr/local/bin/holdup
cat > "$L" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.holdup</string>
<key>ProgramArguments</key><array><string>/Library/Holdup/Holdup.app/Contents/MacOS/holdup</string><string>run</string></array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
<key>StandardOutPath</key><string>/Library/Holdup/service.log</string>
<key>StandardErrorPath</key><string>/Library/Holdup/service.log</string>
</dict></plist>
P
chown root:wheel "$L"; chmod 644 "$L"
for i in 1 2 3 4 5; do launchctl bootstrap system "$L" 2>/dev/null && break; sleep 1; done
launchctl print system/local.holdup >/dev/null

# The menu bar app starts at login, as the person logging in.
cat > "$G" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.holdup.menubar</string>
<key>ProgramArguments</key><array><string>/Library/Holdup/Holdup.app/Contents/MacOS/holdup</string><string>menubar</string></array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>LimitLoadToSessionType</key><string>Aqua</string><key>ProcessType</key><string>Interactive</string>
</dict></plist>
P
chown root:wheel "$G"; chmod 644 "$G"
if [ -n "${SUDO_UID:-}" ]; then
  launchctl bootout "gui/$SUDO_UID/local.holdup.menubar" 2>/dev/null || true
  for i in 1 2 3 4 5; do launchctl bootstrap "gui/$SUDO_UID" "$G" 2>/dev/null && break; sleep 1; done
fi
echo; echo "  Installed. Look for the little hand in your menu bar, or type: holdup"; echo
