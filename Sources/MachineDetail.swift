import SwiftUI

/// Hover panel, top section: what each computer is busy with.
struct ComputersSection: View {
    @ObservedObject var system: SystemStore
    @ObservedObject var remote: RemoteStore
    @ObservedObject var activity: ActivityStore
    let isSmall: Bool
    let now: Date

    var body: some View {
        if isSmall {
            VStack(alignment: .leading, spacing: Layout.detailRowSpacing) {
                macHeader
                DetailNote(text: activity.apps.map(Self.topAppText) ?? "Checking…")
                if let machine = remote.machine {
                    remoteHeader(machine)
                    DetailNote(text: remoteSummary(machine))
                }
            }
        } else {
            HStack(alignment: .top, spacing: Layout.detailSpacing) {
                macColumn.frame(maxWidth: .infinity, alignment: .topLeading)
                if let machine = remote.machine {
                    Rectangle().fill(Palette.columnDivider).frame(width: 1)
                    remoteColumn(machine).frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: This Mac

    private var macHeader: some View {
        Button { NSWorkspace.shared.open(Config.activityMonitorApp) } label: {
            MachineHeader(symbol: MachineSymbol.mac, name: "This Mac", status: MachineStatus(system.snapshot))
        }
        .buttonStyle(.plain)
        .help("Open Activity Monitor")
    }

    private var macColumn: some View {
        VStack(alignment: .leading, spacing: Layout.detailRowSpacing) {
            macHeader
            LoadChart(history: system.history, now: now)
            DetailCaption(text: "Busiest apps")
            appRows(activity.apps, limit: Config.activityAppCount)
        }
    }

    // MARK: Second computer

    private func remoteHeader(_ machine: RemoteMachine) -> some View {
        MachineHeader(symbol: MachineSymbol.remote, name: machine.name, status: MachineStatus(remote.state))
    }

    @ViewBuilder private func remoteColumn(_ machine: RemoteMachine) -> some View {
        VStack(alignment: .leading, spacing: Layout.detailRowSpacing) {
            remoteHeader(machine)
            LoadChart(history: remote.history, now: now)
            if case .offline(let lastSeen) = remote.state {
                DetailCaption(text: lastSeen.map { "Last seen \(Format.clockTime($0))" } ?? "Not reached yet")
            } else if let activity = remote.activity {
                if activity.runners > 0 { jobRows(activity, machine: machine) }
                DetailCaption(text: "Busiest apps")
                appRows(activity.apps, limit: activity.runners > 0 ? 2 : Config.activityAppCount)
            } else {
                DetailCaption(text: "Checking…")
            }
        }
    }

    @ViewBuilder private func jobRows(_ activity: RemoteActivity, machine: RemoteMachine) -> some View {
        DetailCaption(text: "CI: \(activity.jobs.count) of \(activity.runners) runners busy")
        // Two lines at most, so the column stays as tall as the Mac's.
        let shown = activity.jobs.count > 2 ? 1 : 2
        ForEach(activity.jobs.prefix(shown)) { job in
            ValueRow(name: job.shortName(on: machine.name), value: Format.duration(job.seconds))
        }
        if activity.jobs.count > shown {
            let rest = activity.jobs.dropFirst(shown).map { $0.shortName(on: machine.name) }
            ValueRow(name: rest.joined(separator: ", "), value: "+\(rest.count)")
        }
    }

    @ViewBuilder private func appRows(_ apps: [AppLoad]?, limit: Int) -> some View {
        if let apps, !apps.isEmpty {
            ForEach(apps.prefix(limit)) { ValueRow(name: $0.name, value: Format.percent($0.percent)) }
        } else {
            DetailNote(text: apps == nil ? "Checking…" : "Nothing much running", indented: false)
        }
    }

    private func remoteSummary(_ machine: RemoteMachine) -> String {
        if case .offline(let lastSeen) = remote.state {
            return lastSeen.map { "Last seen \(Format.clockTime($0))" } ?? "Not reached yet"
        }
        guard let activity = remote.activity else { return "Checking…" }
        guard activity.runners > 0 else { return Self.topAppText(activity.apps) }
        return "CI: \(activity.jobs.count) of \(activity.runners) runners busy"
    }

    private static func topAppText(_ apps: [AppLoad]) -> String {
        apps.first.map { "Busiest: \($0.name), \(Format.percent($0.percent))" } ?? "Nothing much running"
    }
}

/// One plain word for how a computer is doing, from its worst reading.
struct MachineStatus: Equatable {
    let text: String
    let level: LoadLevel?

    init(_ snapshot: SystemSnapshot) {
        let readings: [(String, LoadLevel)] = [
            snapshot.cpuCelsius.map { ("Hot", LoadLevel(celsius: $0)) },
            snapshot.memoryPercent.map { ("Memory nearly full", LoadLevel(percent: $0)) },
            snapshot.cpuPercent.map { ("Working hard", LoadLevel(percent: $0)) },
        ].compactMap { $0 }
        if let worst = readings.first(where: { $0.1 == .critical }) {
            self.init(text: worst.0, level: .critical)
        } else if let high = readings.first(where: { $0.1 == .high }) {
            self.init(text: high.0 == "Memory nearly full" ? "Memory filling up" : high.0 == "Hot" ? "Running warm" : "Busy", level: .high)
        } else {
            self.init(text: readings.isEmpty ? "Checking…" : "All good", level: readings.isEmpty ? nil : .normal)
        }
    }

    init(_ state: RemoteState) {
        switch state {
        case .connecting: self.init(text: "Connecting…", level: nil)
        case .offline: self.init(text: "Offline", level: nil)
        case .online(let snapshot): self.init(snapshot)
        }
    }

    private init(text: String, level: LoadLevel?) {
        self.text = text
        self.level = level
    }

    var color: Color {
        switch level {
        case .high, .critical: return level?.barColor ?? Palette.detailNote
        case .normal, nil: return Palette.detailNote
        }
    }
}

private struct MachineHeader: View {
    let symbol: String
    let name: String
    let status: MachineStatus

    var body: some View {
        HStack(spacing: Layout.detailIconGap) {
            Image(systemName: symbol)
                .font(.system(size: Layout.iconSize, weight: .medium))
                .foregroundStyle(Palette.disk)
                .frame(width: Layout.detailIconWidth)
            Text(name)
                .font(.system(size: Layout.detailFontSize + 1, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 4)
            Text(status.text)
                .font(.system(size: Layout.detailSmallFontSize))
                .foregroundStyle(status.color)
        }
        .lineLimit(1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// CPU over the last 15 minutes. New points come in on the right.
private struct LoadChart: View {
    let history: LoadHistory
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Canvas { context, size in
                let baseline = Path { $0.addRect(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)) }
                context.fill(baseline, with: .color(Palette.track))
                // The view redraws less often than points arrive, so the right edge follows the newest one.
                let end = max(now, history.points.last?.at ?? now)
                for segment in history.segments {
                    let points = segment.map { point in
                        CGPoint(
                            x: size.width * (1 - end.timeIntervalSince(point.at) / Config.historyWindow),
                            y: 1 + (size.height - 2) * (1 - point.percent / 100)
                        )
                    }
                    guard let first = points.first, let last = points.last else { continue }
                    let line = Path { $0.addLines(points) }
                    let area = Path {
                        $0.addLines([CGPoint(x: first.x, y: size.height)] + points + [CGPoint(x: last.x, y: size.height)])
                        $0.closeSubpath()
                    }
                    context.fill(area, with: .color(Palette.disk.opacity(0.18)))
                    context.stroke(line, with: .color(Palette.disk), lineWidth: 1.2)
                }
            }
            .frame(height: Layout.loadChartHeight)
            .clipped()
            HStack {
                Text("CPU, last 15 min")
                Spacer(minLength: 4)
                if let peak = history.peak { Text("Peak \(Format.percent(peak))").monospacedDigit() }
            }
            .font(.system(size: Layout.detailSmallFontSize - 1))
            .foregroundStyle(Palette.detailNote)
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}
