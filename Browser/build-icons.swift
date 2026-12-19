// Compile the website's existing SVG favicon for Chromium's PNG toolbar API.
// Run from the project root with swift Browser/build-icons.swift.
import AppKit

let folder = URL(fileURLWithPath: "Browser/WebExtension", isDirectory: true)
guard let mark = NSImage(contentsOf: folder.appendingPathComponent("shield.svg")) else { exit(1) }
for size in [16, 32, 48, 128] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    mark.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!
        .write(to: folder.appendingPathComponent("shield-\(size).png"))
}
