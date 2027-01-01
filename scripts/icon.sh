#!/bin/zsh
# Turns the drawings in art/ into the app icon and splash picture.
set -e
cd "${0:A:h}/../art"
swift - <<'S'
import AppKit
func draw(_ file: String, _ size: Int, _ out: String) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSImage(contentsOfFile: file)!.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    try! r.representation(using: .png, properties: [:])!.write(to: URL(filePath: out))
}
try? FileManager.default.createDirectory(atPath: "Octothumb.iconset", withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] { draw("icon.svg", s, "Octothumb.iconset/icon_\(s)x\(s).png"); draw("icon.svg", s * 2, "Octothumb.iconset/icon_\(s)x\(s)@2x.png") }
draw("octothumb.svg", 512, "octothumb.png")
S
iconutil -c icns Octothumb.iconset
rm -r Octothumb.iconset
