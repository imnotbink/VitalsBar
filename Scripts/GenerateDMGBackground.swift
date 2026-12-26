import AppKit

// Draws the installer window background (600x400 @1x and @2x) shown behind the
// app icon and the Applications shortcut in VitalsBar.dmg. Used by
// Scripts/update-dmg-layout.sh.
// Usage: swift Scripts/GenerateDMGBackground.swift <output.png> [scale]

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "dmg-background.png"
let scale = CommandLine.arguments.count > 2 ? (Int(CommandLine.arguments[2]) ?? 1) : 1
let width = 600 * scale
let height = 400 * scale

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
) else {
    fatalError("Could not create bitmap")
}

NSGraphicsContext.saveGraphicsState()
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = context
let cg = context.cgContext
cg.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

// Backdrop — same deep navy family as the app icon.
NSGradient(colors: [color(0x18244A), color(0x090C1A)])?
    .draw(in: NSRect(x: 0, y: 0, width: 600, height: 400), angle: -75)

// Faint glow behind where the two icons sit.
for centerX in [150.0, 450.0] {
    let center = CGPoint(x: centerX, y: 214)
    if let radial = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [color(0x4C7BFF, 0.18).cgColor, color(0x4C7BFF, 0).cgColor] as CFArray,
        locations: [0, 1]
    ) {
        cg.drawRadialGradient(radial, startCenter: center, startRadius: 0, endCenter: center, endRadius: 150, options: [])
    }
}

// Finder writes icon names in black over a picture, so give them a light plate.
for centerX in [150.0, 450.0] {
    color(0xDCE6FF, 0.88).setFill()
    NSBezierPath(roundedRect: NSRect(x: centerX - 49, y: 117, width: 98, height: 20), xRadius: 10, yRadius: 10).fill()
}

// Arrow from the app toward the Applications folder.
let arrow = NSBezierPath()
arrow.lineWidth = 6
arrow.lineCapStyle = .round
arrow.move(to: CGPoint(x: 258, y: 214))
arrow.line(to: CGPoint(x: 330, y: 214))
color(0x8FB4FF, 0.85).setStroke()
arrow.stroke()

let head = NSBezierPath()
head.move(to: CGPoint(x: 328, y: 232))
head.line(to: CGPoint(x: 356, y: 214))
head.line(to: CGPoint(x: 328, y: 196))
head.close()
color(0x8FB4FF, 0.85).setFill()
head.fill()

// Instruction text.
let title = "Drag VitalsBar into Applications"
let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 20, weight: .semibold),
    .foregroundColor: color(0xF2F6FF),
]
let titleSize = title.size(withAttributes: titleAttributes)
title.draw(at: NSPoint(x: (600 - titleSize.width) / 2, y: 92), withAttributes: titleAttributes)

let subtitle = "macOS will block the first launch. Allow it in System Settings > Privacy & Security."
let subtitleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 12, weight: .regular),
    .foregroundColor: color(0x9FB0D0),
]
let subtitleSize = subtitle.size(withAttributes: subtitleAttributes)
subtitle.draw(at: NSPoint(x: (600 - subtitleSize.width) / 2, y: 66), withAttributes: subtitleAttributes)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("Could not encode PNG")
}
try png.write(to: URL(fileURLWithPath: outputPath))
print("Wrote \(outputPath)")
