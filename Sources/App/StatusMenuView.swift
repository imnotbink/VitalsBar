import AppKit
import SwiftUI

struct StatusMenuView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var viewModel: TelemetryViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            VStack(spacing: 10) {
                metricSection(
                    .cpu,
                    title: "CPU",
                    symbol: "cpu.fill",
                    tint: .blue,
                    value: viewModel.reading.cpuPercent
                )
                metricSection(
                    .gpu,
                    title: "GPU",
                    symbol: "rectangle.3.group.fill",
                    tint: .purple,
                    value: viewModel.reading.gpuPercent
                )
                metricSection(
                    .memory,
                    title: "Memory",
                    symbol: "memorychip.fill",
                    tint: .teal,
                    value: viewModel.reading.memoryPercent
                )
            }
            .padding(12)
            .background(cardBackground)
            .animation(.easeOut(duration: 0.2), value: viewModel.expandedField)
            .animation(.easeOut(duration: 0.2), value: viewModel.topProcesses)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Refresh", systemImage: "arrow.triangle.2.circlepath")
                        .font(.callout)
                        .labelStyle(.titleAndIcon)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { settings.refreshInterval },
                        set: { settings.setRefreshInterval($0) }
                    )) {
                        Text("1s").tag(1.0)
                        Text("2s").tag(2.0)
                        Text("5s").tag(5.0)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 120)
                }

                Divider()

                Toggle(isOn: Binding(
                    get: { settings.launchAtLoginEnabled },
                    set: { settings.setLaunchAtLogin($0) }
                )) {
                    Label("Start at Login", systemImage: "power")
                        .font(.callout)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(12)
            .background(cardBackground)

            gpuHelperSection

            HStack {
                FooterButton(title: "Refresh Now", symbol: "arrow.clockwise") {
                    viewModel.start(refreshInterval: settings.refreshInterval)
                }
                Spacer()
                FooterButton(title: "Quit", symbol: "xmark.circle.fill") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q")
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 300)
        .onAppear {
            settings.refreshLaunchAtLoginStatus()
            viewModel.refreshHelperStatus()
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            HStack(spacing: 6) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .foregroundStyle(.tint)
                Text("VitalsBar")
                    .font(.system(.headline, design: .rounded))
            }
            Spacer()
            Text(viewModel.reading.sampledAt, style: .time)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 2)
    }

    @ViewBuilder
    private var gpuHelperSection: some View {
        if viewModel.helperStatus == .enabled && !viewModel.helperUnresponsive {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .imageScale(.small)
                Text("Per-app GPU helper active")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 4)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Per-App GPU", systemImage: "bolt.shield")
                        .font(.callout)
                    Spacer()
                    Text(viewModel.helperUnresponsive ? "Not responding" : viewModel.helperStatus.displayText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text("Optional. The GPU percentage works without this — the helper only adds the top-5 per-app breakdown.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if viewModel.isRunningFromUnstableLocation {
                    Text("Move VitalsBar to your Applications folder first — the GPU helper can't run from here.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if viewModel.helperUnresponsive {
                    Text("macOS says the helper is enabled but it isn't answering. Repair re-registers it from this copy of the app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let helperError = viewModel.helperError {
                    Text(helperError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    if viewModel.helperUnresponsive || viewModel.helperStatus == .requiresApproval {
                        Button("Repair Helper") {
                            Task { await viewModel.repairGPUHelper() }
                        }
                        .controlSize(.small)
                    } else {
                        Button("Enable GPU Helper") {
                            Task { await viewModel.enableGPUHelper() }
                        }
                        .controlSize(.small)
                    }

                    Button("Open Settings…") {
                        viewModel.openGPUHelperApprovalSettings()
                    }
                    .controlSize(.small)
                }
            }
            .padding(12)
            .background(cardBackground)
        }
    }

    @ViewBuilder
    private func metricSection(_ field: TelemetryField, title: String, symbol: String, tint: Color, value: Double?) -> some View {
        let isExpanded = viewModel.expandedField == field

        Button {
            viewModel.toggleBreakdown(for: field)
        } label: {
            MetricRow(
                title: title,
                symbol: symbol,
                tint: tint,
                value: value,
                isStale: viewModel.reading.staleFields.contains(field),
                isExpanded: isExpanded
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        if isExpanded {
            BreakdownList(
                header: "Top 5 apps using \(title)",
                processes: viewModel.topProcesses,
                message: viewModel.breakdownMessage,
                tint: tint
            )
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(.quaternary.opacity(0.5))
    }
}

private struct MetricRow: View {
    var title: String
    var symbol: String
    var tint: Color
    var value: Double?
    var isStale: Bool
    var isExpanded: Bool

    private var fraction: Double {
        guard let value, !isStale else { return 0 }
        return max(0, min(1, value / 100))
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isStale ? AnyShapeStyle(.gray.opacity(0.5)) : AnyShapeStyle(tint.gradient))
                )

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.system(.callout, design: .rounded).weight(.medium))
                    Spacer()
                    Text(isStale ? "--" : PercentFormatter.detailText(value))
                        .font(.system(.callout, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(isStale ? AnyShapeStyle(.tertiary) : AnyShapeStyle(barColor))
                        .contentTransition(.numericText())
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .animation(.easeOut(duration: 0.15), value: isExpanded)
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.quaternary)
                        Capsule()
                            .fill(barColor.gradient)
                            .frame(width: max(4, proxy.size.width * fraction))
                            .opacity(isStale ? 0 : 1)
                    }
                }
                .frame(height: 5)
                .animation(.easeOut(duration: 0.35), value: fraction)
            }
        }
    }

    private var barColor: Color {
        if fraction > 0.85 { return .red }
        if fraction > 0.65 { return .orange }
        return tint
    }
}

private struct BreakdownList: View {
    var header: String
    var processes: [TopProcess]
    var message: String?
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(header)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
                .textCase(.uppercase)

            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(processes) { process in
                HStack(spacing: 8) {
                    if let icon = process.icon {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(tint.opacity(0.8))
                            .frame(width: 16, height: 16)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(process.name)
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let caption = process.caption {
                            Text(caption)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    Text(process.detail)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.leading, 34)
        .padding(.trailing, 2)
        .transition(.opacity)
    }
}

private struct FooterButton: View {
    var title: String
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.callout)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
    }
}
