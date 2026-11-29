// Composes annotated marketing screenshots: a screenshot on a charcoal canvas with amber arrows and labels.
// Usage: swift tools/annotate.swift <raw folder> <output folder>
import AppKit

let raw = URL(fileURLWithPath: CommandLine.arguments[1])
let out = URL(fileURLWithPath: CommandLine.arguments[2])
let amber = NSColor(srgbRed: 1.0, green: 0.70, blue: 0.14, alpha: 1)
let background = NSColor(srgbRed: 0.085, green: 0.085, blue: 0.095, alpha: 1)

struct Callout {
    let text: String
    let at: CGPoint        // label top-left, canvas coordinates (top-left origin)
    let width: CGFloat
    let target: CGPoint    // arrow tip, canvas coordinates
}

func draw(name: String, canvas: CGSize, title: String, subtitle: String?,
          images: [(file: String, crop: CGRect?, origin: CGPoint, scale: CGFloat)], callouts: [Callout]) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas.width), pixelsHigh: Int(canvas.height),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let H = canvas.height
    func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height) }
    func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: H - p.y) }

    background.setFill()
    CGRect(origin: .zero, size: canvas).fill()

    let titleAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 46, weight: .bold), .foregroundColor: NSColor.white]
    (title as NSString).draw(at: flip(CGPoint(x: 60, y: 56 + 46)), withAttributes: titleAttrs)
    if let subtitle {
        let subAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 26, weight: .regular),
                                                       .foregroundColor: NSColor(white: 0.72, alpha: 1)]
        (subtitle as NSString).draw(at: flip(CGPoint(x: 62, y: 118 + 26)), withAttributes: subAttrs)
    }

    for item in images {
        guard let image = NSImage(contentsOf: raw.appendingPathComponent(item.file)),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
        let crop = item.crop ?? CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
        guard let part = cg.cropping(to: crop) else { continue }
        let size = CGSize(width: crop.width * item.scale, height: crop.height * item.scale)
        let rect = flip(CGRect(origin: item.origin, size: size))
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 40
        shadow.shadowOffset = NSSize(width: 0, height: -12)
        shadow.set()
        let clip = NSBezierPath(roundedRect: rect, xRadius: 18, yRadius: 18)
        NSColor.black.setFill()
        clip.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        clip.addClip()
        NSGraphicsContext.current?.cgContext.interpolationQuality = .high
        NSGraphicsContext.current?.cgContext.draw(part, in: rect)
        NSGraphicsContext.restoreGraphicsState()
    }

    let labelAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 30, weight: .semibold),
                                                     .foregroundColor: NSColor.white]
    for c in callouts {
        let text = NSAttributedString(string: c.text, attributes: labelAttrs)
        let bounds = text.boundingRect(with: CGSize(width: c.width, height: 400), options: [.usesLineFragmentOrigin])
        let box = CGRect(x: c.at.x, y: c.at.y, width: c.width, height: ceil(bounds.height))
        text.draw(with: flip(box), options: [.usesLineFragmentOrigin])
        // Arrow from the side of the label facing the target; straight up when the target is above the label.
        let textRight = box.minX + min(bounds.width, c.width)
        let fromRight = c.target.x > box.midX
        let above = c.target.y < box.minY - 30 && c.target.x > box.minX - 40 && c.target.x < textRight + 40
        let start = above
            ? CGPoint(x: min(max(c.target.x, box.minX + 20), textRight - 20), y: box.minY - 12)
            : CGPoint(x: fromRight ? textRight + 16 : box.minX - 16, y: box.midY)
        let path = NSBezierPath()
        path.lineWidth = 5
        path.lineCapStyle = .round
        path.move(to: flip(start))
        let control = above ? CGPoint(x: start.x, y: (start.y + c.target.y) / 2) : CGPoint(x: (start.x + c.target.x) / 2, y: start.y)
        path.curve(to: flip(c.target), controlPoint1: flip(control), controlPoint2: flip(control))
        amber.setStroke()
        path.stroke()
        // Arrowhead along the final direction (control → target).
        let angle = atan2(c.target.y - control.y, c.target.x - control.x)
        let head = NSBezierPath()
        let len: CGFloat = 22
        let tip = c.target
        let a1 = CGPoint(x: tip.x - len * cos(angle - .pi / 7), y: tip.y - len * sin(angle - .pi / 7))
        let a2 = CGPoint(x: tip.x - len * cos(angle + .pi / 7), y: tip.y - len * sin(angle + .pi / 7))
        head.move(to: flip(tip)); head.line(to: flip(a1)); head.line(to: flip(a2)); head.close()
        amber.setFill()
        head.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    print("wrote \(name)")
}

