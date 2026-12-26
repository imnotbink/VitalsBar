import Foundation

enum Metric: String, CaseIterable, Identifiable, Sendable {
    case cpu, gpu, memory

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "Memory"
        }
    }

    /// Single letter used in the menu bar.
    var letter: String { String(title.prefix(1)) }
}

/// A value that may not exist yet, or may never exist on this Mac. The two are
/// kept apart so "not measured yet" is never displayed as a real zero.
enum Sampled<Value: Equatable & Sendable>: Equatable, Sendable {
    case measuring
    case unavailable
    case value(Value)

    var value: Value? {
        if case .value(let value) = self { return value }
        return nil
    }
}

struct CPUReading: Equatable, Sendable {
    /// All three are percentages of the whole machine (every core busy = 100).
    var total: Double
    var user: Double
    var system: Double
}

/// The kernel's own judgement of memory health (kern.memorystatus_vm_pressure_level).
/// Percent used says little on macOS, which fills spare memory on purpose.
enum MemoryPressure: Int32, Sendable {
    case normal = 1
    case warning = 2
    case critical = 4
}

struct MemoryReading: Equatable, Sendable {
    var usedBytes: UInt64
    var totalBytes: UInt64
    var swapUsedBytes: UInt64
    var pressure: MemoryPressure

    var percent: Double {
        totalBytes > 0 ? min(100, Double(usedBytes) / Double(totalBytes) * 100) : 0
    }
}

struct Reading: Equatable, Sendable {
    var cpu: Sampled<CPUReading> = .measuring
    var gpu: Sampled<Double> = .measuring
    var memory: Sampled<MemoryReading> = .measuring

    func percent(of metric: Metric) -> Double? {
        switch metric {
        case .cpu: return cpu.value?.total
        case .gpu: return gpu.value
        case .memory: return memory.value?.percent
        }
    }
}

/// One line of a "using the most" list.
struct UsageRow: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    /// Plain-English description, or how many processes the row covers.
    var note: String?
    /// Bundle whose icon represents the row; nil for daemons and tools.
    var iconPath: String?
    /// Percent for CPU and GPU, bytes for memory.
    var amount: Double
    /// Size relative to the first row, for the bar.
    var fraction: Double
}

struct AppUsage: Equatable, Sendable {
    var cpu: [UsageRow]
    /// nil when this Mac doesn't report GPU use per process.
    var gpu: [UsageRow]?
    var memory: [UsageRow]

    func rows(for metric: Metric) -> [UsageRow]? {
        switch metric {
        case .cpu: return cpu
        case .gpu: return gpu
        case .memory: return memory
        }
    }
}
