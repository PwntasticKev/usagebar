import AppKit
import Combine

/// Polls free disk space and the optional janitor log. Publishes immutable values only.
@MainActor
final class DiskStore: ObservableObject {
    @Published private(set) var state: DiskState = .loading
    @Published private(set) var samples: [DiskSnapshot] = []
    @Published private(set) var janitor: JanitorRun?

    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var inFlight = false

    /// True when the janitor's LaunchAgent is installed, so "Run storage janitor" can be offered.
    var canRunJanitor: Bool { FileManager.default.fileExists(atPath: Config.janitorLaunchAgent.path) }

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: Config.diskRefreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !inFlight else { return }
        inFlight = true
        Task { @MainActor in
            let (result, run) = await Task.detached(priority: .utility) {
                (DiskReader.read(), JanitorLog.latestRun())
            }.value
            switch result {
            case .success(let snap):
                state = .ready(snap)
                samples = DiskTrend.appending(snap, to: samples)
            case .failure(let error):
                NSLog("UsageBar: disk read failed: \(error.localizedDescription)")
                // Keep the last good reading rather than blanking the bar on a one-off failure.
                if state.snapshot == nil { state = .failed(error.localizedDescription) }
            }
            janitor = run
            inFlight = false
        }
    }

    func trendBytesPerHour(now: Date) -> Double? {
        DiskTrend.bytesPerHour(samples, now: now)
    }

    /// Starts the janitor now via launchd, so it runs with its normal priority and logging.
    func runJanitor() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["kickstart", "gui/\(getuid())/\(Config.janitorLaunchLabel)"]
        process.terminationHandler = { [weak self] proc in
            if proc.terminationStatus != 0 {
                NSLog("UsageBar: launchctl kickstart exited with \(proc.terminationStatus)")
            }
            Task { @MainActor in self?.refresh() }
        }
        do {
            try process.run()
        } catch {
            NSLog("UsageBar: could not start storage janitor: \(error.localizedDescription)")
        }
    }
}
