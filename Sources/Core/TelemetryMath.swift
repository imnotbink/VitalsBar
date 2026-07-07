import Foundation

struct CPUCounters: Equatable {
    var user: UInt64
    var system: UInt64
    var nice: UInt64
    var idle: UInt64

    var active: UInt64 {
        user + system + nice
    }

    var total: UInt64 {
        active + idle
    }
}

enum CPUUsageCalculator {
    static func percent(previous: CPUCounters?, current: CPUCounters) -> Double? {
        guard let previous else { return nil }

        let activeDelta = saturatingDelta(current.active, previous.active)
        let totalDelta = saturatingDelta(current.total, previous.total)
        guard totalDelta > 0 else { return 0 }

        return max(0, min(100, (Double(activeDelta) / Double(totalDelta)) * 100))
    }

    private static func saturatingDelta(_ current: UInt64, _ previous: UInt64) -> UInt64 {
        current >= previous ? current - previous : 0
    }
}

enum MemoryUsageCalculator {
    static func percent(totalBytes: UInt64, internalPages: UInt64, wiredPages: UInt64, compressorPages: UInt64, pageSize: UInt64) -> Double {
        guard totalBytes > 0, pageSize > 0 else { return 0 }

        let usedPages = internalPages + wiredPages + compressorPages
        let used = usedPages.multipliedReportingOverflow(by: pageSize)
        let usedBytes = used.overflow ? totalBytes : min(used.partialValue, totalBytes)
        return max(0, min(100, (Double(usedBytes) / Double(totalBytes)) * 100))
    }
}
