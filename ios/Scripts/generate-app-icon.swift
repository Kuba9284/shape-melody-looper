import AppKit
import Foundation

// Generates the App Store / home-screen icon from vector drawing so the artwork stays crisp at 1024 px.
let side = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high

let bounds = CGRect(x: 0, y: 0, width: side, height: side)
NSGradient(colors: [
    NSColor(calibratedRed: 0.018, green: 0.028, blue: 0.11, alpha: 1),
    NSColor(calibratedRed: 0.035, green: 0.07, blue: 0.25, alpha: 1),
    NSColor(calibratedRed: 0.12, green: 0.035, blue: 0.28, alpha: 1)
])!.draw(in: NSBezierPath(rect: bounds), angle: 42)

// Soft blue / violet atmosphere behind the mark.
for (rect, color, blur) in [
    (CGRect(x: 155, y: 260, width: 720, height: 720), NSColor.systemBlue.withAlphaComponent(0.30), CGFloat(90)),
    (CGRect(x: 330, y: 170, width: 470, height: 470), NSColor.systemPurple.withAlphaComponent(0.22), CGFloat(60))
] {
    let shadow = NSShadow()
    shadow.shadowColor = color
    shadow.shadowBlurRadius = blur
    shadow.set()
    color.withAlphaComponent(0.08).setFill()
    NSBezierPath(ovalIn: rect).fill()
    NSShadow().set()
}

// Three-dimensional neon cube: translucent faces, bright edges and a warm core.
let top = CGPoint(x: 512, y: 760)
let left = CGPoint(x: 292, y: 635)
let center = CGPoint(x: 512, y: 510)
let right = CGPoint(x: 732, y: 635)
let bottomLeft = CGPoint(x: 292, y: 385)
let bottom = CGPoint(x: 512, y: 260)
let bottomRight = CGPoint(x: 732, y: 385)

func polygon(_ points: [CGPoint], fill: NSColor) {
    let path = NSBezierPath()
    path.move(to: points[0])
    for point in points.dropFirst() { path.line(to: point) }
    path.close()
    fill.setFill()
    path.fill()
}
polygon([top, left, center, right], fill: NSColor(calibratedRed: 0.12, green: 0.34, blue: 0.92, alpha: 0.48))
polygon([left, center, bottom, bottomLeft], fill: NSColor(calibratedRed: 0.22, green: 0.12, blue: 0.72, alpha: 0.58))
polygon([center, right, bottomRight, bottom], fill: NSColor(calibratedRed: 0.08, green: 0.55, blue: 0.82, alpha: 0.48))

let cube = NSBezierPath()
cube.lineWidth = 17
cube.lineCapStyle = .round
cube.lineJoinStyle = .round
cube.move(to: top); cube.line(to: left); cube.line(to: bottomLeft); cube.line(to: bottom); cube.line(to: bottomRight); cube.line(to: right); cube.close()
cube.move(to: left); cube.line(to: center); cube.line(to: right)
cube.move(to: center); cube.line(to: bottom)
let glow = NSShadow()
glow.shadowColor = NSColor(calibratedRed: 1, green: 0.83, blue: 0.22, alpha: 0.9)
glow.shadowBlurRadius = 34
glow.set()
NSColor(calibratedRed: 1, green: 0.88, blue: 0.30, alpha: 1).setStroke()
cube.stroke()
NSShadow().set()

// Sound-wave accents make the cube read as a music visualizer.
for (radius, alpha, width) in [(365.0, 0.28, 8.0), (415.0, 0.16, 5.0)] {
    let arc = NSBezierPath()
    arc.lineWidth = width
    arc.lineCapStyle = .round
    arc.appendArc(withCenter: CGPoint(x: 512, y: 510), radius: radius, startAngle: 28, endAngle: 152, clockwise: false)
    NSColor(calibratedRed: 0.42, green: 0.82, blue: 1, alpha: alpha).setStroke()
    arc.stroke()
    let lower = NSBezierPath()
    lower.lineWidth = width
    lower.lineCapStyle = .round
    lower.appendArc(withCenter: CGPoint(x: 512, y: 510), radius: radius, startAngle: 208, endAngle: 332, clockwise: false)
    NSColor(calibratedRed: 0.42, green: 0.82, blue: 1, alpha: alpha).setStroke()
    lower.stroke()
}

// Small glowing beat markers.
for (x, y, radius) in [(210.0, 510.0, 9.0), (814.0, 510.0, 9.0), (512.0, 860.0, 7.0)] {
    let dot = NSBezierPath(ovalIn: CGRect(x: x-radius, y: y-radius, width: radius*2, height: radius*2))
    NSColor(calibratedRed: 1, green: 0.88, blue: 0.30, alpha: 0.95).setFill()
    dot.fill()
}

context.flushGraphics()
NSGraphicsContext.restoreGraphicsState()
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
let data = rep.representation(using: .png, properties: [:])!
try data.write(to: URL(fileURLWithPath: output))
print("Wrote \(output) (\(side)x\(side))")
