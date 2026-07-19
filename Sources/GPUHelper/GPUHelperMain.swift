import Foundation

@main
enum GPUHelperMain {
    static func main() {
        let delegate = GPUHelperListenerDelegate()
        let listener = NSXPCListener(machServiceName: gpuHelperLabel)
        listener.delegate = delegate
        listener.resume()
        RunLoop.current.run()
    }
}

final class GPUHelperListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let service = GPUHelperService()

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: GPUHelperXPCProtocol.self)
        connection.exportedObject = service
        connection.resume()
        return true
    }
}

final class GPUHelperService: NSObject, GPUHelperXPCProtocol {
    /// A cached sample newer than this is served without triggering a refresh.
    private static let refreshAfter: TimeInterval = 1.0
    /// A cached sample older than this is considered dead and forces a blocking run.
    private static let maxCacheAge: TimeInterval = 8.0

    private let lock = NSLock()
    private var cachedPercent: (date: Date, value: Double)?
    private var cachedProcesses: (date: Date, value: [GPUProcessUsage])?
    private var percentRefreshInFlight = false
    private var processesRefreshInFlight = false

    func helperStatus(reply: @escaping (NSString) -> Void) {
        reply("running")
    }

    /// Replies from cache immediately when possible so the app's short XPC
    /// timeout never races a 1s+ powermetrics run; the cache is refreshed in
    /// the background. Only a cold start blocks on powermetrics.
    func latestGPUPercent(reply: @escaping (NSNumber?, NSString?) -> Void) {
        if let cached = cachedValue(\.cachedPercent) {
            reply(NSNumber(value: cached.value), nil)
            if cached.age > Self.refreshAfter {
                refreshPercentInBackground()
            }
            return
        }

        switch Self.runPowermetricsSample() {
        case .success(let percent):
            store(percent, in: \.cachedPercent)
            reply(NSNumber(value: percent), nil)
        case .failure(let error):
            reply(nil, error.localizedDescription as NSString)
        }
    }

    func topGPUProcesses(reply: @escaping (NSArray?, NSString?) -> Void) {
        if let cached = cachedValue(\.cachedProcesses) {
            reply(Self.payload(for: cached.value), nil)
            if cached.age > Self.refreshAfter {
                refreshProcessesInBackground()
            }
            return
        }

        switch Self.runTopGPUProcesses() {
        case .success(let processes):
            store(processes, in: \.cachedProcesses)
            reply(Self.payload(for: processes), nil)
        case .failure(let error):
            reply(nil, error.localizedDescription as NSString)
        }
    }

    private func cachedValue<Value>(_ keyPath: KeyPath<GPUHelperService, (date: Date, value: Value)?>) -> (value: Value, age: TimeInterval)? {
        lock.lock()
        defer { lock.unlock() }

        guard let cached = self[keyPath: keyPath] else { return nil }
        let age = Date().timeIntervalSince(cached.date)
        guard age < Self.maxCacheAge else { return nil }
        return (cached.value, age)
    }

    private func store<Value>(_ value: Value, in keyPath: ReferenceWritableKeyPath<GPUHelperService, (date: Date, value: Value)?>) {
        lock.lock()
        self[keyPath: keyPath] = (Date(), value)
        lock.unlock()
    }

    private func refreshPercentInBackground() {
        lock.lock()
        let alreadyRunning = percentRefreshInFlight
        percentRefreshInFlight = true
        lock.unlock()
        guard !alreadyRunning else { return }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Self.runPowermetricsSample()
            guard let self else { return }
            if case .success(let percent) = result {
                self.store(percent, in: \.cachedPercent)
            }
            self.lock.lock()
            self.percentRefreshInFlight = false
            self.lock.unlock()
        }
    }

    private func refreshProcessesInBackground() {
        lock.lock()
        let alreadyRunning = processesRefreshInFlight
        processesRefreshInFlight = true
        lock.unlock()
        guard !alreadyRunning else { return }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Self.runTopGPUProcesses()
            guard let self else { return }
            if case .success(let processes) = result {
                self.store(processes, in: \.cachedProcesses)
            }
            self.lock.lock()
            self.processesRefreshInFlight = false
            self.lock.unlock()
        }
    }

    private static func runTopGPUProcesses() -> Result<[GPUProcessUsage], GPUHelperError> {
        switch runPowermetrics(arguments: ["--samplers", "tasks", "--show-process-gpu", "-n", "1", "-i", "1000"]) {
        case .success(let text):
            guard let processes = PowermetricsGPUParser.parseTopGPUProcesses(from: text, limit: 5) else {
                return .failure(.powermetricsFailed("No per-process GPU data in powermetrics output"))
            }
            return .success(processes)
        case .failure(let error):
            return .failure(error)
        }
    }

    private static func payload(for processes: [GPUProcessUsage]) -> NSArray {
        processes.map { process -> NSDictionary in
            [
                "name": process.name as NSString,
                "pid": NSNumber(value: process.pid),
                "percent": NSNumber(value: process.percent),
            ]
        } as NSArray
    }

    private static func runPowermetricsSample() -> Result<Double, GPUHelperError> {
        switch runPowermetrics(arguments: ["--samplers", "gpu_power", "-n", "1", "-i", "1000"]) {
        case .success(let text):
            guard let percent = PowermetricsGPUParser.parseGPUPercent(from: text) else {
                return .failure(.parseFailed)
            }
            return .success(percent)
        case .failure(let error):
            return .failure(error)
        }
    }

    private static func runPowermetrics(arguments: [String]) -> Result<String, GPUHelperError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/powermetrics")
        process.arguments = arguments

        let output = Pipe()
        let errorOutput = Pipe()
        process.standardOutput = output
        process.standardError = errorOutput

        do {
            try process.run()
        } catch {
            return .failure(.launchFailed(error.localizedDescription))
        }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorOutput.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(.powermetricsFailed(message?.isEmpty == false ? message! : "powermetrics exited with \(process.terminationStatus)"))
        }

        guard let text = String(data: data, encoding: .utf8) else {
            return .failure(.parseFailed)
        }

        return .success(text)
    }
}

enum GPUHelperError: LocalizedError {
    case launchFailed(String)
    case powermetricsFailed(String)
    case parseFailed

    var errorDescription: String? {
        switch self {
        case .launchFailed(let detail):
            return "Could not start powermetrics: \(detail)"
        case .powermetricsFailed(let detail):
            return detail
        case .parseFailed:
            return "No GPU residency value in powermetrics output"
        }
    }
}

