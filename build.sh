#!/bin/bash
# Compiles ./holdup. Needs Apple's command line tools: xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"
swiftc ${OPT:--O} src/*.swift -o holdup -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker src/Info.plist

A=Holdup.app/Contents; rm -rf Holdup.app; mkdir -p $A/MacOS $A/Resources
cp holdup $A/MacOS/; cp src/Info.plist $A/; cp assets/holdup.icns assets/icon.png assets/menubar.svg $A/Resources/
codesign --force --sign - --identifier local.holdup holdup
codesign --force --sign - --identifier local.holdup Holdup.app
