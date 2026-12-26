import AppKit

struct LabelItem: Equatable {
    var metric: Metric
    var percent: Int?
    var isCritical: Bool
}

/// Draws "C12% G4% M58%" for the menu bar.
///
/// Drawing happens inside the image's handler, which AppKit runs once per menu
/// bar with that bar's own appearance and scale. The menu bar follows the
/// wallpaper, not the Light/Dark setting, so a picture drawn ahead of time can
/// end up black on black.
@MainActor
enum MenuBarLabel {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let height: CGFloat = 16
    private static let gap: CGFloat = 3.5
    private static let inset: CGFloat = 1
    private static let criticalFill = NSColor(srgbRed: 0.77, green: 0.16, blue: 0.12, alpha: 1)

    static func image(for items: [LabelItem]) -> NSImage {
        // Every value gets the width of "99%", so neighbours never shift.
        let slots = items.map { ceil(width($0.metric.letter) + width("99%")) }
        let contentWidth = slots.reduce(0, +) + gap * CGFloat(max(0, items.count - 1))
        let size = NSSize(width: contentWidth + inset * 2, height: height)
        // A template image is tinted by the system, including on inactive
        // displays. Only a red marker needs real colours.
        let hasColour = items.contains(where: \.isCritical)

        let image = NSImage(size: size, flipped: false) { _ in
            MainActor.assumeIsolated {
                var x = inset
                for (item, slot) in zip(items, slots) {
                    draw(item, at: x, slot: slot, ink: hasColour ? .labelColor : .black)
                    x += slot + gap
                }
            }
            return true
        }
        image.isTemplate = !hasColour
        return image
    }

    private static func draw(_ item: LabelItem, at x: CGFloat, slot: CGFloat, ink: NSColor) {
        var ink = ink
        if item.isCritical {
            criticalFill.setFill()
            let pill = NSRect(x: x - inset, y: 0, width: slot + inset * 2, height: height)
            NSBezierPath(roundedRect: pill, xRadius: 4.5, yRadius: 4.5).fill()
            ink = .white
        }
        let baseline = ((height - (font.ascender - font.descender)) / 2).rounded()
        func write(_ text: String, at x: CGFloat, opacity: CGFloat) {
            (text as NSString).draw(at: NSPoint(x: x, y: baseline), withAttributes: [
                .font: font, .foregroundColor: ink.withAlphaComponent(ink.alphaComponent * opacity),
            ])
        }
        write(item.metric.letter, at: x, opacity: item.isCritical ? 1 : 0.65)
        write(text(item.percent), at: x + width(item.metric.letter), opacity: item.percent == nil ? 0.5 : 1)
    }

    /// "100" without the sign, because "100%" doesn't fit the fixed width.
    private static func text(_ percent: Int?) -> String {
        guard let percent else { return "–" }
        return percent >= 100 ? "100" : "\(percent)%"
    }

    private static func width(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    static func spoken(_ items: [LabelItem]) -> String {
        items.map { item in
            let value = item.percent.map { "\($0)%" } ?? "not measured"
            return "\(item.metric.title) \(value)\(item.isCritical ? ", high" : "")"
        }.joined(separator: ", ")
    }
}
