import Foundation
import ServiceManagement

enum GPUHelperRegistrationStatus: Equatable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound
    case unavailable(String)

    var displayText: String {
        switch self {
        case .notRegistered:
            return "Not enabled"
        case .enabled:
            return "Enabled"
        case .requiresApproval:
            return "Needs approval"
        case .notFound:
            return "Missing"
        case .unavailable(let reason):
            return reason
        }
    }
}

final class GPUHelperClient {
    func registrationStatus() -> GPUHelperRegistrationStatus {
        if #available(macOS 13.0, *) {
            switch SMAppService.daemon(plistName: gpuHelperPlistName).status {
            case .notRegistered:
                return .notRegistered
            case .enabled:
                return .enabled
            case .requiresApproval:
                return .requiresApproval
            case .notFound:
                return .notFound
            @unknown default:
                return .unavailable("Unknown")
            }
        }

        return .unavailable("macOS 13+")
    }

    func registerHelper() throws -> GPUHelperRegistrationStatus {
        guard #available(macOS 13.0, *) else {
            return .unavailable("macOS 13+")
        }

        let service = SMAppService.daemon(plistName: gpuHelperPlistName)
        switch service.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            // Registering again is a no-op while an approval record exists, and
            // that record can be stale — left behind by a copy of the app that
            // has since moved or been deleted. Drop it so macOS re-evaluates
            // this bundle at its current path.
            return try repairRegistration()
        default:
            try service.register()
            return registrationStatus()
        }
    }

    /// Removes the daemon registration. Nothing depends on the helper anymore,
    /// so this exists to let users take the privileged component off their
    /// system once they've upgraded.
    func removeRegistration() throws -> GPUHelperRegistrationStatus {
        guard #available(macOS 13.0, *) else {
            return .unavailable("macOS 13+")
        }

        try SMAppService.daemon(plistName: gpuHelperPlistName).unregister()
        return registrationStatus()
    }

    /// Clears any existing registration and registers this bundle's helper from
    /// scratch. Recovers from a registration that points at an old app location.
    func repairRegistration() throws -> GPUHelperRegistrationStatus {
        guard #available(macOS 13.0, *) else {
            return .unavailable("macOS 13+")
        }

        let service = SMAppService.daemon(plistName: gpuHelperPlistName)
        try? service.unregister()
        try service.register()
        return registrationStatus()
    }

    /// Turns SMAppService's generic "The operation couldn't be completed" into
    /// something actionable. Registration almost always fails here because a
    /// previous copy of the app still owns the daemon's Mach service name, and
    /// only a system-level removal clears that.
    static func explain(_ error: Error) -> String {
        let nsError = error as NSError
        let code = "\(nsError.domain) \(nsError.code)"
        return """
        Couldn't register the helper (\(code)). \
        Another copy of VitalsBar likely still owns it. Remove VitalsBar under \
        System Settings → General → Login Items & Extensions, restart your Mac, \
        then try again.
        """
    }

    /// True when the app is running from a disk image or the build directory.
    /// The daemon registration records the app's current path, so registering
    /// from anywhere but /Applications produces a helper that breaks as soon as
    /// the volume unmounts.
    func isRunningFromUnstableLocation() -> Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Volumes/") || path.contains("/build/")
    }

    func openApprovalSettings() {
        if #available(macOS 13.0, *) {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    func sampleGPUPercent() async -> Double? {
        guard registrationStatus() == .enabled else { return nil }

        return await withCheckedContinuation { continuation in
            let box = ContinuationBox<Double?>(continuation)
            let connection = NSXPCConnection(machServiceName: gpuHelperLabel, options: .privileged)
            let connectionBox = XPCConnectionBox(connection)
            connection.remoteObjectInterface = NSXPCInterface(with: GPUHelperXPCProtocol.self)
            connection.resume()

            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.75) {
                connectionBox.invalidate()
                box.resume(nil)
            }

            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
                connectionBox.invalidate()
                box.resume(nil)
            } as? GPUHelperXPCProtocol

            proxy?.latestGPUPercent { number, _ in
                connectionBox.invalidate()
                box.resume(number?.doubleValue)
            }
        }
    }

    func sampleTopGPUProcesses() async -> [GPUProcessUsage]? {
        guard registrationStatus() == .enabled else { return nil }

        return await withCheckedContinuation { continuation in
            let box = ContinuationBox<[GPUProcessUsage]?>(continuation)
            let connection = NSXPCConnection(machServiceName: gpuHelperLabel, options: .privileged)
            let connectionBox = XPCConnectionBox(connection)
            connection.remoteObjectInterface = NSXPCInterface(with: GPUHelperXPCProtocol.self)
            connection.resume()

            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.5) {
                connectionBox.invalidate()
                box.resume(nil)
            }

            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
                connectionBox.invalidate()
                box.resume(nil)
            } as? GPUHelperXPCProtocol

            proxy?.topGPUProcesses { array, _ in
                connectionBox.invalidate()
                guard let rows = array as? [[String: Any]] else {
                    box.resume(nil)
                    return
                }

                let processes = rows.compactMap { row -> GPUProcessUsage? in
                    guard let name = row["name"] as? String,
                          let percent = (row["percent"] as? NSNumber)?.doubleValue else {
                        return nil
                    }
                    let pid = (row["pid"] as? NSNumber)?.intValue ?? -1
                    return GPUProcessUsage(name: name, pid: pid, percent: percent)
                }
                box.resume(processes)
            }
        }
    }
}

private final class XPCConnectionBox: @unchecked Sendable {
    private let connection: NSXPCConnection

    init(_ connection: NSXPCConnection) {
        self.connection = connection
    }

    func invalidate() {
        connection.invalidate()
    }
}

private final class ContinuationBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?

    init(_ continuation: CheckedContinuation<Value, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: Value) {
        lock.lock()
        let continuation = continuation
        self.continuation = nil
        lock.unlock()

        continuation?.resume(returning: value)
    }
}
