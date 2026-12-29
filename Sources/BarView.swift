import SwiftUI

/// Whether the hover detail panel is showing.
@MainActor
final class PanelState: ObservableObject {
    @Published var expanded = false
    /// Widest the compact card may be (space beside the Dock, or the user's compactWidth setting).
    @Published var widthLimit: CGFloat = .greatestFiniteMagnitude
    /// Space between the compact card and the detail, so the wider detail clears the Dock.
    /// Nil when both fit beside the Dock and share one card.
    @Published var detailGap: CGFloat?
    /// On a laptop-sized main display the widget and the panel both use their small versions.
    @Published var isSmallScreen = false
}

/// Root content: compact rows always at the bottom; detail grows above them on hover.
struct RootView: View {
    @ObservedObject var usage: UsageStore
    @ObservedObject var stats: StatsStore
    @ObservedObject var disk: DiskStore
    let system: SystemStore
    let remote: RemoteStore
    let activity: ActivityStore
    @ObservedObject var panel: PanelState

    var body: some View {
        let metrics = CompactMetrics.fitting(width: panel.widthLimit, hasTemperature: TemperatureReader.isSupported || remote.machine != nil)
        TimelineView(.periodic(from: .now, by: 30)) { context in
            Group {
                if let gap = panel.detailGap {
                    // Two cards: the detail is wider than the space beside the Dock, so it floats above it.
                    VStack(alignment: .leading, spacing: gap) {
                        if panel.expanded {
                            detail(now: context.date, width: panel.isSmallScreen ? Layout.smallDetailWidth : Layout.detailWidth)
                                .modifier(CardStyle(horizontalPadding: Layout.horizontalPadding, solid: true))
                                .transition(.opacity)
                        }
                        compact(metrics: metrics, now: context.date)
                            .modifier(CardStyle(horizontalPadding: metrics.horizontalPadding, solid: panel.expanded))
                    }
                } else {
                    // One card that only grows; the clip reveals the detail as its edge moves up.
                    VStack(alignment: .leading, spacing: 8) {
                        if panel.expanded {
                            detail(now: context.date, width: metrics.sharedDetailWidth(small: panel.isSmallScreen)).transition(.identity)
                            Divider().overlay(Palette.columnDivider).frame(width: metrics.sharedDetailWidth(small: panel.isSmallScreen))
                        }
                        compact(metrics: metrics, now: context.date)
                    }
                    .modifier(CardStyle(horizontalPadding: metrics.horizontalPadding, solid: panel.expanded))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .environment(\.colorScheme, .dark)
        }
    }

    private func detail(now: Date, width: CGFloat) -> some View {
        DetailView(
            stats: stats.stats,
            isScanning: stats.isScanning,
            limits: [(.claude, usage.claude), (.codex, usage.codex)],
            disk: disk.state,
            diskTrend: disk.trendBytesPerHour(now: now),
            janitor: disk.janitor,
            system: system,
            remote: remote,
            activity: activity,
            isSmall: panel.isSmallScreen,
            width: width,
            now: now
        )
    }

    private func compact(metrics: CompactMetrics, now: Date) -> some View {
        CompactRows(
            claude: usage.claude, codex: usage.codex, disk: disk.state, system: system, remote: remote,
            metrics: metrics, now: now
        )
    }
}

/// Dark rounded card behind the compact rows and the detail.
struct CardStyle: ViewModifier {
    let horizontalPadding: CGFloat
    let solid: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Layout.cornerRadius, style: .continuous)
        content
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, Layout.verticalPadding)
            .fixedSize()
            .background(shape.fill(solid ? Palette.expandedBackground : Palette.background))
            .clipShape(shape)
    }
}

/// The always-visible part of the card: usage rows | computers.
struct CompactRows: View {
    let claude: ProviderState
    let codex: ProviderState
    let disk: DiskState
    let system: SystemStore
    let remote: RemoteStore
    let metrics: CompactMetrics
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: metrics.columnGap) {
            VStack(alignment: .leading, spacing: Layout.rowSpacing) {
                UsageRow(provider: .claude, state: claude, metrics: metrics, now: now)
                UsageRow(provider: .codex, state: codex, metrics: metrics, now: now)
            }
            ColumnDivider()
            MachinesColumn(system: system, remote: remote, disk: disk, metrics: metrics)
        }
    }
}

struct ColumnDivider: View {
    var body: some View {
        Rectangle()
            .fill(Palette.columnDivider)
            .frame(width: 1, height: Layout.rowHeight * 2 + Layout.rowSpacing)
    }
}

/// Compact row. Bars read like a battery: fill = allowance LEFT this week.
struct UsageRow: View {
    let provider: Provider
    let state: ProviderState
    let metrics: CompactMetrics
    let now: Date

    var body: some View {
        HStack(spacing: metrics.itemSpacing) {
            ProviderIcon(provider: provider)
            content
        }
        .frame(height: Layout.rowHeight)
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .loading:
            values(left: nil, pace: nil, reset: "", stale: false)
        case .failed:
            values(left: nil, pace: nil, reset: "", stale: true)
        case .ready(let snap):
            values(left: snap.leftPercent, pace: expectedLeft(snap), reset: resetText(snap), stale: false)
        case .stale(let snap, _):
            values(left: snap.leftPercent, pace: expectedLeft(snap), reset: resetText(snap), stale: true)
        }
    }

    private func values(left: Double?, pace: Double?, reset: String, stale: Bool) -> some View {
        let isLow = (left ?? 100) <= Palette.dangerLeftPercent
        return HStack(spacing: metrics.itemSpacing) {
            if metrics.showsBars {
                UsageBar(fraction: (left ?? 0) / 100, pace: pace, color: isLow ? Palette.danger : provider.tint)
                    .frame(width: metrics.barWidth)
            }
            Text(left.map(Format.percent) ?? (stale ? "!" : "…"))
                .font(.system(size: Layout.percentFontSize, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(Layout.minTextScale)
                .foregroundStyle(stale ? Palette.amber : (isLow && !metrics.showsBars ? Palette.danger : Color.white))
                .frame(width: Layout.percentWidth, alignment: .trailing)
            if metrics.showsReset {
                Text(reset)
                    .font(.system(size: Layout.resetFontSize).monospacedDigit())
                    .foregroundStyle(Palette.resetText)
                    .lineLimit(1)
                    .frame(width: Layout.resetWidth, alignment: .leading)
            }
        }
    }

    /// Where the "left" fill would be if usage were spread evenly across the week.
    private func expectedLeft(_ snap: UsageSnapshot) -> Double? {
        snap.elapsedFraction(now: now).map { 1 - $0 }
    }

    private func resetText(_ snap: UsageSnapshot) -> String {
        Format.countdown(until: snap.resetsAt, now: now).replacingOccurrences(of: " ", with: "")
    }
}

/// Horizontal meter with an optional tick marking the even-pace point.
struct UsageBar: View {
    let fraction: Double
    let pace: Double?
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Capsule().fill(color).frame(width: max(0, min(1, fraction)) * width)
                if let pace {
                    Rectangle()
                        .fill(Palette.paceTick)
                        .frame(width: 1, height: Layout.barHeight + 2)
                        .offset(x: pace * width - 0.5)
                }
            }
            .frame(height: Layout.barHeight + 2)
        }
        .frame(height: Layout.barHeight + 2)
        .animation(.easeOut(duration: 0.4), value: fraction)
    }
}
