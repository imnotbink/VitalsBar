import Foundation

/// One metric, ready to be drawn.
struct MetricDisplay: Equatable, Identifiable {
    enum State: Equatable {
        case measuring, unavailable
        case percent(Int)
    }

    var metric: Metric
    var state: State = .measuring
    var detail = "Measuring…"
    var severity = Severity.normal
    var history = History()

    var id: Metric { metric }

    var percent: Int? {
        if case .percent(let value) = state { return value }
        return nil
    }
}

/// Holds what the menu bar and the popover show. Only publishes real changes.
@MainActor
final class Monitor: ObservableObject {
    @Published private(set) var metrics = Metric.allCases.map { MetricDisplay(metric: $0) }
    @Published private(set) var apps: AppUsage?
    @Published private(set) var expanded: Metric?

    /// Called after each reading, for the menu bar label.
    var onReading: () -> Void = {}

    private lazy var engine = SamplingEngine(interval: initialInterval) { [weak self] in self?.receive($0) }
    private let initialInterval: Double
    private var alarms: [Metric: LoadAlarm] = [.cpu: LoadAlarm(), .gpu: LoadAlarm()]
    private var isOpen = false

    init(interval: Double) {
        initialInterval = interval
    }

    func start() { engine.start() }
    func setInterval(_ seconds: Double) { engine.setInterval(seconds) }
    func pause(_ reason: SamplingEngine.PauseReason) { engine.pause(reason) }
    func resume(_ reason: SamplingEngine.PauseReason) { engine.resume(reason) }

    func popoverDidOpen() {
        isOpen = true
        apps = nil // what was true last time isn't now
        engine.setWantsApps(true)
        engine.setWantsSystemMemory(expanded == .memory)
    }

    func popoverDidClose() {
        isOpen = false
        engine.setWantsApps(false)
        engine.setWantsSystemMemory(false)
        apps = nil
    }

    func toggle(_ metric: Metric) {
        expanded = expanded == metric ? nil : metric
        engine.setWantsSystemMemory(isOpen && expanded == .memory)
    }

    private func receive(_ output: SamplingEngine.Output) {
        if isOpen, let latest = output.apps, latest != apps { apps = latest }

        let reading = output.reading
        let updated = metrics.map { previous -> MetricDisplay in
            var display = previous
            let percent = reading.percent(of: previous.metric)
            let whole = percent.map(Format.whole)
            if let percent { display.history.append(percent) }

            switch previous.metric {
            case .cpu:
                display.state = Self.state(reading.cpu, whole)
                display.detail = DetailText.cpu(reading.cpu)
            case .gpu:
                display.state = Self.state(reading.gpu, whole)
                display.detail = DetailText.gpu(reading.gpu, rows: apps?.gpu)
            case .memory:
                display.state = Self.state(reading.memory, whole)
                display.detail = DetailText.memory(reading.memory)
            }
            display.severity = previous.metric == .memory
                ? reading.memory.value?.pressure.severity ?? .normal
                : alarms[previous.metric]?.update(percent: whole) ?? .normal
            return display
        }
        if updated != metrics { metrics = updated }
        onReading()
    }

    private static func state<Value>(_ sample: Sampled<Value>, _ percent: Int?) -> MetricDisplay.State {
        switch sample {
        case .measuring: return .measuring
        case .unavailable: return .unavailable
        case .value: return percent.map(MetricDisplay.State.percent) ?? .unavailable
        }
    }
}
