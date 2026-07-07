import AppKit
import Foundation

struct TopProcess: Identifiable {
    var id: String
    var name: String
    var caption: String?
    var detail: String
    var fraction: Double
    var icon: NSImage?
}

extension TopProcess: Equatable {
    static func == (lhs: TopProcess, rhs: TopProcess) -> Bool {
        lhs.id == rhs.id
            && lhs.name == rhs.name
            && lhs.caption == rhs.caption
            && lhs.detail == rhs.detail
            && abs(lhs.fraction - rhs.fraction) < 0.0005
    }
}

/// Samples per-process CPU and memory usage via /bin/ps, aggregated by app name.
enum ProcessSampler {
    static func topCPU(limit: Int = 5) async -> [TopProcess] {
        let totals = await runPS(column: "pcpu")
        let cores = Double(max(1, ProcessInfo.processInfo.activeProcessorCount))
        let top = totals.sorted { $0.value.total > $1.value.total }.prefix(limit)
        let peak = (top.first?.value.total ?? 0) / cores

        return top.map { name, aggregate in
            let percentOfTotal = aggregate.total / cores
            return makeProcess(
                rawName: name,
                pid: aggregate.pid,
                detail: String(format: "%.1f%%", percentOfTotal),
                fraction: peak > 0 ? percentOfTotal / peak : 0
            )
        }
    }

    static func topMemory(limit: Int = 5) async -> [TopProcess] {
        let totals = await runPS(column: "rss")
        let top = totals.sorted { $0.value.total > $1.value.total }.prefix(limit)
        let peak = top.first?.value.total ?? 0

        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory

        return top.map { name, aggregate in
            makeProcess(
                rawName: name,
                pid: aggregate.pid,
                detail: formatter.string(fromByteCount: Int64(aggregate.total * 1024)),
                fraction: peak > 0 ? aggregate.total / peak : 0
            )
        }
    }

    static func makeProcess(rawName: String, pid: pid_t?, detail: String, fraction: Double) -> TopProcess {
        let resolved = ProcessResolver.resolve(name: rawName, pid: pid)
        return TopProcess(
            id: rawName,
            name: resolved.title,
            caption: resolved.caption,
            detail: detail,
            fraction: fraction,
            icon: resolved.icon
        )
    }

    /// Sum per process name, remembering the pid of the largest contributor
    /// so app icon lookup points at the most representative process.
    private struct Aggregate {
        var total: Double
        var largest: Double
        var pid: pid_t
    }

    private static func runPS(column: String) async -> [String: Aggregate] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: samplePS(column: column))
            }
        }
    }

    private static func samplePS(column: String) -> [String: Aggregate] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-A", "-c", "-o", "\(column)=", "-o", "pid=", "-o", "comm="]

        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return [:]
        }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            return [:]
        }

        var totals: [String: Aggregate] = [:]
        for line in text.split(separator: "\n") {
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard tokens.count >= 3,
                  let value = Double(tokens[0]),
                  let pid = pid_t(tokens[1]) else {
                continue
            }

            let name = tokens[2...].joined(separator: " ")
            guard !name.isEmpty else { continue }

            if var aggregate = totals[name] {
                aggregate.total += value
                if value > aggregate.largest {
                    aggregate.largest = value
                    aggregate.pid = pid
                }
                totals[name] = aggregate
            } else {
                totals[name] = Aggregate(total: value, largest: value, pid: pid)
            }
        }

        return totals
    }
}
