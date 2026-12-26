import AppKit
import SwiftUI

/// The menu bar item and the panel under it.
///
/// SwiftUI's MenuBarExtra keeps laying out its window while it is closed, which
/// was most of this app's CPU use. Here the view exists only while it is open.
@MainActor
final class StatusItemController: NSObject, NSWindowDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel = PopoverPanel()
    private let makeContent: () -> NSView
    private let onOpen: () -> Void
    private let onClose: () -> Void

    private var shownItems: [LabelItem] = []
    private var isOpen = false
    /// Uptime, not clock time, which can be set back.
    private var toggledAt = 0.0
    private var clickMonitor: Any?
    private var topLeft = NSPoint.zero

    static let width: CGFloat = 300

    init<Content: View>(
        content: @escaping (_ reportHeight: @escaping (CGFloat) -> Void) -> Content,
        onOpen: @escaping () -> Void, onClose: @escaping () -> Void
    ) {
        self.onOpen = onOpen
        self.onClose = onClose
        weak var controller: StatusItemController?
        makeContent = { NSHostingView(rootView: content { controller?.resize(toHeight: $0) }) }
        super.init()
        controller = self

        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        item.autosaveName = "VitalsBar"
        item.button?.imagePosition = .imageOnly
        item.button?.setAccessibilityTitle("VitalsBar")
        connectClicks()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(spaceDidChange), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
    }

    func setLabel(_ items: [LabelItem]) {
        // Each new image makes AppKit redraw the item on every Space and display.
        guard items != shownItems else { return }
        shownItems = items
        let spoken = MenuBarLabel.spoken(items)
        item.button?.image = MenuBarLabel.image(for: items)
        item.button?.setAccessibilityValue(spoken)
    }

    // MARK: Opening and closing

    private func connectClicks() {
        #if compiler(>=6.4) && !CLASSIC_STATUS_ITEM
        if #available(macOS 27.0, *) {
            item.expandedInterfaceDelegate = self
        }
        #endif
        // On macOS 27 clicks arrive through the delegate, but a VoiceOver press
        // only arrives here.
        item.button?.target = self
        item.button?.action = #selector(buttonPressed)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    /// One click can reach us by two routes, such as the click monitor and the
    /// button; the second must not undo the first.
    private var justToggled: Bool { ProcessInfo.processInfo.systemUptime - toggledAt < 0.25 }

    @objc private func buttonPressed() {
        guard !justToggled else { return }
        if isOpen { close() } else { open() }
    }

    @objc private func spaceDidChange() { close() }
    func windowDidResignKey(_ notification: Notification) { close() }

    private func open() {
        guard !isOpen, let button = item.button, let buttonWindow = button.window else { return }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let center = NSPoint(x: anchor.midX, y: anchor.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? buttonWindow.screen ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }

        isOpen = true
        onOpen()
        let x = min(max(anchor.midX - Self.width / 2, area.minX + 8), area.maxX - Self.width - 8)
        topLeft = NSPoint(x: x.rounded(), y: anchor.minY - 5)

        let content = makeContent()
        panel.install(content)
        content.layoutSubtreeIfNeeded()
        resize(toHeight: content.fittingSize.height)
        panel.makeKeyAndOrderFront(nil)
        toggledAt = ProcessInfo.processInfo.systemUptime
        highlightButton(true)
        // Releasing the mouse button clears the highlight, so set it again then.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.isOpen { self.highlightButton(true) }
            }
        }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            // On macOS 27 this includes clicks on our own item, which another
            // process draws. The system doesn't close the panel for those.
            MainActor.assumeIsolated { self?.close() }
        }
    }

    func close() {
        guard isOpen else { return }
        #if compiler(>=6.4) && !CLASSIC_STATUS_ITEM
        if #available(macOS 27.0, *), let session = item.expandedInterfaceSession {
            session.cancel() // continues in statusItemDidEndExpandedInterfaceSession
            return
        }
        #endif
        finishClosing()
    }

    private func finishClosing() {
        guard isOpen else { return }
        isOpen = false
        toggledAt = ProcessInfo.processInfo.systemUptime
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        panel.orderOut(nil)
        panel.contentView = nil
        highlightButton(false)
        onClose()
    }

    private func highlightButton(_ on: Bool) {
        #if compiler(>=6.4) && !CLASSIC_STATUS_ITEM
        if #available(macOS 27.0, *) { return } // the system does it
        #endif
        item.button?.highlight(on)
    }

    /// Grows downwards: the top edge stays attached to the menu bar.
    private func resize(toHeight height: CGFloat) {
        guard isOpen, height > 0 else { return }
        let height = ceil(height)
        let frame = NSRect(x: topLeft.x, y: topLeft.y - height, width: Self.width, height: height)
        guard panel.frame != frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow() // or it keeps the old outline
    }
}

#if compiler(>=6.4) && !CLASSIC_STATUS_ITEM
@available(macOS 27.0, *)
extension StatusItemController: @preconcurrency NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) {
        // The click that just closed the panel can also ask to open it again.
        if !isOpen, justToggled { expandedInterfaceSession.cancel() } else { open() }
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        finishClosing()
    }
}
#endif

/// Takes the keyboard without activating the app, so the window you were
/// working in stays in front.
final class PopoverPanel: NSPanel {
    static let glassCornerRadius: CGFloat = 16

    var onCancel: () -> Void = {}

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: StatusItemController.width, height: 200),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true
        )
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        allowsToolTipsWhenApplicationIsInactive = true // this app is never the active one
        animationBehavior = .utilityWindow
        collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace, .fullScreenAuxiliary]
        setAccessibilityLabel("VitalsBar")
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }

    override func keyDown(with event: NSEvent) {
        let escape: UInt16 = 53
        if event.keyCode == escape { onCancel() } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // There is no main menu to provide this.
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "q" {
            NSApp.terminate(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    func install(_ content: NSView) {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = Self.glassCornerRadius
            glass.contentView = content
            contentView = glass
            return
        }
        #endif
        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true
        content.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: background.topAnchor),
            content.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        contentView = background
    }
}
