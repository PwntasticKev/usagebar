import Combine
import Foundation

/// Keeps one connection to the remote machine open, and reconnects when it drops or goes quiet.
@MainActor
final class RemoteStore: ObservableObject {
    let machine: RemoteMachine?
    @Published private(set) var state: RemoteState
    /// Nil until the first report, and while offline.
    @Published private(set) var activity: RemoteActivity?
    @Published private(set) var history: LoadHistory

    var diskState: DiskState { activity?.diskState ?? .loading }

    private var reader: RemoteReader?
    /// Identifies the current connection, so late callbacks from an old one are ignored.
    private var connection = 0
    private var lastSample: Date?
    private var connectedAt = Date.distantPast
    private var retryAt: Date?
    private var timer: Timer?

    init(machine: RemoteMachine? = .configured(), initial: RemoteState = .connecting,
         activity: RemoteActivity? = nil, history: LoadHistory = .empty) {
        self.machine = machine
        state = initial
        self.activity = activity
        self.history = history
    }

    func start() {
        guard machine != nil else { return }
        connect()
        let timer = Timer(timeInterval: Config.remoteCheckInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        timer.tolerance = Config.remoteCheckInterval / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        reader?.stop()
        reader = nil
    }

    /// Tries again right away when the machine is offline.
    func refresh() {
        guard machine != nil, state.isOffline else { return }
        connect()
    }

    private func connect() {
        guard let machine else { return }
        reader?.stop()
        connection += 1
        connectedAt = Date()
        retryAt = nil
        let id = connection
        let next = RemoteReader()
        reader = next
        do {
            try next.start(
                host: machine.host,
                onMessage: { [weak self] message in Task { @MainActor in self?.receive(message, from: id) } },
                onExit: { [weak self] in Task { @MainActor in self?.ended(id) } }
            )
        } catch {
            NSLog("UsageBar: could not start ssh: \(error.localizedDescription)")
            ended(id)
        }
    }

    private func receive(_ message: RemoteMessage, from id: Int) {
        guard id == connection else { return }
        switch message {
        case .activity(let next):
            if activity != next { activity = next }
        case .sample(let snapshot):
            lastSample = Date()
            if state != .online(snapshot) { state = .online(snapshot) }
            let next = history.adding(snapshot.cpuPercent)
            if next != history { history = next }
        }
    }

    /// A session that delivered readings reconnects at once; the last value stays until it is stale.
    private func ended(_ id: Int) {
        guard id == connection else { return }
        reader = nil
        let delivered = lastSample.map { $0 > connectedAt } ?? false
        retryAt = Date().addingTimeInterval(delivered ? 0 : Config.remoteRetryDelay)
        if !delivered { markOffline() }
    }

    private func check() {
        let now = Date()
        if let retryAt {
            if now >= retryAt { connect() }
        } else if now.timeIntervalSince(max(lastSample ?? .distantPast, connectedAt)) > Config.remoteStaleAfter {
            connect()
        }
        if let lastSample, now.timeIntervalSince(lastSample) > Config.remoteStaleAfter { markOffline() }
    }

    private func markOffline() {
        let next = RemoteState.offline(lastSeen: lastSample)
        if state != next { state = next }
        if activity != nil { activity = nil }
    }
}
