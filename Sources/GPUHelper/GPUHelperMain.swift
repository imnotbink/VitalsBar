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
    private let lock = NSLock()
    private var cachedSample: (date: Date, value: Double)?

    func helperStatus(reply: @escaping (NSString) -> Void) {
        reply("running")
    }

    func latestGPUPercent(reply: @escaping (NSNumber?, NSString?) -> Void) {
        if let cached = recentCachedSample() {
            reply(NSNumber(value: cached), nil)
            return
        }

        switch Self.runPowermetricsSample() {
        case .success(let percent):
            cache(percent)
            reply(NSNumber(value: percent), nil)
        case .failure(let error):
            reply(nil, error.localizedDescription as NSString)
        }
    }

    private func recentCachedSample() -> Double? {
        lock.lock()
        defer { lock.unlock() }

        guard let cachedSample, Date().timeIntervalSince(cachedSample.date) < 1.5 else {
            return nil
        }

        return cachedSample.value
    }

    private func cache(_ value: Double) {
        lock.lock()
        cachedSample = (Date(), value)
        lock.unlock()
    }

    func topGPUProcesses(reply: @escaping (NSArray?, NSString?) -> Void) {
        switch Self.runPowermetrics(arguments: ["--samplers", "tasks", "--show-process-gpu", "-n", "1", "-i", "1000"]) {
        case .success(let text):
            guard let processes = PowermetricsGPUParser.parseTopGPUProcesses(from: text, limit: 5) else {
                reply(nil, "No per-process GPU data in powermetrics output" as NSString)
                return
            }

            let payload = processes.map { process -> NSDictionary in
                [
                    "name": process.name as NSString,
                    "pid": NSNumber(value: process.pid),
                    "percent": NSNumber(value: process.percent),
                ]
            }
            reply(payload as NSArray, nil)
        case .failure(let error):
            reply(nil, error.localizedDescription as NSString)
        }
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

