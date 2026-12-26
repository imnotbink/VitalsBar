import AppKit

/// App icons, drawn small once per app and off the main thread.
@MainActor
final class IconStore: ObservableObject {
    @Published private var icons: [String: CGImage] = [:]
    private var requested: Set<String> = []

    func icon(for path: String) -> CGImage? {
        if let icon = icons[path] { return icon }
        if requested.insert(path).inserted {
            Task { [weak self] in
                if let icon = await Self.load(path) { self?.icons[path] = icon }
            }
        }
        return nil
    }

    private nonisolated static func load(_ path: String) async -> CGImage? {
        let pixels = 32
        guard let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: path)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.interpolationQuality = .high
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
