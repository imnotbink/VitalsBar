import AppKit

// Draws the VitalsBar app icon (1024x1024 PNG): three solid bars, one for each
// number in the menu bar, bold enough to read at 16 points.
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
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
), let context = NSGraphicsContext(bitmapImageRep: rep) else {
    fatalError("Could not create bitmap")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
let cg = context.cgContext

/// Fills a shape from top to bottom, with a thin light edge inside it.
func fill(_ shape: NSBezierPath, top: UInt32, bottom: UInt32, edge: CGFloat) {
    cg.saveGState()
    shape.addClip()
    NSGradient(colors: [color(top), color(bottom)])?.draw(in: shape.bounds, angle: -90)
    color(0xFFFFFF, edge).setStroke()
    shape.lineWidth = 6
    shape.stroke()
    cg.restoreGState()
}

// Graphite tile
let tile = NSBezierPath(
    roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185
)
fill(tile, top: 0x3A3A3D, bottom: 0x111113, edge: 0.22)

// Bars
let barWidth: CGFloat = 156
let gap: CGFloat = 52
let bars: [(height: CGFloat, top: UInt32, bottom: UInt32)] = [
    (290, 0xFFFFFF, 0xC9C9CE),
    (512, 0xFFDC6B, 0xF7A91E),
    (390, 0xFFFFFF, 0xC9C9CE),
]
var x = (CGFloat(size) - barWidth * 3 - gap * 2) / 2
for bar in bars {
    let shape = NSBezierPath(
        roundedRect: NSRect(x: x, y: 256, width: barWidth, height: bar.height), xRadius: 46, yRadius: 46
    )
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: color(0x000000, 0.55).cgColor)
    color(bar.bottom).setFill()
    shape.fill()
    cg.restoreGState()
    fill(shape, top: bar.top, bottom: bar.bottom, edge: 0.45)
    x += barWidth + gap
}

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("Could not encode PNG")
}
try png.write(to: URL(fileURLWithPath: outputPath))
print("Wrote \(outputPath)")
