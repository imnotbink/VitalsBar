import Foundation

enum TelemetryField: String, CaseIterable, Hashable {
    case cpu
    case gpu
    case memory
}

struct TelemetryReading: Equatable {
    var cpuPercent: Double
    var gpuPercent: Double?
    var memoryPercent: Double
    var sampledAt: Date
    var staleFields: Set<TelemetryField>

    static let empty = TelemetryReading(
        cpuPercent: 0,
        gpuPercent: nil,
        memoryPercent: 0,
        sampledAt: Date(timeIntervalSince1970: 0),
        staleFields: Set(TelemetryField.allCases)
    )
}

enum PercentFormatter {
    static func menuBarText(for reading: TelemetryReading) -> String {
        let cpu = format(reading.cpuPercent, unavailable: reading.staleFields.contains(.cpu))
        let gpu = reading.gpuPercent.map { format($0, unavailable: reading.staleFields.contains(.gpu)) } ?? "--%"
        let memory = format(reading.memoryPercent, unavailable: reading.staleFields.contains(.memory))
        return "C\(cpu) G\(gpu) M\(memory)"
    }

    static func detailText(_ value: Double?) -> String {
        guard let value else { return "Unavailable" }
        return "\(format(value, unavailable: false))"
    }

    static func format(_ value: Double, unavailable: Bool) -> String {
        guard !unavailable else { return "--%" }
        let clamped = max(0, min(100, value))
        return String(format: "%02d%%", Int(clamped.rounded()))
    }
}

