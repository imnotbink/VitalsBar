import Foundation

/// Cumulative scheduler ticks over all cores. The kernel counters are 32 bits
/// wide and wrap (about every 50 days on a 10-core Mac), so differences use
/// wrapping arithmetic.
struct CPUTicks: Equatable, Sendable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32

    static func usage(from previous: CPUTicks, to current: CPUTicks) -> CPUReading? {
        let user = Double(current.user &- previous.user) + Double(current.nice &- previous.nice)
        let system = Double(current.system &- previous.system)
        let total = user + system + Double(current.idle &- previous.idle)
        guard total > 0 else { return nil }
        return CPUReading(
            total: (user + system) / total * 100,
            user: user / total * 100,
            system: system / total * 100
        )
    }
}

enum MemoryMath {
    /// App memory + wired + compressed, the way Activity Monitor counts "Memory
    /// Used". Purgeable pages are left out: the system can drop them at any time.
    static func usedBytes(
        internalPages: UInt64, purgeablePages: UInt64, wiredPages: UInt64,
        compressorPages: UInt64, pageSize: UInt64
    ) -> UInt64 {
        (internalPages - min(purgeablePages, internalPages) + wiredPages + compressorPages) * pageSize
    }
}

/// One Metal command queue as the GPU driver reports it.
struct GPUQueue: Equatable, Sendable {
    /// Nanoseconds of GPU time since the queue was created.
    var busy: UInt64
    var lastSubmitted: UInt64
}

/// One process's connection to the GPU, which owns any number of queues.
struct GPUClient: Equatable, Sendable {
    var pid: Int32
    var name: String
    var queues: [GPUQueue]
}

enum GPUMath {
    /// GPU time one client used between two readings.
    ///
    /// Queues carry no identifier and disappear when an app releases them, so
    /// comparing plain sums goes negative and hides a busy app. Each current
    /// queue is paired with the closest earlier counter it could have grown
    /// from; one with no match is new and counts in full. Starting with the
    /// queue idle for longest keeps a busy one from taking its counter, which
    /// would make the idle queue look new.
    static func busyTime(from previous: [GPUQueue], to current: [GPUQueue]) -> UInt64 {
        var pool = previous.sorted { $0.busy > $1.busy }
        var total: UInt64 = 0
        for queue in current.sorted(by: { ($0.lastSubmitted, $0.busy) < ($1.lastSubmitted, $1.busy) }) {
            if let match = pool.firstIndex(where: { $0.busy <= queue.busy && $0.lastSubmitted <= queue.lastSubmitted }) {
                total += queue.busy - pool[match].busy
                pool.remove(at: match)
            } else {
                total += queue.busy
            }
        }
        return total
    }

    /// Percent of the elapsed time each process kept the GPU busy, keyed by pid.
    static func percentByProcess(
        from previous: [UInt64: GPUClient], to current: [UInt64: GPUClient], elapsedNanoseconds: Double
    ) -> [Int32: Double] {
        guard elapsedNanoseconds > 0 else { return [:] }
        var result: [Int32: Double] = [:]
        for (id, client) in current {
            let earlier = previous[id].map { $0.pid == client.pid ? $0.queues : [] } ?? []
            let busy = busyTime(from: earlier, to: client.queues)
            if busy > 0 {
                result[client.pid, default: 0] += Double(busy) / elapsedNanoseconds * 100
            }
        }
        return result
    }
}

/// Combines the two GPU sources into one headline number.
///
/// The driver's "Device Utilization %" restarts whenever *any* program reads it,
/// so another monitor can make it show 0 or a spike. The sum of per-process GPU
/// time can't be disturbed that way and always agrees with the app list, but it
/// misses work whose queue was already closed. So: use the sum, and add the
/// difference only when it is persistent, judged by a median that one bad
/// reading can't move.
struct GPUHeadline: Sendable {
    private var gaps: [Double] = []
    private static let window = 5
    private static let meaningfulGap = 5.0

    mutating func update(attributed: Double?, device: Double?) -> (percent: Double, unattributed: Double)? {
        guard let attributed else {
            gaps = []
            return device.map { (min(100, max(0, $0)), 0) }
        }

        let known = min(100, max(0, attributed))
        if let device {
            gaps.append(device - known)
            if gaps.count > Self.window { gaps.removeFirst() }
        }
        guard gaps.count == Self.window else { return (known, 0) }

        let median = gaps.sorted()[Self.window / 2]
        let extra = median > Self.meaningfulGap ? min(median, 100 - known) : 0
        return (known + extra, extra)
    }
}
