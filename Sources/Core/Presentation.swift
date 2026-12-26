import Foundation

enum Severity: Int, Sendable {
    case normal, elevated, critical
}

/// Turns red only when a load lasts: a single busy sample is normal use.
struct LoadAlarm: Sendable {
    static let threshold = 85
    private static let samplesNeeded = 2
    private var streak = 0

    mutating func update(percent: Int?) -> Severity {
        guard let percent, percent >= Self.threshold else {
            streak = 0
            return .normal
        }
        streak += 1
        return streak >= Self.samplesNeeded ? .critical : .normal
    }
}

extension MemoryPressure {
    var severity: Severity {
        switch self {
        case .normal: return .normal
        case .warning: return .elevated
        case .critical: return .critical
        }
    }
}

enum Format {
    /// The one place a percentage is rounded, so the menu bar, the popover and
    /// the red threshold can never disagree about the same reading.
    static func whole(_ percent: Double) -> Int {
        Int(min(100, max(0, percent)).rounded())
    }

    /// "12.3%", and "<0.1%" rather than a misleading "0.0%".
    static func fine(_ percent: Double) -> String {
        percent > 0 && percent < 0.05 ? "<0.1%" : String(format: "%.1f%%", percent)
    }

    /// Binary units, matching Activity Monitor. The decimal is dropped from 10 up.
    static func bytes(_ bytes: Double) -> String {
        let megabytes = max(0, bytes) / 1_048_576
        guard megabytes >= 1000 else { return "\(Int(megabytes.rounded())) MB" }
        let gigabytes = megabytes / 1024
        return gigabytes >= 9.95 ? "\(Int(gigabytes.rounded())) GB" : String(format: "%.1f GB", gigabytes)
    }

    static func amount(_ row: UsageRow, metric: Metric) -> String {
        metric == .memory ? bytes(row.amount) : fine(row.amount)
    }
}

enum DetailText {
    static func cpu(_ cpu: Sampled<CPUReading>) -> String {
        switch cpu {
        case .measuring: return "Measuring…"
        case .unavailable: return "Not reported by this Mac"
        case .value(let reading):
            // Derived from the rounded total so the parts always add up to it.
            let total = Format.whole(reading.total)
            let system = min(total, Format.whole(reading.system))
            return "User \(total - system)%, system \(system)%"
        }
    }

    static func gpu(_ gpu: Sampled<Double>, rows: [UsageRow]?) -> String {
        switch gpu {
        case .measuring: return "Measuring…"
        case .unavailable: return "Not reported by this Mac"
        case .value(let percent):
            guard Format.whole(percent) > 0 else { return "Idle" }
            guard let rows, let first = rows.first else { return "In use" }
            return first.amount >= percent / 2 ? "Mostly \(first.title)" : "Led by \(first.title)"
        }
    }

    static func memory(_ memory: Sampled<MemoryReading>) -> String {
        switch memory {
        case .measuring: return "Measuring…"
        case .unavailable: return "Not reported by this Mac"
        case .value(let reading):
            // 50 MB of swap is nothing; don't make it look like news.
            let swap = reading.swapUsedBytes >= 100 * 1_048_576 ? "\(Format.bytes(Double(reading.swapUsedBytes))) swap" : nil
            let lead: String
            switch reading.pressure {
            case .normal: lead = "\(Format.bytes(Double(reading.usedBytes))) used"
            case .warning: lead = "Strained"
            case .critical: lead = "Running out"
            }
            return [lead, swap].compactMap { $0 }.joined(separator: ", ")
        }
    }
}

/// The last minute or so of a metric, for the small graph.
struct History: Equatable, Sendable {
    static let capacity = 60
    private(set) var values: [Double] = []

    mutating func append(_ value: Double) {
        values.append(value)
        if values.count > Self.capacity { values.removeFirst(values.count - Self.capacity) }
    }
}
