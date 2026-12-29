#!/bin/bash
# The rules for what counts as active time, without a screen.
cd "$(dirname "$0")/.."; T=$(mktemp -d); trap 'rm -rf $T' EXIT
cp test/meter.swift $T/main.swift; swiftc -suppress-warnings $(ls src/*.swift | grep -v main.swift) $T/main.swift -o $T/meter && $T/meter --activity $T/days
