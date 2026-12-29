#!/bin/bash
# Turns icon.svg into the app icon and the README image. Only needed after changing the drawing.
set -euo pipefail
cd "$(dirname "$0")"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir "$T/holdup.iconset"
cat > "$T/draw.swift" <<'S'
import AppKit
let a = CommandLine.arguments, n = Int(a[3])!, image = NSImage(contentsOfFile: a[1])!
let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); image.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
S
swiftc "$T/draw.swift" -o "$T/draw"
for s in 16 32 128 256 512; do "$T/draw" icon.svg "$T/holdup.iconset/icon_${s}x$s.png" $s; "$T/draw" icon.svg "$T/holdup.iconset/icon_${s}x$s@2x.png" $((s * 2)); done
iconutil -c icns "$T/holdup.iconset" -o holdup.icns
"$T/draw" icon.svg icon.png 512
[ -z "${1:-}" ] || "$T/draw" menubar.svg "$1" 180
