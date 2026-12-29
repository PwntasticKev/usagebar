import Charts
import SwiftUI

/// Hover panel. Answers, in order: what are my computers doing, will my limits last,
/// what have I used this week, and how much space is left. The small version keeps one line for each.
struct DetailView: View {
    let stats: UsageStats?
    let isScanning: Bool
    let limits: [(Provider, ProviderState)]
    let disk: DiskState
    let diskTrend: Double?
    let janitor: JanitorRun?
    let system: SystemStore
    let remote: RemoteStore
    let activity: ActivityStore
    let isSmall: Bool
    let width: CGFloat
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: isSmall ? Layout.detailSpacing - 3 : Layout.detailSpacing) {
            ComputersSection(system: system, remote: remote, activity: activity, isSmall: isSmall, now: now)
            DetailDivider()
            VStack(alignment: .leading, spacing: Layout.detailRowSpacing) {
                ForEach(limits, id: \.0) { LimitLine(provider: $0.0, state: $0.1, isSmall: isSmall, now: now) }
            }
            DetailDivider()
            WeekSection(stats: stats, isScanning: isScanning, isSmall: isSmall)
            DetailDivider()
            StorageSection(remote: remote, disk: disk, trend: diskTrend, janitor: janitor, isSmall: isSmall)
        }
        .frame(width: width, alignment: .leading)
    }
}

// MARK: Shared pieces

struct DetailDivider: View {
    var body: some View { Rectangle().fill(Palette.columnDivider).frame(height: 1) }
}

struct DetailCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: Layout.detailSmallFontSize).monospacedDigit())
            .foregroundStyle(Palette.detailNote)
            .lineLimit(1)
            .padding(.top, 2)
    }
}

/// Secondary line, lined up under a heading that has an icon.
struct DetailNote: View {
    let text: String
    var indented = true

    var body: some View {
        Text(text)
            .font(.system(size: Layout.detailSmallFontSize).monospacedDigit())
            .foregroundStyle(Palette.detailNote)
            .lineLimit(1)
            .padding(.leading, indented ? Layout.detailIconWidth + Layout.detailIconGap : 0)
    }
}

struct ValueRow: View {
    let name: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Text(name).foregroundStyle(.white.opacity(0.85)).truncationMode(.middle)
            Spacer(minLength: 4)
            Text(value).foregroundStyle(.white).monospacedDigit().layoutPriority(1)
        }
        .font(.system(size: Layout.detailFontSize))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Limits

private struct LimitLine: View {
    let provider: Provider
    let state: ProviderState
    let isSmall: Bool
    let now: Date

