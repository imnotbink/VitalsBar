import Foundation

struct GPUProcessUsage: Equatable {
    var name: String
    var pid: Int
    var percent: Double
}

enum PowermetricsGPUParser {
    /// Parses the per-process table from `powermetrics --samplers tasks --show-process-gpu`.
    /// The GPU ms/s column reports milliseconds of GPU time per second, so 1000 ms/s == 100%.
    static func parseTopGPUProcesses(from text: String, limit: Int) -> [GPUProcessUsage]? {
        guard text.contains("GPU ms/s") else { return nil }

        let rowPattern = #"^(\S.*?)\s+(-?\d+)\s+(.*\S)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: rowPattern) else { return nil }

        var totals: [String: (pid: Int, largest: Double, percent: Double)] = [:]
        var inTable = false
        for line in text.split(separator: "\n") {
            let row = String(line)

            // The preamble (Boot time, Machine model, sample headers, …) can
            // coincidentally match the row regex, so only read rows that sit
            // between the column-header line and the end of the table.
            if !inTable {
                inTable = row.contains("GPU ms/s")
                continue
            }
            let trimmed = row.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("***") { break }

            let range = NSRange(row.startIndex..<row.endIndex, in: row)
            guard let match = regex.firstMatch(in: row, options: [], range: range),
                  match.numberOfRanges >= 4,
                  let nameRange = Range(match.range(at: 1), in: row),
                  let idRange = Range(match.range(at: 2), in: row),
                  let restRange = Range(match.range(at: 3), in: row),
                  let pid = Int(row[idRange]), pid >= 0 else {
                continue
            }

            let name = row[nameRange].trimmingCharacters(in: .whitespaces)
            guard name != "ALL_TASKS", name != "DEAD_TASKS", !name.isEmpty else { continue }

            guard let lastToken = row[restRange].split(whereSeparator: { $0 == " " || $0 == "\t" }).last,
                  let gpuMilliseconds = Double(lastToken) else {
                continue
            }

            let percent = max(0, min(100, gpuMilliseconds / 10))
            guard percent >= 0.05 else { continue }

            if var entry = totals[name] {
                entry.percent += percent
                if percent > entry.largest {
                    entry.largest = percent
                    entry.pid = pid
                }
                totals[name] = entry
            } else {
                totals[name] = (pid, percent, percent)
            }
        }

        return totals
            .map { GPUProcessUsage(name: $0.key, pid: $0.value.pid, percent: min(100, $0.value.percent)) }
            .sorted { $0.percent > $1.percent }
            .prefix(limit)
            .map { $0 }
    }

    static func parseGPUPercent(from text: String) -> Double? {
        // Apple Silicon labels the line "GPU HW active residency"; Intel omits "HW".
        if let active = firstPercent(after: #"GPU\s+(?:HW\s+)?active\s+residency:"#, in: text) {
            return max(0, min(100, active))
        }

        if let idle = firstPercent(after: #"GPU\s+idle\s+residency:"#, in: text) {
            return max(0, min(100, 100 - idle))
        }

        return nil
    }

    private static func firstPercent(after prefixPattern: String, in text: String) -> Double? {
        let pattern = prefixPattern + #"\s*([0-9]*\.?[0-9]+)\s*%"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }

        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2,
              let valueRange = Range(match.range(at: 1), in: text) else {
            return nil
        }

        return Double(text[valueRange])
    }
}

