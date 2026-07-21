import Foundation

@MainActor
final class TelemetryViewModel: ObservableObject {
    @Published private(set) var reading = TelemetryReading.empty
    @Published private(set) var helperStatus: GPUHelperRegistrationStatus = .notRegistered
    @Published private(set) var helperError: String?
    @Published private(set) var expandedField: TelemetryField?
    @Published private(set) var topProcesses: [TopProcess] = []
    @Published private(set) var breakdownMessage: String?
    /// Set when macOS reports the helper as enabled but it stops answering XPC —
    /// typically a registration left pointing at an older copy of the app.
    @Published private(set) var helperUnresponsive = false

    private var consecutiveGPUFailures = 0
    private static let failuresBeforeUnresponsive = 3

    var isRunningFromUnstableLocation: Bool {
        gpuClient.isRunningFromUnstableLocation()
    }

    private let sampler = SystemTelemetrySampler()
    private let gpuClient = GPUHelperClient()
    private var samplingTask: Task<Void, Never>?

    /// Last successful GPU sample, kept so one dropped XPC round-trip doesn't
    /// flash "--%" in the menu bar. Values older than the grace window go stale.
    private var lastGPUSample: (date: Date, value: Double)?
    private static let gpuGraceWindow: TimeInterval = 8

    /// Per-process GPU needs two readings to produce a rate, so a snapshot is
    /// taken every cycle and the breakdown reads the most recent delta.
    private var previousGPUSnapshot: GPUProcessSampler.Snapshot?
    private var latestGPUProcesses: [GPUProcessUsage] = []
    private var hasGPUProcessBaseline = false

    init(initialRefreshInterval: Double = 2) {
        start(refreshInterval: initialRefreshInterval)
    }

    deinit {
        samplingTask?.cancel()
    }

    func start(refreshInterval: Double) {
        samplingTask?.cancel()
        refreshHelperStatus()

        samplingTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.sampleOnce()

                let milliseconds = max(250, Int(refreshInterval * 1_000))
                try? await Task.sleep(for: .milliseconds(milliseconds))
            }
        }
    }

    func refreshHelperStatus() {
        helperStatus = gpuClient.registrationStatus()
    }

    func enableGPUHelper() async {
        do {
            helperStatus = try gpuClient.registerHelper()
            helperError = nil
            helperUnresponsive = false
            consecutiveGPUFailures = 0
            if helperStatus == .requiresApproval {
                helperError = "Approve VitalsBar in Login Items & Extensions, then click Enable again."
                gpuClient.openApprovalSettings()
            }
        } catch {
            helperError = GPUHelperClient.explain(error)
            refreshHelperStatus()
        }
    }

    func removeGPUHelper() async {
        do {
            helperStatus = try gpuClient.removeRegistration()
            helperError = nil
            helperUnresponsive = false
        } catch {
            helperError = GPUHelperClient.explain(error)
            refreshHelperStatus()
        }
    }

    /// Unregisters and re-registers the helper. Fixes the case where macOS still
    /// holds a registration for an older copy of the app at a different path.
    func repairGPUHelper() async {
        do {
            helperStatus = try gpuClient.repairRegistration()
            helperUnresponsive = false
            consecutiveGPUFailures = 0
            helperError = helperStatus == .requiresApproval
                ? "Approve VitalsBar in Login Items & Extensions to finish."
                : nil
            if helperStatus == .requiresApproval {
                gpuClient.openApprovalSettings()
            }
        } catch {
            helperError = GPUHelperClient.explain(error)
            refreshHelperStatus()
        }
    }

    func openGPUHelperApprovalSettings() {
        gpuClient.openApprovalSettings()
    }

    func toggleBreakdown(for field: TelemetryField) {
        if expandedField == field {
            expandedField = nil
            topProcesses = []
            breakdownMessage = nil
            return
        }

        expandedField = field
        topProcesses = []
        breakdownMessage = "Loading…"
        Task { await refreshBreakdown() }
    }

    private func refreshBreakdown() async {
        guard let field = expandedField else { return }

        switch field {
        case .cpu:
            let processes = await ProcessSampler.topCPU()
            applyBreakdown(processes, for: .cpu, emptyMessage: "No process data available")
        case .memory:
            let processes = await ProcessSampler.topMemory()
            applyBreakdown(processes, for: .memory, emptyMessage: "No process data available")
        case .gpu:
            guard hasGPUProcessBaseline else {
                topProcesses = []
                breakdownMessage = "Measuring GPU usage…"
                return
            }

            let usage = latestGPUProcesses
            let peak = usage.first?.percent ?? 0
            let processes = usage.map { process in
                ProcessSampler.makeProcess(
                    rawName: process.name,
                    pid: process.pid > 0 ? pid_t(process.pid) : nil,
                    detail: String(format: "%.1f%%", process.percent),
                    fraction: peak > 0 ? process.percent / peak : 0
                )
            }
            applyBreakdown(processes, for: .gpu, emptyMessage: "Nothing is using the GPU right now")
        }
    }

    private func applyBreakdown(_ processes: [TopProcess], for field: TelemetryField, emptyMessage: String) {
        guard expandedField == field else { return }
        topProcesses = processes
        breakdownMessage = processes.isEmpty ? emptyMessage : nil
    }

    private func sampleOnce() async {
        let cpu = sampler.sampleCPUPercent()
        let memory = sampler.sampleMemoryPercent()
        let status = gpuClient.registrationStatus()

        // Prefer the unprivileged IORegistry reading; it always works and needs
        // no approval. Fall back to the helper only if the registry is silent.
        var gpuSample = GPUUtilizationSampler.sample()
        if gpuSample == nil, status == .enabled {
            gpuSample = await gpuClient.sampleGPUPercent()
        }

        if let snapshot = GPUProcessSampler.snapshot() {
            if let previous = previousGPUSnapshot {
                latestGPUProcesses = GPUProcessSampler.usage(from: previous, to: snapshot, limit: 5)
                hasGPUProcessBaseline = true
            }
            previousGPUSnapshot = snapshot
        }

        let now = Date()
        if let gpuSample {
            lastGPUSample = (now, gpuSample)
            consecutiveGPUFailures = 0
            helperUnresponsive = false
        } else if status != .enabled {
            lastGPUSample = nil
            consecutiveGPUFailures = 0
            helperUnresponsive = false
        } else {
            consecutiveGPUFailures += 1
            if consecutiveGPUFailures >= Self.failuresBeforeUnresponsive {
                helperUnresponsive = true
            }
        }

        let gpu: Double?
        if let gpuSample {
            gpu = gpuSample
        } else if let last = lastGPUSample, now.timeIntervalSince(last.date) < Self.gpuGraceWindow {
            gpu = last.value
        } else {
            gpu = nil
        }

        var stale = Set<TelemetryField>()
        if cpu == nil { stale.insert(.cpu) }
        if gpu == nil { stale.insert(.gpu) }
        if memory == nil { stale.insert(.memory) }

        reading = TelemetryReading(
            cpuPercent: cpu ?? reading.cpuPercent,
            gpuPercent: gpu,
            memoryPercent: memory ?? reading.memoryPercent,
            sampledAt: Date(),
            staleFields: stale
        )
        helperStatus = status

        if expandedField != nil {
            await refreshBreakdown()
        }
    }
}
