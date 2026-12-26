import AppKit
import Combine
import ServiceManagement

@main
@MainActor
enum VitalsBarApp {
    static func main() {
        if CommandLine.arguments.contains("--report") {
            Report.run()
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let icons = IconStore()
    private lazy var monitor = Monitor(interval: settings.refreshInterval)
    private var controller: StatusItemController?
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let actions = PopoverActions(
            openLoginSettings: { SMAppService.openSystemSettingsLoginItems() },
            openActivityMonitor: { [weak self] in self?.open("/System/Applications/Utilities/Activity Monitor.app") },
            openWebsite: { [weak self] in
                self?.controller?.close()
                NSWorkspace.shared.open(URL(string: "https://github.com/imnotbink/VitalsBar")!)
            },
            openApplicationsFolder: { [weak self] in self?.open("/Applications") },
            quit: { NSApp.terminate(nil) }
        )
        controller = StatusItemController(
            content: { [monitor, settings, icons] reportHeight in
                PopoverView(
                    monitor: monitor, settings: settings, icons: icons, actions: actions, reportHeight: reportHeight
                )
            },
            onOpen: { [weak self] in
                self?.settings.refreshLoginStatus()
                self?.monitor.popoverDidOpen()
            },
            onClose: { [weak self] in self?.monitor.popoverDidClose() }
        )

        monitor.onReading = { [weak self] in self?.updateLabel() }
        settings.$refreshInterval.dropFirst().sink { [weak self] in self?.monitor.setInterval($0) }.store(in: &subscriptions)
        settings.$visibleMetrics.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.updateLabel() } }
            .store(in: &subscriptions)
        observeSleep()
        updateLabel()
        monitor.start()

        if !AppLocation.isInstalled { askToInstall() }
    }

    private func updateLabel() {
        controller?.setLabel(monitor.metrics.filter { settings.visibleMetrics.contains($0.metric) }.map {
            LabelItem(metric: $0.metric, percent: $0.percent, isCritical: $0.severity == .critical)
        })
    }

    private func open(_ path: String) {
        controller?.close()
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    /// Nobody can see the menu bar in these states, so stop measuring.
    private func observeSleep() {
        let pairs: [(Notification.Name, Notification.Name, SamplingEngine.PauseReason)] = [
            (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, .systemSleep),
            (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, .displaySleep),
            (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, .otherUserActive),
        ]
        let center = NSWorkspace.shared.notificationCenter
        for (pause, resume, reason) in pairs {
            center.publisher(for: pause).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.monitor.pause(reason) }
            }.store(in: &subscriptions)
            center.publisher(for: resume).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.monitor.resume(reason) }
            }.store(in: &subscriptions)
        }
    }

    private func askToInstall() {
        let alert = NSAlert()
        alert.messageText = "Move VitalsBar to Applications"
        alert.informativeText = """
        You're running it from the disk image. Drag VitalsBar onto the Applications folder in the \
        VitalsBar window, then open it from Applications.
        """
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Run Anyway")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { NSApp.terminate(nil) }
    }
}
