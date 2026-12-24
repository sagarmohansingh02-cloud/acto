// Draws the app icon: a teal speed gauge on a dark tile.
import AppKit
func color(_ hex: Int) -> NSColor {
    NSColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGradient(starting: color(0x262A30), ending: color(0x111317))!.draw(in: tile, angle: -90)

let center = NSPoint(x: 512, y: 480), reading = 60.0
func arc(to end: Double, _ stroke: NSColor) {
    let path = NSBezierPath()
    path.appendArc(withCenter: center, radius: 270, startAngle: 215, endAngle: end, clockwise: true)
    path.lineWidth = 74
    path.lineCapStyle = .round
    stroke.setStroke()
    path.stroke()
}
arc(to: -35, color(0x3B424C))
arc(to: reading, color(0x34D1BF))

let needle = NSBezierPath()
needle.move(to: center)
needle.line(to: NSPoint(x: center.x + 190 * cos(reading * .pi / 180), y: center.y + 190 * sin(reading * .pi / 180)))
needle.lineWidth = 40
needle.lineCapStyle = .round
NSColor.white.setStroke()
needle.stroke()
NSColor.white.setFill()
NSBezierPath(ovalIn: NSRect(x: center.x - 56, y: center.y - 56, width: 112, height: 112)).fill()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
