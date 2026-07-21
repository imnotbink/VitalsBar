import Foundation
import IOKit

/// Per-process GPU usage read from the accelerator's user clients.
///
/// `powermetrics --show-process-gpu` is documented as "only available on certain
/// hardware" and reports nothing on Apple Silicon, so the privileged helper
/// can't provide this. The accelerator instead publishes an `AppUsage` array on
/// each `AGXDeviceUserClient`, holding a monotonic `accumulatedGPUTime` counter
/// per Metal command queue. Sampling that twice and dividing the delta by the
/// elapsed time gives a real per-process percentage, with no privileges.
enum GPUProcessSampler {
    struct Snapshot {
        var takenAt: Date
        /// Cumulative GPU time per pid, in nanoseconds.
        var gpuTimeByPID: [Int: UInt64]
        var namesByPID: [Int: String]
    }

    /// `accumulatedGPUTime` is reported in nanoseconds, not mach ticks: treating
    /// it as ticks yields more GPU time than the machine has been powered on.
    private static let nanosecondsPerSecond: Double = 1e9

    static func snapshot() -> Snapshot? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var gpuTimeByPID: [Int: UInt64] = [:]
        var namesByPID: [Int: String] = [:]

        while true {
            let accelerator = IOIteratorNext(iterator)
            guard accelerator != 0 else { break }
            defer { IOObjectRelease(accelerator) }

            var children: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &children) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(children) }

            while true {
                let client = IOIteratorNext(children)
                guard client != 0 else { break }
                defer { IOObjectRelease(client) }

                var unmanagedProperties: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(
                    client,
                    &unmanagedProperties,
                    kCFAllocatorDefault,
                    0
                ) == KERN_SUCCESS,
                    let properties = unmanagedProperties?.takeRetainedValue() as? [String: Any],
                    let creator = properties["IOUserClientCreator"] as? String,
                    let owner = parseCreator(creator) else {
                    continue
                }

                let usage = properties["AppUsage"] as? [[String: Any]] ?? []
                let total = usage.reduce(UInt64(0)) { runningTotal, entry in
                    guard let time = entry["accumulatedGPUTime"] as? NSNumber else { return runningTotal }
                    return runningTotal &+ time.uint64Value
                }

                namesByPID[owner.pid] = owner.name
                gpuTimeByPID[owner.pid, default: 0] &+= total
            }
        }

        guard !namesByPID.isEmpty else { return nil }
        return Snapshot(takenAt: Date(), gpuTimeByPID: gpuTimeByPID, namesByPID: namesByPID)
    }

    /// Percentage of wall-clock time each process spent on the GPU between two
    /// snapshots, highest first.
    static func usage(from previous: Snapshot, to current: Snapshot, limit: Int) -> [GPUProcessUsage] {
        let elapsed = current.takenAt.timeIntervalSince(previous.takenAt)
        guard elapsed > 0 else { return [] }

        var results: [GPUProcessUsage] = []
        for (pid, currentTime) in current.gpuTimeByPID {
            let previousTime = previous.gpuTimeByPID[pid] ?? 0
            guard currentTime > previousTime else { continue }

            let seconds = Double(currentTime - previousTime) / nanosecondsPerSecond
            let percent = min(100, seconds / elapsed * 100)
            guard percent >= 0.05 else { continue }

            results.append(GPUProcessUsage(
                name: current.namesByPID[pid] ?? "pid \(pid)",
                pid: pid,
                percent: percent
            ))
        }

        return Array(results.sorted { $0.percent > $1.percent }.prefix(limit))
    }

    /// Parses the `"pid 439, WindowServer"` form used by IOUserClientCreator.
    private static func parseCreator(_ creator: String) -> (pid: Int, name: String)? {
        guard let separator = creator.range(of: ", ") else { return nil }
        let pidPart = creator[creator.startIndex..<separator.lowerBound]
        let name = String(creator[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard let pid = Int(pidPart.replacingOccurrences(of: "pid ", with: "").trimmingCharacters(in: .whitespaces)),
              !name.isEmpty else {
            return nil
        }
        return (pid, name)
    }
}
