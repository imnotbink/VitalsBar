import SwiftUI

struct PopoverView: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var settings: AppSettings
    @ObservedObject var icons: IconStore
    var actions: PopoverActions
    var reportHeight: (CGFloat) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 2) {
            ForEach(monitor.metrics) { display in
                let isExpanded = monitor.expanded == display.metric
                MetricRow(display: display, isExpanded: isExpanded) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { monitor.toggle(display.metric) }
                }
                if isExpanded {
                    UsageList(
                        metric: display.metric,
                        rows: monitor.apps?.rows(for: display.metric) ?? [],
                        message: listMessage(for: display),
                        icons: icons
                    )
                    .transition(.opacity)
                }
            }
            NoticeView(settings: settings, actions: actions)
            Divider().padding(.horizontal, 8).padding(.top, 4)
            FooterView(settings: settings, actions: actions)
        }
        .padding(6)
        .frame(width: StatusItemController.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(backing)
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { reportHeight(proxy.size.height) }
                .onChange(of: proxy.size.height) { reportHeight($0) }
        })
    }

    /// Bare glass over a bright window makes the grey text unreadable.
    @ViewBuilder private var backing: some View {
        if #available(macOS 26.0, *) {
            RoundedRectangle(cornerRadius: PopoverPanel.glassCornerRadius, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.75))
        }
    }

    private func listMessage(for display: MetricDisplay) -> String? {
        guard let apps = monitor.apps else { return "Measuring…" }
        guard let rows = apps.rows(for: display.metric) else {
            return display.state == .measuring ? "Measuring…" : "This Mac doesn't report GPU use per app"
        }
        guard rows.isEmpty else { return nil }
        return display.metric == .gpu ? "Nothing is using the GPU" : "Nothing to show"
    }
}

struct PopoverActions {
    var openLoginSettings: () -> Void
    var openActivityMonitor: () -> Void
    var openWebsite: () -> Void
    var openApplicationsFolder: () -> Void
    var quit: () -> Void
}

// MARK: Metric row

private struct MetricRow: View {
    var display: MetricDisplay
    var isExpanded: Bool
    var toggle: () -> Void

    @State private var isHovering = false

    private var isAvailable: Bool { display.state != .unavailable }
    private var tint: Color {
        switch display.severity {
        case .normal: return display.metric.tint
        case .elevated: return .elevated
        case .critical: return .critical
        }
    }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(display.metric.title).font(.system(size: 13, weight: .semibold))
                        if display.severity != .normal {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(tint)
                        }
                    }
                    Text(display.detail)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(Color.quiet)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Sparkline(values: display.history.values, color: tint)

                Text(display.percent.map { "\($0)%" } ?? "–")
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(display.severity == .normal ? Color.primary : tint)
                    .frame(width: 46, alignment: .trailing)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.quiet)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .opacity(isAvailable ? 1 : 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(isHovering && isAvailable ? 0.07 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(display.metric.title)
        .accessibilityValue(spokenValue)
        .accessibilityHint(isAvailable ? (isExpanded ? "Hides the list" : "Shows what is using the most") : "")
        .accessibilityAction(.default, toggle)
    }

    private var spokenValue: String {
        guard let percent = display.percent else { return display.detail }
        let warning = display.severity == .normal ? "" : "high, "
        return "\(percent) percent, \(warning)\(display.detail), \(isExpanded ? "expanded" : "collapsed")"
    }
}

private struct Sparkline: View {
    var values: [Double]
    var color: Color

    var body: some View {
        Canvas { context, size in
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: size.height - 0.5))
            baseline.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            context.stroke(baseline, with: .color(.primary.opacity(0.12)), lineWidth: 1)
            guard values.count > 1 else { return }

            // Always 0 to 100, so the same height means the same load.
            let step = size.width / CGFloat(History.capacity - 1)
            let start = size.width - step * CGFloat(values.count - 1)
            var line = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: start + step * CGFloat(index), y: 1 + (size.height - 2) * (1 - value / 100))
                if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: start, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .color(color.opacity(0.15)))
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 52, height: 22)
        .accessibilityHidden(true)
    }
}

// MARK: Usage list

private struct UsageList: View {
    var metric: Metric
    var rows: [UsageRow]
    var message: String?
    @ObservedObject var icons: IconStore

    private static let rowHeight: CGFloat = 30
    private static let slots = 5

