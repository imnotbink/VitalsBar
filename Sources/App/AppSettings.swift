import Foundation
import ServiceManagement

@MainActor
final class AppSettings: ObservableObject {
    @Published private(set) var refreshInterval: Double
    @Published private(set) var launchAtLoginEnabled = false
    @Published private(set) var launchAtLoginError: String?

    private let defaults: UserDefaults
    private let refreshKey = "refreshInterval"
    private let didConfigureLoginKey = "didConfigureLaunchAtLogin"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedInterval = defaults.double(forKey: refreshKey)
        self.refreshInterval = [1, 2, 5].contains(savedInterval) ? savedInterval : 2

        if !defaults.bool(forKey: didConfigureLoginKey) {
            enableLaunchAtLoginByDefault()
        }

        refreshLaunchAtLoginStatus()
    }

    func setRefreshInterval(_ interval: Double) {
        guard [1, 2, 5].contains(interval) else { return }
        refreshInterval = interval
        defaults.set(interval, forKey: refreshKey)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        defaults.set(true, forKey: didConfigureLoginKey)

        guard #available(macOS 13.0, *) else {
            launchAtLoginError = "Requires macOS 13+"
            launchAtLoginEnabled = false
            return
        }

        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }

            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }

        refreshLaunchAtLoginStatus()
    }

    func refreshLaunchAtLoginStatus() {
        guard #available(macOS 13.0, *) else {
            launchAtLoginEnabled = false
            return
        }

        let status = SMAppService.mainApp.status
        launchAtLoginEnabled = status == .enabled || status == .requiresApproval
    }

    private func enableLaunchAtLoginByDefault() {
        defaults.set(true, forKey: didConfigureLoginKey)
        guard #available(macOS 13.0, *) else { return }

        do {
            if SMAppService.mainApp.status == .notRegistered {
                try SMAppService.mainApp.register()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
    }
}

