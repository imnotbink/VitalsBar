import Foundation

/// Dependency-free tests for Sources/Core. Run with `make test`.
@main
enum TestRunner {
    static func main() {
        cpuTests()
        memoryTests()
        gpuTests()
        presentationTests()
        groupingTests()
        attributionTests()
        Check.finish()
    }

    // MARK: Totals

    static func cpuTests() {
        let start = CPUTicks(user: 100, system: 100, idle: 800, nice: 0)
        let usage = CPUTicks.usage(from: start, to: CPUTicks(user: 140, system: 130, idle: 920, nice: 10))
        Check.near(usage?.total, 40, "CPU total is active over elapsed ticks")
        Check.near(usage?.user, 25, "nice time counts as user time")
        Check.near(usage?.system, 15, "CPU system share")
        Check.equal(CPUTicks.usage(from: start, to: start), nil, "no elapsed ticks gives no reading, not 0%")

        let nearWrap = CPUTicks(user: .max - 9, system: 0, idle: .max - 29, nice: 0)
        let wrapped = CPUTicks.usage(from: nearWrap, to: CPUTicks(user: 10, system: 0, idle: 50, nice: 0))
        Check.near(wrapped?.total, 20, "32-bit counters may wrap")
    }

    static func memoryTests() {
        func used(purgeable: UInt64) -> UInt64 {
            MemoryMath.usedBytes(internalPages: 50, purgeablePages: purgeable, wiredPages: 20, compressorPages: 10, pageSize: 100)
        }
        Check.equal(used(purgeable: 0), 8_000, "memory used is app, wired and compressed")
        Check.equal(used(purgeable: 15), 6_500, "purgeable memory isn't used memory")
        Check.equal(used(purgeable: 999), 3_000, "purgeable can't exceed app memory")

        let text = """
        Processes: 612 total, 3 running
        PhysMem: 15G used (2830M wired), 774M unused.

        PID    MEM
        669    579M+
        0      56M
        43793  5552K-
        12     1.5G
        9      0B
        7      N/A
        """
        let expected: [Int32: UInt64] = [669: 607_125_504, 0: 58_720_256, 43793: 5_685_248, 12: 1_610_612_736, 9: 0]
        Check.equal(TopOutput.memory(text), expected, "top output: sizes, trends, and no summary lines")
        Check.equal(TopOutput.memory("Boot time: Sat 19 2026"), [:], "top output without a table gives nothing")
    }

    static func gpuTests() {
        func queue(_ busy: UInt64, _ last: UInt64 = 1) -> GPUQueue { GPUQueue(busy: busy, lastSubmitted: last) }
        Check.equal(GPUMath.busyTime(from: [queue(100)], to: [queue(150, 2)]), 50, "a queue's growth is counted")
        Check.equal(GPUMath.busyTime(from: [queue(100)], to: [queue(100)]), 0, "an idle queue adds nothing")
        Check.equal(GPUMath.busyTime(from: [], to: [queue(30)]), 30, "a new queue counts in full")
        Check.equal(
            GPUMath.busyTime(from: [queue(100), queue(9_000)], to: [queue(160, 2)]), 60,
            "a closed queue doesn't hide work on the remaining one"
        )
        Check.equal(
            GPUMath.busyTime(from: [queue(100, 5), queue(50, 5)], to: [queue(70, 6), queue(130, 6)]), 50,
            "queues are paired by size, not by position"
        )
        Check.equal(
            GPUMath.busyTime(from: [queue(100, 10), queue(90, 60)], to: [queue(100, 10), queue(101, 70)]), 11,
            "a busy queue overtaking an idle one isn't a spike"
        )

        let before: [UInt64: GPUClient] = [
            1: GPUClient(pid: 10, name: "a", queues: [queue(0)]), 2: GPUClient(pid: 10, name: "a", queues: [queue(500)]),
        ]
        let after: [UInt64: GPUClient] = [
            1: GPUClient(pid: 10, name: "a", queues: [queue(200, 2)]), 3: GPUClient(pid: 20, name: "b", queues: [queue(100, 2)]),
        ]
        Check.equal(
            GPUMath.percentByProcess(from: before, to: after, elapsedNanoseconds: 1_000), [10: 20, 20: 10],
            "GPU percent per process, with one connection closed and one opened"
        )
        Check.equal(GPUMath.percentByProcess(from: before, to: after, elapsedNanoseconds: 0), [:], "no elapsed time, no GPU rate")

        var headline = GPUHeadline()
        Check.near(headline.update(attributed: 30, device: 100)?.percent, 30, "one device spike doesn't reach the headline")
        for _ in 0..<3 { _ = headline.update(attributed: 30, device: 31) }
        Check.near(headline.update(attributed: 30, device: 0)?.percent, 30, "nor does a device value reset by another monitor")
        var churn = GPUHeadline()
        for _ in 0..<4 { _ = churn.update(attributed: 5, device: 60) }
        let persistent = churn.update(attributed: 5, device: 60)
        Check.near(persistent?.percent, 60, "a persistent gap is added")
        Check.near(persistent?.unattributed, 55, "and reported as unattributed")
        var fallback = GPUHeadline()
        Check.near(fallback.update(attributed: nil, device: 42)?.percent, 42, "device value alone when per-app data is missing")
        Check.equal(fallback.update(attributed: nil, device: nil) == nil, true, "no GPU source, no number")
        Check.near(fallback.update(attributed: 130, device: nil)?.percent, 100, "GPU is capped at 100")
    }

