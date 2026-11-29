// Renders Daybreak's app icon: the SF Symbol "rays" (a ring of light) in white on charcoal, in
// the standard macOS icon shape (rounded square inside the 1024 px canvas with Apple's margins).
// Run: swift tools/make_icon.swift App/Resources/AppIcon.iconset && iconutil -c icns ...
import AppKit

func render(size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    let body = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185 * s, yRadius: 185 * s)

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.shadowBlurRadius = 24 * s
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor.white.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Charcoal, slightly lighter at the top, like Apple's dark app icons.
    let gradient = NSGradient(colors: [
        NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1),
        NSColor(srgbRed: 0.20, green: 0.20, blue: 0.21, alpha: 1),
    ], atLocations: [0, 1], colorSpace: .sRGB)!
    gradient.draw(in: shape, angle: 90)

    let config = NSImage.SymbolConfiguration(pointSize: 470 * s, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    if let symbol = NSImage(systemSymbolName: "rays", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
        let r = NSRect(x: body.midX - symbol.size.width / 2, y: body.midY - symbol.size.height / 2,
                       width: symbol.size.width, height: symbol.size.height)
        symbol.draw(in: r)
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(base * scale)
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! render(size: px).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
