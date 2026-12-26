import CoreGraphics
import Foundation

/// Takes all measurements on one background queue and hands finished values to
/// the main actor. All mutable state is confined to `queue`.
final class SamplingEngine: @unchecked Sendable {
    struct Output: Sendable {
        var reading: Reading
        /// Only present while the popover is open.
        var apps: AppUsage?
        /// Whether `apps` includes the memory of other users' processes.
        var hasSystemMemory = false
    }

    enum PauseReason: Hashable, Sendable {
        case systemSleep, displaySleep, otherUserActive
    }

    private let queue = DispatchQueue(label: "com.imnotbink.VitalsBar.sampling", qos: .utility)
    private let deliver: @MainActor @Sendable (Output) -> Void

    private var timer: DispatchSourceTimer?
    private var interval: Double
    private var pauseReasons: Set<PauseReason> = []

    /// A window shorter than this has too few 10 ms scheduler ticks to mean anything.
    private static let shortestWindow = 0.4
    private static let rowLimit = 5

    private var cpuBaseline: (ticks: UInt64, counters: CPUTicks)?
    private var gpuBaseline: SystemProbes.GPUSnapshot?
    private var gpuHeadline = GPUHeadline()
    private var last = Reading()

    private var wantsApps = false
    private var wantsSystemMemory = false
    private var processBaseline: ProcessSnapshot?
    private var systemMemory: (ticks: UInt64, bytes: [Int32: UInt64])?
    private var isReadingSystemMemory = false
    private let table = ProcessTable()
    private let facts = BundleFactsCache()
    private static let systemMemoryLifetime = 30.0

    init(interval: Double, deliver: @escaping @MainActor @Sendable (Output) -> Void) {
        self.interval = interval
        self.deliver = deliver
    }

    // MARK: Control (any thread)

    func start() {
        queue.async { [self] in restart() }
    }

    func setInterval(_ seconds: Double) {
        queue.async { [self] in
            guard interval != seconds else { return }
            interval = seconds
            if pauseReasons.isEmpty { schedule(first: min(1, seconds)) }
        }
    }

    /// Per-app lists are only measured while someone is looking at them.
    func setWantsApps(_ wanted: Bool) {
        queue.async { [self] in
            guard wantsApps != wanted else { return }
            wantsApps = wanted
            if wanted {
                let wasPaused = !pauseReasons.isEmpty
                pauseReasons = [] // someone is here, whatever macOS told us last
                if wasPaused { takeBaselines() }
                processBaseline = table.snapshot()
                schedule(first: 1)
            } else {
                processBaseline = nil
                systemMemory = nil
                table.reset()
                if pauseReasons.isEmpty { schedule(first: interval) }
            }
        }
    }

    func setWantsSystemMemory(_ wanted: Bool) {
        queue.async { [self] in
            wantsSystemMemory = wanted
            if wanted { refreshSystemMemoryIfNeeded() }
        }
    }

    func pause(_ reason: PauseReason) {
        queue.async { [self] in
            guard pauseReasons.insert(reason).inserted, pauseReasons.count == 1 else { return }
            scheduleWakeCheck()
        }
    }

    func resume(_ reason: PauseReason) {
        queue.async { [self] in
            guard pauseReasons.remove(reason) != nil, pauseReasons.isEmpty else { return }
            restart()
        }
    }

    // MARK: Timer

    private func restart() {
        takeBaselines()
        processBaseline = wantsApps ? table.snapshot() : nil
        schedule(first: 0.6)
    }

    private func takeBaselines() {
        cpuBaseline = SystemProbes.cpuTicks().map { (mach_absolute_time(), $0) }
        gpuBaseline = SystemProbes.gpu()
        gpuHeadline = GPUHeadline()
    }

    private func schedule(first: Double) {
        // Closed, the exact moment doesn't matter, so let macOS batch the wakeup.
        let leeway = wantsApps ? 0.05 : interval * 0.1
        setTimer(first: first, every: interval, leeway: leeway) { $0.tick() }
    }

    /// While paused, check now and then that the pause is still true, so a
    /// missed wake notification can't freeze the numbers for good.
    private func scheduleWakeCheck() {
        setTimer(first: 30, every: 30, leeway: 10) { engine in
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            let isOnScreen = session?[kCGSessionOnConsoleKey as String] as? Bool ?? true
            guard CGDisplayIsAsleep(CGMainDisplayID()) == 0, isOnScreen else { return }
            engine.pauseReasons = []
            engine.restart()
        }
    }

