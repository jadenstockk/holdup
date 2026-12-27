#!/bin/bash
# Compiles ./holdup. Needs Apple's command line tools: xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"
swiftc -O src/*.swift -o holdup -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker src/Info.plist
codesign --force --sign - --identifier local.holdup holdup
