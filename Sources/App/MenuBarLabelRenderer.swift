import AppKit

enum MenuBarLabelRenderer {
    /// Threshold above which a metric is highlighted as critical.
    /// Matches the red tier used by the dropdown's usage bars.
    static let criticalPercent: Double = 85

    static func image(for reading: TelemetryReading) -> NSImage {
        let text = NSMutableAttributedString()
        append(to: text, prefix: "C", value: reading.cpuPercent, stale: reading.staleFields.contains(.cpu))
        text.append(separator())
        append(to: text, prefix: "G", value: reading.gpuPercent, stale: reading.staleFields.contains(.gpu))
        text.append(separator())
        append(to: text, prefix: "M", value: reading.memoryPercent, stale: reading.staleFields.contains(.memory))

        let size = text.size()
        let image = NSImage(size: NSSize(width: ceil(size.width), height: ceil(size.height)))
        image.lockFocus()
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            text.draw(at: .zero)
        }
        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    private static func append(to text: NSMutableAttributedString, prefix: String, value: Double?, stale: Bool) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let unavailable = stale || value == nil
        let isCritical = !unavailable && (value ?? 0) >= criticalPercent

        let color: NSColor
        if unavailable {
            color = .secondaryLabelColor
        } else if isCritical {
            color = .systemRed
        } else {
            color = .labelColor
        }

        let percent = value.map { PercentFormatter.format($0, unavailable: stale) } ?? "--%"
        text.append(NSAttributedString(string: prefix + percent, attributes: [
            .font: font,
            .foregroundColor: color,
        ]))
    }

    private static func separator() -> NSAttributedString {
        NSAttributedString(string: " ", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
        ])
    }
}
