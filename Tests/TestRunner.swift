import Foundation

@main
enum TestRunner {
    static func main() {
        var suite = TestSuite()

        suite.expectEqual(
            PercentFormatter.menuBarText(for: TelemetryReading(
                cpuPercent: 12.2,
                gpuPercent: 4.4,
                memoryPercent: 58.0,
                sampledAt: Date(timeIntervalSince1970: 0),
                staleFields: []
            )),
            "C12% G04% M58%",
            "menu bar text formats compact percentages"
        )

        suite.expectEqual(
            PercentFormatter.menuBarText(for: TelemetryReading(
                cpuPercent: 12,
                gpuPercent: nil,
                memoryPercent: 58,
                sampledAt: Date(timeIntervalSince1970: 0),
                staleFields: [.gpu]
            )),
            "C12% G--% M58%",
            "menu bar text marks unavailable GPU"
        )

        let previous = CPUCounters(user: 100, system: 100, nice: 0, idle: 800)
        let current = CPUCounters(user: 150, system: 130, nice: 0, idle: 920)
        suite.expectNear(
            CPUUsageCalculator.percent(previous: previous, current: current),
            40,
            tolerance: 0.001,
            "CPU delta math computes active over total"
        )

        suite.expectNear(
            MemoryUsageCalculator.percent(totalBytes: 1_000, internalPages: 4, wiredPages: 1, compressorPages: 1, pageSize: 100),
            60,
            tolerance: 0.001,
            "memory math follows Activity Monitor-style used memory"
        )

        suite.expectNear(
            PowermetricsGPUParser.parseGPUPercent(from: "GPU active residency:   3.56% (389 MHz: 3.4%)"),
            3.56,
            tolerance: 0.001,
            "parser reads active GPU residency"
        )

        suite.expectNear(
            PowermetricsGPUParser.parseGPUPercent(from: "GPU idle residency:  98.49%"),
            1.51,
            tolerance: 0.001,
            "parser falls back to 100 minus idle residency"
        )

        suite.expectNear(
            PowermetricsGPUParser.parseGPUPercent(from: "GPU HW active residency:  15.63% (338 MHz: 3.3% 618 MHz: 5.9%)"),
            15.63,
            tolerance: 0.001,
            "parser reads Apple Silicon HW active residency"
        )

        let tasksOutput = """
        Machine model: Mac14,9
        OS version: 24G84
        Boot time: Sat Jul 19 08:12:34 2026

        *** Sampled system activity (Sat Jul 19 10:00:00 2026 -0500) (1003.42ms elapsed) ***

        *** Running tasks ***

        Name                               ID     CPU ms/s  User%  Deadlines  Wakeups  GPU ms/s
        WindowServer                       362    355.13    35.05  10  20     5  6     123.40
        Google Chrome Helper (GPU)         1234   10.00     1.00   0   0      0  0     56.70
        kernel_task                        0      500.00    0.00   0   0      0  0     0.00
        ALL_TASKS                          -2     9999.00   50.00  0   0      0  0     200.00
        """
        let topGPU = PowermetricsGPUParser.parseTopGPUProcesses(from: tasksOutput, limit: 5) ?? []
        suite.expectEqual(
            topGPU.map { "\($0.name)=\(String(format: "%.2f", $0.percent))" },
            ["WindowServer=12.34", "Google Chrome Helper (GPU)=5.67"],
            "parser ranks per-process GPU usage and skips preamble and totals rows"
        )

        suite.expectEqual(
            topGPU.contains { $0.name.localizedCaseInsensitiveContains("boot time") },
            false,
            "parser never treats the Boot time preamble line as a process"
        )

        suite.expectEqual(
            PowermetricsGPUParser.parseTopGPUProcesses(from: "no tasks table here", limit: 5) == nil,
            true,
            "parser reports missing per-process GPU column as nil"
        )

        suite.finish()
    }
}

struct TestSuite {
    private var failures = 0

    mutating func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
        if actual == expected {
            print("PASS: \(message)")
        } else {
            failures += 1
            print("FAIL: \(message) expected \(expected), got \(actual)")
        }
    }

    mutating func expectNear(_ actual: Double?, _ expected: Double, tolerance: Double, _ message: String) {
        guard let actual, abs(actual - expected) <= tolerance else {
            failures += 1
            print("FAIL: \(message) expected \(expected), got \(String(describing: actual))")
            return
        }

        print("PASS: \(message)")
    }

    func finish() -> Never {
        if failures == 0 {
            print("All tests passed")
            exit(0)
        }

        print("\(failures) test(s) failed")
        exit(1)
    }
}