    // MARK: Presentation

    static func presentationTests() {
        Check.equal(Format.whole(84.6), 85, "percent rounds once, for every place it is shown")
        Check.equal(Format.whole(130), 100, "percent is capped")
        Check.equal(Format.fine(0.02), "<0.1%", "tiny use isn't shown as zero")
        Check.equal(Format.fine(12.34), "12.3%", "one decimal in lists")
        Check.equal(Format.bytes(746 * 1_048_576), "746 MB", "megabytes")
        Check.equal(Format.bytes(6.72 * 1_073_741_824), "6.7 GB", "gigabytes")
        Check.equal(Format.bytes(12.4 * 1_073_741_824), "12 GB", "no decimal from 10 GB")

        var alarm = LoadAlarm()
        Check.equal(alarm.update(percent: 99), .normal, "one busy sample isn't an alarm")
        Check.equal(alarm.update(percent: 85), .critical, "85% twice in a row is")
        Check.equal(alarm.update(percent: 84), .normal, "and it clears at once")
        Check.equal(alarm.update(percent: nil), .normal, "no reading, no alarm")

        let cpu = CPUReading(total: 12.4, user: 7.9, system: 4.5)
        Check.equal(DetailText.cpu(.value(cpu)), "User 7%, system 5%", "CPU parts add up to the shown total")
        Check.equal(DetailText.cpu(.measuring), "Measuring…", "no fake zero before the first reading")
        Check.equal(DetailText.gpu(.value(0.2), rows: []), "Idle", "idle GPU")
        let rows = [UsageRow(id: "a", title: "Blender", amount: 30, fraction: 1)]
        Check.equal(DetailText.gpu(.value(40), rows: rows), "Mostly Blender", "GPU names its main user")
        Check.equal(DetailText.gpu(.value(90), rows: rows), "Led by Blender", "without overstating it")

        var memory = MemoryReading(usedBytes: 10 << 30, totalBytes: 16 << 30, swapUsedBytes: 5 << 30, pressure: .normal)
        Check.equal(DetailText.memory(.value(memory)), "10 GB used, 5.0 GB swap", "memory detail")
        memory.swapUsedBytes = 20 << 20
        Check.equal(DetailText.memory(.value(memory)), "10 GB used", "trivial swap isn't mentioned")
        memory.pressure = .warning
        Check.equal(DetailText.memory(.value(memory)), "Strained", "memory pressure is named")
        Check.equal(ProcessNotes.all.filter { $0.count > ProcessNotes.maxLength }, [], "process notes fit on a row")
        Check.near(memory.percent, 62.5, "memory percent is used over installed")
        Check.equal(MemoryPressure.critical.severity, .critical, "memory turns red on pressure, not on percent")

        var history = History()
        for value in 0..<100 { history.append(Double(value)) }
        Check.equal(history.values.count, History.capacity, "history is bounded")
        Check.equal(history.values.last, 99, "history keeps the newest")
    }

    // MARK: Grouping

    static let chrome = "/Applications/Google Chrome.app"
    static let claude = "/Applications/Claude.app"
    static let terminal = "/System/Applications/Utilities/Terminal.app"

    static func facts(_ path: String) -> BundleFacts {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        return BundleFacts(
            name: name, identifier: path == terminal ? "com.apple.Terminal" : "test.\(name)",
            isBackgroundOnly: name == "BackgroundHelper"
        )
    }

    static func process(_ pid: Int32, _ path: String, parent: Int32 = 1, coalition: UInt64 = 0, startedAt: Int64 = 0) -> ProcessIdentity {
        ProcessIdentity(pid: pid, parent: parent, startedAt: startedAt, path: path, coalition: coalition)
    }

