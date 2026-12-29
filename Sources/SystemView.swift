import SwiftUI

/// Second compact column: one row per computer, with CPU, memory, temperature and free space lined up between them.
struct MachinesColumn: View {
    @ObservedObject var system: SystemStore
    @ObservedObject var remote: RemoteStore
    let disk: DiskState
    let metrics: CompactMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.rowSpacing) {
            MachineRow(symbol: MachineSymbol.mac, name: "This Mac", snapshot: system.snapshot, disk: disk, metrics: metrics)
            if let machine = remote.machine {
                MachineRow(
                    symbol: MachineSymbol.remote, name: machine.name, snapshot: remote.state.snapshot,
                    disk: remote.diskState,
                    isOffline: remote.state.isOffline, metrics: metrics
                )
            }
        }
        .frame(height: Layout.rowHeight * 2 + Layout.rowSpacing)
    }
}

enum MachineSymbol {
    static let mac = "laptopcomputer"
    static let remote = "server.rack"
}

struct MachineRow: View {
    let symbol: String
    let name: String
    let snapshot: SystemSnapshot
    let disk: DiskState
    var isOffline = false
    let metrics: CompactMetrics

    var body: some View {
        HStack(spacing: metrics.metricGap) {
            Image(systemName: symbol)
                .font(.system(size: Layout.iconSize, weight: .medium))
                .foregroundStyle(isOffline ? Palette.resetText : Palette.disk)
                .frame(width: Layout.machineIconWidth)
            if isOffline {
                Text("Offline")
                    .font(.system(size: Layout.percentFontSize))
                    .foregroundStyle(Palette.systemLabel)
                    .lineLimit(1)
                    .frame(width: metrics.metricsWidth, alignment: .leading)
            } else {
                cells
            }
        }
        .frame(height: Layout.rowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(isOffline ? "Offline" : spokenValue)
    }

    @ViewBuilder private var cells: some View {
        MetricCell(
            symbol: "cpu", text: snapshot.cpuPercent.map(Format.percent), fraction: snapshot.cpuPercent.map { $0 / 100 },
            level: snapshot.cpuPercent.map(LoadLevel.init(percent:)), valueWidth: Layout.percentWidth, metrics: metrics
        )
        MetricCell(
            symbol: "brain", text: snapshot.memoryPercent.map(Format.percent),
            fraction: snapshot.memoryPercent.map { $0 / 100 },
            level: snapshot.memoryPercent.map(LoadLevel.init(percent:)), valueWidth: Layout.percentWidth, metrics: metrics
        )
        if metrics.hasTemperature {
            MetricCell(
                symbol: "thermometer.medium", text: snapshot.cpuCelsius.map(Format.celsius),
                level: snapshot.cpuCelsius.map(LoadLevel.init(celsius:)), valueWidth: Layout.temperatureWidth,
                showsBar: false, metrics: metrics
            )
        }
        DiskCell(state: disk, metrics: metrics)
    }

    private var spokenValue: String {
        [
            snapshot.cpuPercent.map { "CPU \(Format.percent($0))" },
            snapshot.memoryPercent.map { "memory \(Format.percent($0))" },
            snapshot.cpuCelsius.map { "\(Int($0.rounded())) degrees Celsius" },
            disk.snapshot.map { "\(Format.gigabytes($0.freeBytes)) free" },
        ].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Icon, optional bar, value. The value turns amber, then red, as it gets high.
private struct MetricCell: View {
    let symbol: String
    let text: String?
    var fraction: Double?
    let level: LoadLevel?
    let valueWidth: CGFloat
    var showsBar = true
    let metrics: CompactMetrics

    var body: some View {
        HStack(spacing: Layout.metricItemSpacing) {
            if metrics.showsMetricIcons {
                Image(systemName: symbol)
                    .font(.system(size: Layout.metricIconSize, weight: .medium))
                    .foregroundStyle(Palette.systemLabel)
                    .frame(width: Layout.metricIconWidth)
            }
            if showsBar, metrics.showsBars {
                UsageBar(fraction: fraction ?? 0, pace: nil, color: level?.barColor ?? Palette.disk)
                    .frame(width: metrics.barWidth)
            }
            Text(text ?? "…")
                .font(.system(size: Layout.percentFontSize, weight: .medium).monospacedDigit())
                .foregroundStyle(level?.textColor ?? .white)
                .lineLimit(1)
                .minimumScaleFactor(Layout.minTextScale)
                .frame(width: valueWidth, alignment: .trailing)
        }
    }
}

extension LoadLevel {
    var barColor: Color {
        switch self {
        case .critical: return Palette.danger
        case .high: return Palette.amber
        case .normal: return Palette.disk
        }
    }

    var textColor: Color { self == .normal ? .white : barColor }
}
