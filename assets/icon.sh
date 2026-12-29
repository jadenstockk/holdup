#!/bin/bash
# Draws the pictures, then turns them into the app icon and the README images. Only needed after changing draw.py.
set -euo pipefail
cd "$(dirname "$0")"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir "$T/holdup.iconset"
python3 draw.py
cat > "$T/draw.swift" <<'S'
import AppKit
let a = CommandLine.arguments, w = Int(a[3])!, h = a.count > 4 ? Int(a[4])! : w, image = NSImage(contentsOfFile: a[1])!
let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high
image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
S
swiftc "$T/draw.swift" -o "$T/draw"
for s in 16 32 128 256 512; do "$T/draw" icon.svg "$T/holdup.iconset/icon_${s}x$s.png" $s; "$T/draw" icon.svg "$T/holdup.iconset/icon_${s}x$s@2x.png" $((s * 2)); done
iconutil -c icns "$T/holdup.iconset" -o holdup.icns
"$T/draw" icon.svg icon.png 512; "$T/draw" banner.svg banner.png 1600 520