    static func groupingTests() {
        let nested = chrome + "/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"
        Check.equal(ProcessGrouping.outermostApp(in: nested), chrome, "a helper belongs to the outer app")
        let python = "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python"
        Check.equal(ProcessGrouping.outermostApp(in: python), nil, "Xcode's Python isn't Xcode")
        Check.equal(ProcessGrouping.outermostApp(in: "/usr/libexec/logd"), nil, "a daemon has no app")
        let simulator = "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app"
        Check.equal(ProcessGrouping.outermostApp(in: simulator + "/Contents/MacOS/Simulator"), simulator, "the iOS Simulator is an app")
        Check.equal(process(1, "/Users/me/.local/share/claude/versions/2.1.346").executable, "claude", "a version number isn't a name")
        Check.equal(process(1, "/opt/homebrew/bin/python3.12").executable, "python3.12", "a name with a version is kept")
        Check.equal(ProcessGrouping.kind(of: "/Library/Developer/CommandLineTools/usr/bin/clang"), .tool, "Apple's command line tools are tools")

        let list = [
            process(0, "kernel_task", parent: 0, coalition: 1),
            process(1, "/sbin/launchd", parent: 0, coalition: 1),
            process(10, chrome + "/Contents/MacOS/Google Chrome", coalition: 50),
            process(11, nested, parent: 10, coalition: 50),
            process(20, claude + "/Contents/MacOS/Claude", coalition: 60),
            process(21, "/opt/homebrew/bin/node", parent: 20, coalition: 60),
            process(22, "/Applications/Blender.app/Contents/MacOS/Blender", parent: 21, coalition: 60),
            process(23, "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent", coalition: 60, startedAt: 9),
            process(24, "/Library/X/BackgroundHelper.app/Contents/MacOS/BackgroundHelper", parent: 20, coalition: 60),
            process(30, terminal + "/Contents/MacOS/Terminal", coalition: 70),
            process(31, "/bin/zsh", parent: 30, coalition: 70),
            process(32, "/opt/homebrew/bin/node", parent: 31, coalition: 70),
            process(40, "/System/Library/Frameworks/CoreServices.framework/mds", coalition: 80),
            process(41, "/System/Library/Frameworks/CoreServices.framework/mdworker_shared", coalition: 81),
            process(42, "/opt/homebrew/bin/node", coalition: 82),
            process(43, "/Library/PrivilegedHelperTools/com.vendor.helper", coalition: 83),
            process(44, "/usr/libexec/logd"),
            process(45, "/bin/bash", coalition: 84),
            process(46, "/opt/homebrew/bin/node", parent: 45, coalition: 84),
            process(47, "/usr/libexec/spotlightknowledged.importer", coalition: 85),
            process(48, "/System/Library/Frameworks/Metal.framework/XPCServices/MTLCompilerService.xpc/Contents/MacOS/MTLCompilerService", coalition: 70, startedAt: 9),
        ]
        let table = Dictionary(uniqueKeysWithValues: list.map { ($0.pid, $0) })
        let owners = ProcessGrouping.owners(of: table, facts: facts)
        Check.equal(owners[0], ProcessGrouping.kernel, "kernel_task is listed")
        Check.equal(owners[11], .app(path: chrome), "Chrome's helpers are Chrome")
        Check.equal(owners[21], .app(path: claude), "a tool an app runs belongs to the app")
        Check.equal(owners[22], .app(path: "/Applications/Blender.app"), "an app started by another app is itself")
        Check.equal(owners[23], .app(path: claude), "web content belongs to the app showing it")
        Check.equal(owners[24], .app(path: claude), "a background-only helper app isn't its own row")
        Check.equal(owners[31], .app(path: terminal), "a shell is part of Terminal")
        Check.equal(owners[32], .tool(name: "node", terminalPath: terminal), "a job in Terminal gets its own row")
        Check.equal(owners[40], owners[41], "search daemons share one row")
        Check.equal(owners[42], .process(name: "node", kind: .tool), "a stray command is a tool, not part of macOS")
        Check.equal(owners[43], .process(name: "com.vendor.helper", kind: .background), "a vendor daemon isn't part of macOS")
        Check.equal(owners[44], .process(name: "logd", kind: .system), "without coalitions a process stands for itself")
        Check.equal(owners[45], .process(name: "bash", kind: .tool), "someone's script isn't part of macOS")
        Check.equal(owners[46], .process(name: "node", kind: .tool), "and the program it runs is named")
        Check.equal(owners[47], owners[40], "every Spotlight daemon is in the Spotlight row")
        Check.equal(owners[48], .app(path: terminal), "a macOS service working for Terminal isn't a job")
    }