    private func setTimer(first: Double, every: Double, leeway: Double, _ body: @escaping (SamplingEngine) -> Void) {
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + first, repeating: every, leeway: .milliseconds(Int(leeway * 1000)))
        timer.setEventHandler { [weak self] in
            if let self { body(self) }
        }
        self.timer = timer
        timer.resume()
    }

    // MARK: Sampling

    private func tick() {
        last.cpu = sampleCPU()
        last.memory = SystemProbes.memory().map(Sampled.value) ?? .unavailable
        let gpu = sampleGPU()
        if let gpu { last.gpu = gpu.sample }

        var apps: AppUsage?
        if wantsApps { apps = sampleApps(gpu: gpu) }

        let output = Output(reading: last, apps: apps, hasSystemMemory: systemMemory?.bytes.isEmpty == false)
        Task { @MainActor [deliver] in deliver(output) }
    }

    private func seconds(from start: UInt64, to end: UInt64) -> Double {
        end > start ? Double(end - start) * SystemProbes.nanosecondsPerTick / 1e9 : 0
    }

    private func sampleCPU() -> Sampled<CPUReading> {
        let now = mach_absolute_time()
        guard let counters = SystemProbes.cpuTicks() else { return .unavailable }
        guard let baseline = cpuBaseline else {
            cpuBaseline = (now, counters)
            return .measuring
        }
        guard seconds(from: baseline.ticks, to: now) >= Self.shortestWindow else { return last.cpu }
        cpuBaseline = (now, counters)
        return CPUTicks.usage(from: baseline.counters, to: counters).map(Sampled.value) ?? last.cpu
    }

    private struct GPUSample {
        var sample: Sampled<Double>
        var percentByProcess: [Int32: Double]?
        var names: [Int32: String] = [:]
        var unattributed = 0.0
    }

    /// nil when too little time has passed to measure again.
    private func sampleGPU() -> GPUSample? {
        guard let snapshot = SystemProbes.gpu() else {
            gpuBaseline = nil
            return GPUSample(sample: .unavailable)
        }
        guard let baseline = gpuBaseline else {
            gpuBaseline = snapshot
            return GPUSample(sample: .measuring)
        }
        let elapsed = seconds(from: baseline.ticks, to: snapshot.ticks)
        guard elapsed >= Self.shortestWindow else { return nil }
        gpuBaseline = snapshot

        // Older drivers may not break GPU time down by process at all.
        let byProcess = snapshot.clients.isEmpty ? nil : GPUMath.percentByProcess(
            from: baseline.clients, to: snapshot.clients, elapsedNanoseconds: elapsed * 1e9
        )
        guard let headline = gpuHeadline.update(
            attributed: byProcess?.values.reduce(0, +), device: snapshot.deviceUtilization
        ) else { return GPUSample(sample: .unavailable) }

        return GPUSample(
            sample: .value(headline.percent),
            percentByProcess: byProcess,
            names: Dictionary(snapshot.clients.values.map { ($0.pid, $0.name) }, uniquingKeysWith: { first, _ in first }),
            unattributed: headline.unattributed
        )
    }

    private func sampleApps(gpu: GPUSample?) -> AppUsage? {
        guard let baseline = processBaseline else {
            processBaseline = table.snapshot()
            return nil
        }
        let snapshot = table.snapshot()
        guard seconds(from: baseline.ticks, to: snapshot.ticks) >= Self.shortestWindow else { return nil }
        processBaseline = snapshot
        if wantsSystemMemory { refreshSystemMemoryIfNeeded() }

        let facts: (String) -> BundleFacts = { [facts] in facts($0) }
        let owners = ProcessGrouping.owners(of: snapshot.processes, facts: facts)
        let cpu = UsageAttribution.cpu(
            from: baseline, to: snapshot, owners: owners,
            cores: ProcessInfo.processInfo.activeProcessorCount, headline: last.cpu.value?.total, facts: facts
        )
        let memory = UsageAttribution.memory(in: snapshot, owners: owners, systemMemory: systemMemory?.bytes ?? [:])
        let gpuUsage = gpu?.percentByProcess.map {
            UsageAttribution.gpu(
                percentByProcess: $0, names: gpu?.names ?? [:], unattributed: gpu?.unattributed ?? 0,
                processes: snapshot.processes, owners: owners
            )
        }
        return AppUsage(
            cpu: cpu.rows(limit: Self.rowLimit, minimum: 0.05, facts: facts),
            gpu: gpuUsage?.rows(limit: Self.rowLimit, minimum: 0.05, facts: facts),
            memory: memory.rows(limit: Self.rowLimit, minimum: 1_048_576, facts: facts)
        )
    }

    private func refreshSystemMemoryIfNeeded() {
        if let systemMemory, seconds(from: systemMemory.ticks, to: mach_absolute_time()) < Self.systemMemoryLifetime { return }
        guard wantsApps, !isReadingSystemMemory else { return }
        isReadingSystemMemory = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let bytes = SystemMemoryProbe.run()
            self?.queue.async { [weak self] in
                guard let self else { return }
                isReadingSystemMemory = false
                guard wantsApps else { return }
                // After a failure keep the last good values and wait as usual.
                let known = systemMemory?.bytes ?? [:]
                systemMemory = (mach_absolute_time(), bytes ?? known)
                // The list on screen is missing these; don't wait for the next tick.
                if known.isEmpty, bytes != nil, pauseReasons.isEmpty { schedule(first: 0.5) }
            }
        }
    }
}
