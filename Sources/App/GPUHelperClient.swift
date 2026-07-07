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
        if service.status == .enabled || service.status == .requiresApproval {
            return registrationStatus()
        }

        try service.register()
        return registrationStatus()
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
