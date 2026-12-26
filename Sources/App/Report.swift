import Foundation

/// `VitalsBar --report` prints one measurement and exits, so the numbers can be
/// compared with Activity Monitor or `top`, or pasted into a bug report.
@MainActor
enum Report {
    private static var engine: SamplingEngine?

    static func run() -> Never {
        let seconds = 2.0
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "(unknown)"
        print("VitalsBar \(version), \(ProcessInfo.processInfo.operatingSystemVersionString)")
        print("Measuring for \(Int(seconds)) seconds…")

        let engine = SamplingEngine(interval: seconds) { output in
            // The first tick comes early; wait for a full window, and for `top`
            // unless it takes longer than the engine allows it.
            ticks += 1
            // The tick right after `top` answers comes early too.
            if output.hasSystemMemory { ticksWithMemory += 1 }
            guard ticks >= 3, ticksWithMemory >= 2 || ticks >= 9 else { return }
            show(output)
            if !output.hasSystemMemory {
                print("\nThe memory list is missing WindowServer and other system processes: `top` didn't answer.")
            }
            exit(0)
        }
        self.engine = engine
        engine.start()
        engine.setWantsApps(true)
        engine.setWantsSystemMemory(true)
        RunLoop.main.run()
        exit(1)
    }

    private static var ticks = 0
    private static var ticksWithMemory = 0

    private static func show(_ output: SamplingEngine.Output) {
        let details: [Metric: String] = [
            .cpu: DetailText.cpu(output.reading.cpu),
            .gpu: DetailText.gpu(output.reading.gpu, rows: output.apps?.gpu),
            .memory: DetailText.memory(output.reading.memory),
        ]
        for metric in Metric.allCases {
            let percent = output.reading.percent(of: metric).map { String(format: "%.1f%%", $0) } ?? "–"
            print("\n\(metric.title) \(percent)  \(details[metric] ?? "")")
            for row in output.apps?.rows(for: metric) ?? [] {
                let amount = Format.amount(row, metric: metric)
                let padding = String(repeating: " ", count: max(0, 9 - amount.count))
                print("\(padding)\(amount)  \(row.title)\(row.note.map { " (\($0))" } ?? "")")
            }
        }
    }
}