    var body: some View {
        Button { NSWorkspace.shared.open(provider.usageURL) } label: {
            HStack(spacing: Layout.detailIconGap) {
                ProviderIcon(provider: provider).frame(width: Layout.detailIconWidth)
                Text(primary)
                    .font(.system(size: Layout.detailFontSize, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                Spacer(minLength: 4)
                Text(secondary)
                    .font(.system(size: Layout.detailSmallFontSize).monospacedDigit())
                    .foregroundStyle(outlook?.isWarning == true ? Palette.amber : Palette.detailNote)
            }
            .lineLimit(1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(provider.name) usage")
    }

    private var outlook: LimitOutlook? { state.snapshot.map { LimitOutlook($0, now: now) } }

    private var primary: String {
        guard let snap = state.snapshot else { return provider.name }
        return "\(provider.name) \(Format.percent(snap.leftPercent)) left"
    }

    private var secondary: String {
        switch state {
        case .loading: return "Checking…"
        case .failed(let message): return message
        case .ready: return outlook?.text(short: isSmall) ?? ""
        case .stale: return "Last known. " + (outlook?.text(short: true) ?? "")
        }
    }
}

private extension Provider {
    var usageURL: URL { self == .claude ? Config.claudeWebUsageURL : Config.codexWebUsageURL }
}

// MARK: Week

private struct WeekSection: View {
    let stats: UsageStats?
    let isScanning: Bool
    let isSmall: Bool

    var body: some View {
        if let stats {
            VStack(alignment: .leading, spacing: Layout.detailRowSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.cost(stats.totalCost))
                        .font(.system(size: isSmall ? Layout.detailFontSize + 1 : Layout.headlineFontSize, weight: .medium))
                        .foregroundStyle(.white)
                    Text("this week")
                    Spacer(minLength: 4)
                    Text(volume(stats))
                }
                .font(.system(size: Layout.detailSmallFontSize).monospacedDigit())
                .foregroundStyle(Palette.detailNote)
                .lineLimit(1)
                if !isSmall {
                    HStack(alignment: .top, spacing: Layout.detailSpacing * 2) {
                        DailyChart(days: stats.days).frame(height: Layout.chartHeight).frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: Layout.detailRowSpacing) {
                            ForEach(stats.models.prefix(Config.topModelCount)) {
                                ValueRow(name: $0.model, value: Format.cost($0.cost))
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        } else {
            DetailNote(text: isScanning ? "Reading session logs…" : "No local usage found", indented: false)
        }
    }

    private func volume(_ stats: UsageStats) -> String {
        let tokens = "\(Format.tokens(stats.totalTokens)) tokens"
        return isSmall ? tokens : "\(tokens), \(stats.totalSessions) sessions"
    }
}

private struct DailyChart: View {
    let days: [DayTotals]

    var body: some View {
        Chart(days) { day in
            LineMark(x: .value("Day", day.day, unit: .day), y: .value("Tokens", day.tokens))
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 1.3))
                .foregroundStyle(by: .value("Provider", day.provider.name))
        }
        .chartForegroundStyleScale([Provider.claude.name: Palette.claude, Provider.codex.name: Palette.codex])
        .chartLegend(.hidden)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    .font(.system(size: Layout.detailSmallFontSize - 1))
                    .foregroundStyle(Palette.detailNote)
            }
        }
    }
}

// MARK: Storage

/// Free space on each computer.
private struct StorageSection: View {
    @ObservedObject var remote: RemoteStore
    let disk: DiskState
    let trend: Double?
    let janitor: JanitorRun?
    let isSmall: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.detailRowSpacing) {
            DiskLine(name: "This Mac", state: disk, trend: trend, janitor: janitor, isSmall: isSmall)
            if let machine = remote.machine {
                DiskLine(
                    name: machine.name, state: remote.state.isOffline ? .failed("Offline") : remote.diskState,
                    trend: nil, janitor: nil, isSmall: isSmall
                )
            }
        }
    }
}

private struct DiskLine: View {
    let name: String
    let state: DiskState
    let trend: Double?
    let janitor: JanitorRun?
    let isSmall: Bool

    var body: some View {
        HStack(spacing: Layout.detailIconGap) {
            DiskIcon().frame(width: Layout.detailIconWidth)
            Text(primary)
                .font(.system(size: Layout.detailFontSize, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
            Spacer(minLength: 4)
            Text(secondary)
                .font(.system(size: Layout.detailSmallFontSize).monospacedDigit())
                .foregroundStyle(Palette.detailNote)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var primary: String {
        switch state {
        case .loading, .failed: return name
        case .ready(let s):
            let free = "\(Format.gigabytes(s.freeBytes)) free"
            return isSmall ? "\(name) \(free)" : "\(name) \(free) of \(Format.gigabytes(s.totalBytes))"
        }
    }

    /// The fill rate when it's moving, otherwise the last cleanup, otherwise how full it is.
    private var secondary: String {
        if case .failed(let message) = state { return message }
        if let trend, abs(trend) >= Config.diskSteadyBytesPerHour { return Format.rateLong(trend) }
        guard let janitor, let started = janitor.startedAt else {
            return state.snapshot.map { "\(Format.percent((1 - $0.freeFraction) * 100)) full" } ?? "Checking…"
        }
        if janitor.isRunning { return "Cleaning up now" }
        let ended = Format.clockTime(janitor.endedAt ?? started)
        guard !isSmall, let freed = janitor.freedGB, freed > 0 else { return "Cleaned up \(ended)" }
        return "Cleanup freed \(freed) GB at \(ended)"
    }
}