    var body: some View {
        ZStack {
            if let message {
                Text(message).font(.system(size: 11)).foregroundStyle(Color.quiet)
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        UsageRowView(
                            row: row, metric: metric,
                            icon: row.iconPath.flatMap { icons.icon(for: $0) }, hasIcon: row.iconPath != nil
                        )
                        .frame(height: Self.rowHeight)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        // Room for five rows is always reserved, so a refresh can't move the
        // row under the pointer.
        .frame(maxWidth: .infinity)
        .frame(height: Self.rowHeight * CGFloat(Self.slots))
        .padding(.leading, 8)
        .padding(.trailing, 23)
        .padding(.bottom, 4)
    }
}

private struct UsageRowView: View {
    var row: UsageRow
    var metric: Metric
    var icon: CGImage?
    var hasIcon: Bool

    @State private var isHovering = false

    private var amount: String { Format.amount(row, metric: metric) }

    /// Activity Monitor counts one full core as 100%, so offer that number too.
    private var note: String? {
        guard isHovering, metric == .cpu else { return row.note }
        return "\(Format.fine(row.amount * Double(ProcessInfo.processInfo.activeProcessorCount))) of one core"
    }

    var body: some View {
        HStack(spacing: 7) {
            Group {
                if let icon {
                    Image(decorative: icon, scale: 2).resizable()
                } else if !hasIcon {
                    Image(systemName: "gearshape").font(.system(size: 11)).foregroundStyle(Color.quiet)
                } else {
                    Color.clear
                }
            }
            .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 0) {
                Text(row.title).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                if let note {
                    Text(note).font(.system(size: 10)).foregroundStyle(Color.quiet).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule().fill(metric.tint).frame(width: max(3, 40 * min(1, max(0, row.fraction))))
            }
            .frame(width: 40, height: 4)

            Text(amount)
                .font(.system(size: 11))
                .monospacedDigit()
                .frame(width: 46, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .help([row.title, row.note].compactMap { $0 }.joined(separator: ": "))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel([row.title, amount, row.note].compactMap { $0 }.joined(separator: ", "))
    }
}

// MARK: Notices and footer

private struct NoticeView: View {
    @ObservedObject var settings: AppSettings
    var actions: PopoverActions

    var body: some View {
        if !AppLocation.isInstalled {
            notice("Drag VitalsBar into Applications, then open it from there.") {
                Button("Applications", action: actions.openApplicationsFolder)
            }
        } else if let error = settings.loginError {
            notice(error) { Button("OK") { settings.dismissLoginError() } }
        } else if settings.isLoginBlocked {
            notice("Open at Login is switched off in System Settings.") {
                Button("Leave Off") { settings.declineOpenAtLogin() }
                Button("Settings…", action: actions.openLoginSettings)
            }
        } else if settings.shouldOfferLogin {
            notice("Open VitalsBar when you log in?") {
                Button("No") { settings.declineOpenAtLogin() }
                Button("Yes") { settings.setOpenAtLogin(true) }
            }
        }
    }

    private func notice(_ text: String, @ViewBuilder buttons: () -> some View) -> some View {
        HStack(spacing: 6) {
            Text(text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            buttons()
        }
        .controlSize(.small)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
        .padding(.top, 4)
    }
}

private struct FooterView: View {
    @ObservedObject var settings: AppSettings
    var actions: PopoverActions

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        HStack {
            Text("VitalsBar \(Self.version)").font(.system(size: 11)).foregroundStyle(Color.quiet)
            Spacer()
            Menu {
                Picker("Refresh", selection: Binding(
                    get: { settings.refreshInterval }, set: { settings.setRefreshInterval($0) }
                )) {
                    Text("Every Second").tag(1.0)
                    Text("Every 2 Seconds").tag(2.0)
                    Text("Every 5 Seconds").tag(5.0)
                }
                .pickerStyle(.inline)

                Section("Show in Menu Bar") {
                    ForEach(Metric.allCases) { metric in
                        Toggle(metric.title, isOn: Binding(
                            get: { settings.visibleMetrics.contains(metric) },
                            set: { settings.setMetric(metric, visible: $0) }
                        ))
                        .disabled(settings.visibleMetrics == [metric])
                    }
                }

                Section {
                    Toggle("Open at Login", isOn: Binding(
                        get: { settings.opensAtLogin }, set: { settings.setOpenAtLogin($0) }
                    ))
                    .disabled(!AppLocation.isInstalled)
                }
                Section {
                    Button("Open Activity Monitor", action: actions.openActivityMonitor)
                    Button("VitalsBar on GitHub", action: actions.openWebsite)
                }
                Section {
                    Button("Quit VitalsBar", action: actions.quit).keyboardShortcut("q")
                }
            } label: {
                Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly).font(.system(size: 12))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
    }
}

// MARK: Colours

extension Color {
    fileprivate init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1
            )
        })
    }

    /// The system's secondary colour is too faint at these sizes.
    fileprivate static let quiet = Color.primary.opacity(0.65)
    fileprivate static let critical = Color(light: 0xC4281F, dark: 0xFF7A70)
    fileprivate static let elevated = Color(light: 0x9A5B00, dark: 0xFFB340)
}

extension Metric {
    fileprivate var tint: Color {
        switch self {
        case .cpu: return Color(light: 0x0A66D6, dark: 0x5AA9FF)
        case .gpu: return Color(light: 0x8A3FD1, dark: 0xC48BFF)
        case .memory: return Color(light: 0x0B7A75, dark: 0x3CCFC4)
        }
    }
}
