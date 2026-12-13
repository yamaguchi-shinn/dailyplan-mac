// Draws the DailyPlan app icon (hourglass) and writes App/Resources/AppIcon.icns.
// Usage: swiftc Tools/make_icon.swift -o /tmp/make_icon && /tmp/make_icon <output-dir>
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s, y: s)

    // Background: macOS-style rounded square, 824pt inside 1024 canvas (light, with a hairline)
    let bg = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: NSColor.black.withAlphaComponent(0.25).cgColor)
    NSColor(red: 0.98, green: 0.98, blue: 0.97, alpha: 1).setFill(); bg.fill()
    ctx.restoreGState()
    NSColor.black.withAlphaComponent(0.13).setStroke(); bg.lineWidth = 3; bg.stroke()

    // Black-line hourglass, designed on a 100-unit grid (y down) and mapped into the 824pt square
    func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: 100 + x * 8.24, y: 100 + (100 - y) * 8.24) }
    NSColor(white: 0.05, alpha: 1).setStroke()
    func stroke(_ p: NSBezierPath) { p.lineWidth = 5.5 * 8.24; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.stroke() }
    let caps = NSBezierPath()
    caps.move(to: P(30, 22)); caps.line(to: P(70, 22)); caps.move(to: P(30, 78)); caps.line(to: P(70, 78)); stroke(caps)
    for sx in [CGFloat(-1), 1] {
        let x = { (d: CGFloat) in 50 + sx * d }
        let side = NSBezierPath()
        side.move(to: P(x(15), 22))
        side.curve(to: P(50, 50), controlPoint1: P(x(15), 38), controlPoint2: P(50, 42))
        side.curve(to: P(x(15), 78), controlPoint1: P(50, 58), controlPoint2: P(x(15), 62))
        stroke(side)
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let set = out.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
print("iconset written to", set.path)
