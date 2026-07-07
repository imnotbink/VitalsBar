import Foundation

@MainActor
final class TelemetryViewModel: ObservableObject {
    @Published private(set) var reading = TelemetryReading.empty
    @Published private(set) var helperStatus: GPUHelperRegistrationStatus = .notRegistered
    @Published private(set) var helperError: String?
    @Published private(set) var expandedField: TelemetryField?
    @Published private(set) var topProcesses: [TopProcess] = []
    @Published private(set) var breakdownMessage: String?

    private let sampler = SystemTelemetrySampler()
    private let gpuClient = GPUHelperClient()
    private var samplingTask: Task<Void, Never>?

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
            if helperStatus == .requiresApproval {
                gpuClient.openApprovalSettings()
            }
        } catch {
            helperError = error.localizedDescription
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
            guard helperStatus == .enabled else {
                if expandedField == .gpu {
                    topProcesses = []
                    breakdownMessage = "Enable the GPU helper to see per-app GPU usage"
                }
                return
            }

            let usage = await gpuClient.sampleTopGPUProcesses()
            guard expandedField == .gpu else { return }

            if let usage {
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
            } else {
                topProcesses = []
                breakdownMessage = "GPU breakdown unavailable — the helper may need to restart"
            }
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
        let gpu = status == .enabled ? await gpuClient.sampleGPUPercent() : nil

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
