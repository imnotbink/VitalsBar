import Foundation

/// Parses `top -l 1 -stats pid,mem`.
enum TopOutput {
    static func memory(_ text: String) -> [Int32: UInt64] {
        var result: [Int32: UInt64] = [:]
        var inTable = false
        for line in text.split(separator: "\n") {
            let columns = line.split(separator: " ")
            // Everything above the column titles is a summary, not processes.
            guard inTable else {
                inTable = columns.first == "PID"
                continue
            }
            if columns.count >= 2, let pid = Int32(columns[0]), let bytes = bytes(columns[1]) {
                result[pid] = bytes
            }
        }
        return result
    }

    /// "587M", "1234K+", "2G-", "0B"
    static func bytes(_ text: Substring) -> UInt64? {
        let digits = text.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(digits) else { return nil }
        switch text.dropFirst(digits.count).first {
        case "K": return UInt64(value * 1_024)
        case "M": return UInt64(value * 1_048_576)
        case "G": return UInt64(value * 1_073_741_824)
        case "B", nil: return UInt64(value)
        default: return nil
        }
    }
}