    static func attributionTests() {
        func snapshot(
            _ ticks: UInt64, _ processes: [ProcessIdentity], cpu: [Int32: UInt64],
            footprint: [Int32: UInt64] = [:], coalitions: [UInt64: UInt64] = [:]
        ) -> ProcessSnapshot {
            ProcessSnapshot(
                ticks: ticks, wallMicroseconds: Int64(ticks),
                processes: Dictionary(uniqueKeysWithValues: processes.map { ($0.pid, $0) }),
                cpuTicks: cpu, footprint: footprint, coalitionTicks: coalitions
            )
        }
        let app = process(20, claude + "/Contents/MacOS/Claude", coalition: 60)
        let node = process(21, "/opt/homebrew/bin/node", parent: 20, coalition: 60)
        let windowServer = process(30, "/System/Library/PrivateFrameworks/SkyLight.framework/WindowServer", coalition: 70)
        let reused = process(40, "/usr/bin/yes", coalition: 80, startedAt: 1_500)
        let missed = process(41, "/usr/bin/old", coalition: 81, startedAt: 10)

        let before = snapshot(
            1_000, [app, node, windowServer, process(40, "/bin/ls", coalition: 79)],
            cpu: [20: 100, 21: 0, 40: 900], coalitions: [1: 0, 60: 500, 70: 1_000, 80: 0]
        )
        let after = snapshot(
            2_000, [app, node, windowServer, reused, missed],
            cpu: [20: 200, 21: 300, 40: 50, 41: 7_000], coalitions: [1: 40, 60: 1_100, 70: 1_200, 80: 50]
        )
        let owners = ProcessGrouping.owners(of: after.processes, facts: facts)
        // 1000 ticks on 4 cores: 40 ticks are 1%.
        let ledger = UsageAttribution.cpu(from: before, to: after, owners: owners, cores: 4, headline: 50, facts: facts)
        Check.near(ledger.entries[.app(path: claude)]?.amount, 15, "an app gets its processes plus commands that already ended")
        Check.near(ledger.entries[owners[30]!]?.amount, 5, "root processes are measured through their coalition")
        Check.near(ledger.entries[owners[40]!]?.amount, 1.25, "a reused pid starts from zero")
        Check.equal(ledger.entries[owners[41]!] == nil, true, "a process missed earlier isn't credited with its whole life")
        Check.near(ledger.entries[ProcessGrouping.kernel]?.amount, 1, "kernel time is listed")

        let rows = ledger.rows(limit: 2, minimum: 0.05, facts: facts)
        Check.equal(rows.map(\.title), ["Claude", "WindowServer"], "rows are sorted and limited")
        Check.equal(rows.first?.note, "2 processes", "a row says how many processes it covers")
        Check.equal(rows.last?.note, "Draws your whole screen", "system processes are explained")
        Check.near(rows.last?.fraction, 1.0 / 3, "bars are relative to the first row")
        Check.equal(Set(rows.map(\.id)).count, rows.count, "row ids are unique")

        var blind = after
        blind.coalitionTicks = [:]
        let partial = UsageAttribution.cpu(from: before, to: blind, owners: owners, cores: 4, headline: 50, facts: facts)
        Check.near(partial.total, 50, "without coalition counters the rest is shown as other")

        // make has been running; its compilers came and went between readings.
        let shell = [
            process(50, terminal + "/Contents/MacOS/Terminal", coalition: 90), process(51, "/bin/zsh", parent: 50, coalition: 90),
            process(52, "/usr/bin/make", parent: 51, coalition: 90),
        ]
        var early = snapshot(1_000, shell, cpu: [50: 0, 51: 0, 52: 0], coalitions: [90: 0])
        var late = snapshot(2_000, shell, cpu: [50: 40, 51: 0, 52: 40], coalitions: [90: 880])
        early.childTicks = [51: 0, 52: 100]
        late.childTicks = [51: 5_000, 52: 700]
        let jobs = ProcessGrouping.owners(of: late.processes, facts: facts)
        let build = UsageAttribution.cpu(from: early, to: late, owners: jobs, cores: 4, headline: 22, facts: facts)
        Check.near(build.entries[.tool(name: "make", terminalPath: terminal)]?.amount, 16, "a build gets the time of its finished compilers")
        Check.near(build.entries[.app(path: terminal)]?.amount, 1, "Terminal only gets its own")
        Check.near(build.entries[.tool(name: "Other commands", terminalPath: terminal)]?.amount, 5, "what no job claims is still listed")
        late.childTicks[52] = 9_100
        let capped = UsageAttribution.cpu(from: early, to: late, owners: jobs, cores: 4, headline: 22, facts: facts)
        Check.near(capped.total, 22, "finished commands never add up to more than was used")

        let daemon = process(60, "/usr/libexec/newd", coalition: 95, startedAt: 1_500)
        let started = UsageAttribution.cpu(
            from: snapshot(1_000, [], cpu: [:], coalitions: [1: 0]), to: snapshot(2_000, [daemon], cpu: [:], coalitions: [1: 0, 95: 400]),
            owners: [60: .process(name: "newd", kind: .system)], cores: 4, headline: 10, facts: facts
        )
        Check.near(started.total, 0, "a restarted service isn't credited with its earlier runs")
        var fresh = snapshot(2_000, [daemon], cpu: [:], coalitions: [1: 0, 95: 400])
        fresh.coalitionAge = [95: 500]
        let new = UsageAttribution.cpu(
            from: snapshot(1_000, [], cpu: [:], coalitions: [1: 0]), to: fresh,
            owners: [60: .process(name: "newd", kind: .system)], cores: 4, headline: 10, facts: facts
        )
        Check.near(new.total, 10, "a service that never ran before is measured at once")

        // npm waited for a command that earlier readings already listed.
        let npm = process(53, "/opt/homebrew/bin/npm", parent: 51, coalition: 90)
        let long = process(54, "/opt/homebrew/bin/node", parent: 53, coalition: 90)
        var with = snapshot(1_000, shell + [npm, long], cpu: [50: 0, 51: 0, 52: 0, 53: 0, 54: 50_000], coalitions: [90: 0])
        var without = snapshot(2_000, shell + [npm], cpu: [50: 0, 51: 0, 52: 0, 53: 0], coalitions: [90: 1_100])
        with.childTicks = [52: 0, 53: 0, 54: 0]
        without.childTicks = [52: 1_000, 53: 50_100]
        let handover = UsageAttribution.cpu(
            from: with, to: without, owners: ProcessGrouping.owners(of: without.processes, facts: facts),
            cores: 4, headline: 27.5, facts: facts
        )
        Check.near(handover.entries[.tool(name: "make", terminalPath: terminal)]?.amount, 25, "another job's command ending doesn't hide a build")
        Check.near(handover.entries[.tool(name: "npm", terminalPath: terminal)]?.amount, 2.5, "and its time isn't counted twice")

        var busyChild = UsageLedger(owners: owners)
        busyChild.add(1, to: .app(path: claude), part: "Claude")
        busyChild.add(9, to: .app(path: claude), part: "cmd:node")
        Check.equal(busyChild.rows(limit: 5, minimum: 0, facts: facts).first?.note, "Mostly node", "an app's busy command is named")

        let memory = snapshot(1, [app, node, windowServer], cpu: [:], footprint: [20: 100, 21: 50])
        let bytes = UsageAttribution.memory(in: memory, owners: owners, systemMemory: [30: 70, 20: 9_999])
        Check.near(bytes.entries[.app(path: claude)]?.amount, 150, "memory adds up per app; our own reading wins over top's")
        Check.near(bytes.entries[owners[30]!]?.amount, 70, "top fills in other users' processes")

        let gpu = UsageAttribution.gpu(
            percentByProcess: [20: 10, 999: 5], names: [999: "gone"], unattributed: 8,
            processes: after.processes, owners: owners
        )
        Check.equal(gpu.rows(limit: 5, minimum: 0, facts: facts).map(\.title), ["Claude", "Other GPU work", "gone"], "GPU rows")
    }
}

enum Check {
    nonisolated(unsafe) private static var failures = 0
    nonisolated(unsafe) private static var count = 0

    static func equal<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
        report(actual == expected, message, "expected \(expected), got \(actual)")
    }

    static func near(_ actual: Double?, _ expected: Double, _ message: String) {
        report(actual.map { abs($0 - expected) < 0.001 } ?? false, message, "expected \(expected), got \(String(describing: actual))")
    }

    private static func report(_ passed: Bool, _ message: String, _ details: String) {
        count += 1
        if !passed { failures += 1 }
        print(passed ? "ok    \(message)" : "FAIL  \(message): \(details)")
    }

    static func finish() -> Never {
        print(failures == 0 ? "All \(count) checks passed" : "\(failures) of \(count) checks failed")
        exit(failures == 0 ? 0 : 1)
    }
}
