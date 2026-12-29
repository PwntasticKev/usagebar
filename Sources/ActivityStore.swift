import Foundation

/// The Mac's busiest apps. Samples only while the hover panel is open.
@MainActor
final class ActivityStore: ObservableObject {
    @Published private(set) var apps: [AppLoad]?

    private var timer: Timer?
    private var inFlight = false

    init(initial: [AppLoad]? = nil) {
        apps = initial
    }

    func start() {
        guard timer == nil else { return }
        sample()
        let timer = Timer(timeInterval: Config.activityRefreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        guard !inFlight else { return }
        inFlight = true
        Task { @MainActor in
            let next = await Task.detached(priority: .utility) { ActivityReader.busiestApps() }.value
            if let next, next != apps { apps = next }
            inFlight = false
        }
    }
}

enum ActivityReader {
    static func busiestApps() -> [AppLoad]? {
        guard let output = Shell.run("/bin/ps", ["-Aro", "pcpu=,comm="]) else {
            NSLog("UsageBar: could not list running apps")
            return nil
        }
        return parse(output, cores: ProcessInfo.processInfo.activeProcessorCount)
    }

    /// Adds up every process of an app, as a share of the whole Mac (ps counts one core as 100%).
    static func parse(_ output: String, cores: Int) -> [AppLoad] {
        let rows = output.split(separator: "\n").compactMap { line -> (String, Double)? in
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2, let percent = Double(parts[0]) else { return nil }
            return (appName(path: String(parts[1])), percent / Double(max(1, cores)))
        }
        return Dictionary(rows, uniquingKeysWith: +)
            .map { AppLoad(name: $0.key, percent: $0.value) }
            .filter { $0.percent >= Config.activityMinPercent && $0.name != "ps" }
            .sorted { ($0.percent, $1.name) > ($1.percent, $0.name) }
            .prefix(Config.activityAppCount)
            .map { $0 }
    }

    /// Helpers count toward the app they live in: ".../Dia.app/.../Browser Helper" is "Dia".
    static func appName(path: String) -> String {
        let parts = path.split(separator: "/")
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        return parts.last.map(String.init) ?? path
    }
}
