import AppKit

// Draws the VitalsBar app icon (1024x1024 PNG) — a macOS Big Sur-style squircle
// with three glowing telemetry bars and an EKG pulse line.
// Usage: swift Scripts/GenerateIcon.swift <output.png>

let size = 1024
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
) else {
    fatalError("Could not create bitmap")
}

NSGraphicsContext.saveGraphicsState()
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = context
let cg = context.cgContext

// ---- Squircle background --------------------------------------------------
let squircleRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let squircle = NSBezierPath(roundedRect: squircleRect, xRadius: 185, yRadius: 185)

cg.saveGState()
squircle.addClip()
NSGradient(colors: [color(0x1B2A4E), color(0x0A0D1E)])?
    .draw(in: squircleRect, angle: -70)

// Soft radial glow behind the pulse line so the center feels lit
let glowCenter = CGPoint(x: 512, y: 620)
if let radial = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [color(0x3A6BFF, 0.28).cgColor, color(0x3A6BFF, 0).cgColor] as CFArray,
    locations: [0, 1]
) {
    cg.drawRadialGradient(radial, startCenter: glowCenter, startRadius: 0, endCenter: glowCenter, endRadius: 480, options: [])
}
cg.restoreGState()

// ---- Telemetry bars -------------------------------------------------------
struct Bar {
    let x: CGFloat
    let height: CGFloat
    let top: UInt32
    let bottom: UInt32
}

let barWidth: CGFloat = 150
let barBase: CGFloat = 210
let bars = [
    Bar(x: 217, height: 330, top: 0x35F0B0, bottom: 0x0BB8E8), // mint -> cyan
    Bar(x: 437, height: 520, top: 0xFF5EDF, bottom: 0x7B5CFF), // pink -> violet
    Bar(x: 657, height: 265, top: 0xFFD056, bottom: 0xFF7A3D), // gold -> amber
]

for bar in bars {
    let rect = NSRect(x: bar.x, y: barBase, width: barWidth, height: bar.height)
    let capsule = NSBezierPath(roundedRect: rect, xRadius: barWidth / 2, yRadius: barWidth / 2)

    cg.saveGState()
    cg.setShadow(offset: .zero, blur: 48, color: color(bar.bottom, 0.75).cgColor)
    color(bar.bottom).setFill()
    capsule.fill()
    cg.restoreGState()

    cg.saveGState()
    capsule.addClip()
    NSGradient(colors: [color(bar.top), color(bar.bottom)])?.draw(in: rect, angle: 90)
    // Inner highlight along the left edge for depth
    NSGradient(colors: [color(0xFFFFFF, 0.35), color(0xFFFFFF, 0)])?
        .draw(in: NSRect(x: rect.minX, y: rect.minY, width: barWidth * 0.45, height: rect.height), angle: 0)
    cg.restoreGState()
}

// ---- EKG pulse line -------------------------------------------------------
let pulse = NSBezierPath()
pulse.lineWidth = 30
pulse.lineCapStyle = .round
pulse.lineJoinStyle = .round

let baseline: CGFloat = 645
let points: [CGPoint] = [
    CGPoint(x: 168, y: baseline),
    CGPoint(x: 330, y: baseline),
    CGPoint(x: 388, y: baseline - 52),
    CGPoint(x: 462, y: baseline + 175),
    CGPoint(x: 540, y: baseline - 165),
    CGPoint(x: 600, y: baseline),
    CGPoint(x: 856, y: baseline),
]
pulse.move(to: points[0])
for point in points.dropFirst() {
    pulse.line(to: point)
}

cg.saveGState()
squircle.addClip()

// Outer glow pass, then bright core
cg.setShadow(offset: .zero, blur: 60, color: color(0x9BE8FF, 0.9).cgColor)
color(0xCFF6FF, 0.9).setStroke()
pulse.stroke()

cg.setShadow(offset: .zero, blur: 18, color: color(0xFFFFFF, 0.9).cgColor)
color(0xFFFFFF).setStroke()
pulse.stroke()

// Beat dot at the end of the line
let dotRadius: CGFloat = 26
let dotCenter = points.last!
let dot = NSBezierPath(ovalIn: NSRect(
    x: dotCenter.x - dotRadius, y: dotCenter.y - dotRadius,
    width: dotRadius * 2, height: dotRadius * 2
))
cg.setShadow(offset: .zero, blur: 40, color: color(0xFFFFFF, 0.95).cgColor)
color(0xFFFFFF).setFill()
dot.fill()
cg.restoreGState()

// ---- Top gloss ------------------------------------------------------------
cg.saveGState()
squircle.addClip()
NSGradient(colors: [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0)])?
    .draw(in: NSRect(x: 100, y: 620, width: 824, height: 304), angle: -90)
cg.restoreGState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("Could not encode PNG")
}
try png.write(to: URL(fileURLWithPath: outputPath))
print("Wrote \(outputPath)")