// 1. The panel (raw 870×1000 @2x). Crop away the background beside the panel.
let px: CGFloat = 550, py: CGFloat = 190
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: px + x - 36, y: py + y) }
draw(name: "1-panel.png", canvas: CGSize(width: 1900, height: 1200),
     title: "Daybreak", subtitle: "Reopen yesterday’s Claude Code sessions in one click. Free, native, nothing uploaded.",
     images: [("shot_panel.png", CGRect(x: 36, y: 0, width: 800, height: 944), CGPoint(x: px, y: py), 1)],
     callouts: [
        Callout(text: "Lives in your menu bar. Click, or press ⌥⌘R", at: CGPoint(x: 60, y: 200), width: 420, target: p(70, 34)),
        Callout(text: "Already open? Marked, never opened twice", at: CGPoint(x: 60, y: 400), width: 420, target: p(66, 236)),
        Callout(text: "Tick only what you need today", at: CGPoint(x: 60, y: 560), width: 420, target: p(66, 362)),
        Callout(text: "Opens in Terminal", at: CGPoint(x: 60, y: 1074), width: 420, target: p(56, 903)),
        Callout(text: "Choose the day (Pro: any range, soon)", at: CGPoint(x: 1430, y: 260), width: 430, target: p(820, 122)),
        Callout(text: "“Show” jumps to its tab", at: CGPoint(x: 1430, y: 400), width: 430, target: p(820, 237)),
        Callout(text: "Title, model, time and your last message for every session", at: CGPoint(x: 1430, y: 560), width: 430, target: p(760, 429)),
        Callout(text: "Adds them as tabs in the same window", at: CGPoint(x: 1430, y: 1058), width: 430, target: p(826, 903)),
     ])

// 2. Morning notification (raw 700×128 @2x), shown larger.
draw(name: "2-morning-reminder.png", canvas: CGSize(width: 1900, height: 760),
     title: "Good morning", subtitle: "Once a day, when you come back to your Mac.",
     images: [("shot_notification.png", CGRect(x: 8, y: 12, width: 684, height: 112), CGPoint(x: 560, y: 300), 1.15)],
     callouts: [
        Callout(text: "Counts the sessions you haven’t reopened yet", at: CGPoint(x: 60, y: 560), width: 470, target: CGPoint(x: 760, y: 400)),
        Callout(text: "Hover → Options → Resume All or Choose…", at: CGPoint(x: 1420, y: 560), width: 440, target: CGPoint(x: 1300, y: 400)),
     ])

// 3. Tabs (raw 1720×76 @2x).
draw(name: "3-tabs.png", canvas: CGSize(width: 1900, height: 640),
     title: "One window. One tab per project.", subtitle: "Each tab continues its conversation exactly where you left it.",
     images: [("shot_tabs.png", nil, CGPoint(x: 90, y: 300), 1)],
     callouts: [
        Callout(text: "Named after the project, not a session ID", at: CGPoint(x: 120, y: 470), width: 560, target: CGPoint(x: 318, y: 372)),
        Callout(text: "Add more later: they join the same window", at: CGPoint(x: 1120, y: 470), width: 620, target: CGPoint(x: 1530, y: 372)),
     ])

// 4. Settings, top and Pro (raw 960×1344 @2x each), side by side.
let s: CGFloat = 0.62
func t(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 160 + x * s, y: 200 + y * s) }
func b(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 960 + x * s, y: 200 + y * s) }
draw(name: "4-settings.png", canvas: CGSize(width: 1900, height: 1100),
     title: "Simple settings", subtitle: "Looks and behaves like the rest of macOS.",
     images: [("shot_settings_top.png", nil, CGPoint(x: 160, y: 200), s), ("shot_settings_pro.png", nil, CGPoint(x: 960, y: 200), s)],
     callouts: [
        Callout(text: "Pro, coming soon: any date range, search, Codex & Gemini, pinned projects", at: CGPoint(x: 1560, y: 560), width: 300, target: b(860, 830)),
        Callout(text: "Only reads ~/.claude. Nothing is uploaded.", at: CGPoint(x: 1560, y: 880), width: 300, target: b(880, 1265)),
     ])
