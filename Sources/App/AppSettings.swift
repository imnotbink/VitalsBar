import Foundation
import ServiceManagement

@MainActor
final class AppSettings: ObservableObject {
    static let intervals: [Double] = [1, 2, 5]

    @Published private(set) var refreshInterval: Double
    @Published private(set) var visibleMetrics: Set<Metric>
    @Published private(set) var loginStatus: SMAppService.Status = .notRegistered
    @Published private(set) var loginError: String?
    @Published private(set) var shouldOfferLogin = false
    /// They want it, but it is switched off in System Settings.
    @Published private(set) var isLoginBlocked = false

    private let defaults: UserDefaults

    private enum Key {
        static let refreshInterval = "refreshInterval"
        static let hiddenMetrics = "hiddenMetrics"
        /// Missing until the person has decided.
        static let loginChoice = "openAtLogin"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.double(forKey: Key.refreshInterval)
        refreshInterval = Self.intervals.contains(saved) ? saved : 2
        let hidden = Set((defaults.stringArray(forKey: Key.hiddenMetrics) ?? []).compactMap(Metric.init))
        let visible = Set(Metric.allCases).subtracting(hidden)
        visibleMetrics = visible.isEmpty ? Set(Metric.allCases) : visible
        loginStatus = SMAppService.mainApp.status
        decideLoginOffer()
        updateLoginBlocked()
    }

    func setRefreshInterval(_ interval: Double) {
        guard Self.intervals.contains(interval) else { return }
        refreshInterval = interval
        defaults.set(interval, forKey: Key.refreshInterval)
    }

    /// The last visible metric can't be hidden: the menu bar item would vanish.
    func setMetric(_ metric: Metric, visible: Bool) {
        var updated = visibleMetrics
        if visible { updated.insert(metric) } else { updated.remove(metric) }
        guard !updated.isEmpty else { return }
        visibleMetrics = updated
        defaults.set(Metric.allCases.filter { !updated.contains($0) }.map(\.rawValue), forKey: Key.hiddenMetrics)
    }

    // MARK: Open at login

    var opensAtLogin: Bool { loginStatus == .enabled }

    func refreshLoginStatus() {
        let status = SMAppService.mainApp.status
        if status != loginStatus { loginStatus = status }
        updateLoginBlocked()
    }

    func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if loginStatus != .enabled { try SMAppService.mainApp.register() }
            } else if loginStatus == .enabled || loginStatus == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            // When it is blocked in System Settings, that notice explains more.
            loginError = SMAppService.mainApp.status == .requiresApproval
                ? nil : "macOS wouldn't change Open at Login: \(error.localizedDescription)"
        }
        rememberLoginChoice(enabled)
        refreshLoginStatus()
    }

    func declineOpenAtLogin() {
        rememberLoginChoice(false)
        if loginStatus == .requiresApproval { try? SMAppService.mainApp.unregister() }
        refreshLoginStatus()
    }

    func dismissLoginError() { loginError = nil }

    private func rememberLoginChoice(_ enabled: Bool) {
        defaults.set(enabled, forKey: Key.loginChoice)
        shouldOfferLogin = false
    }

    private func updateLoginBlocked() {
        let blocked = loginStatus == .requiresApproval && defaults.bool(forKey: Key.loginChoice)
        if blocked != isLoginBlocked { isLoginBlocked = blocked }
    }

    /// Asks once when nothing has been decided, and again when the login item is
    /// gone although they wanted it. Updating an app without a Developer ID can
    /// drop it, but so can removing it in System Settings, and those look the
    /// same from here, so never put it back without asking.
    private func decideLoginOffer() {
        guard AppLocation.isInstalled else { return }
        let choice = defaults.object(forKey: Key.loginChoice) as? Bool
        switch loginStatus {
        case .enabled:
            if choice == nil { defaults.set(true, forKey: Key.loginChoice) } // set up by 0.3.0
        case .notRegistered, .notFound:
            shouldOfferLogin = choice != false
        default:
            break // switched off in System Settings: respect that
        }
    }
}

enum AppLocation {
    /// False when running from the disk image, or from the temporary read-only
    /// copy macOS makes of a downloaded app that was never moved. A login item
    /// registered from there would point at a path that disappears.
    static let isInstalled: Bool = {
        let url = Bundle.main.bundleURL
        if url.path.contains("/AppTranslocation/") { return false }
        let values = try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey])
        return values?.volumeIsReadOnly != true
    }()
}
