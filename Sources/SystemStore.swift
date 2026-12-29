import Combine
import Foundation

/// Samples CPU load, chip temperature and memory every few seconds. Publishes immutable snapshots only.
/// Only the computer rows observe this store, so the frequent updates don't redraw the rest of the card.
@MainActor
final class SystemStore: ObservableObject {
    @Published private(set) var snapshot: SystemSnapshot
    @Published private(set) var history: LoadHistory

    private var timer: Timer?
    private var lastTicks: CPUTicks?
    /// Serial, so temperature reads never overlap.
    private let temperatureQueue = DispatchQueue(label: "UsageBar.temperature", qos: .utility)

    init(initial: SystemSnapshot = .empty, history: LoadHistory = .empty) {
        snapshot = initial
        self.history = history
    }

    func start() {
        sample()
        let timer = Timer(timeInterval: Config.systemRefreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        timer.tolerance = Config.systemRefreshInterval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func sample() {
        let ticks = SystemReader.cpuTicks()
        let cpu = zip(lastTicks, ticks).flatMap { CPUTicks.busyPercent(from: $0, to: $1) }
        // Keep the last CPU value if a reading fails, rather than flashing back to "…".
        lastTicks = ticks ?? lastTicks
        let next = SystemSnapshot(
            cpuPercent: cpu ?? snapshot.cpuPercent,
            memoryPercent: SystemReader.memoryPercent() ?? snapshot.memoryPercent,
            cpuCelsius: snapshot.cpuCelsius
        )
        if next != snapshot { snapshot = next }
        let nextHistory = history.adding(next.cpuPercent)
        if nextHistory != history { history = nextHistory }
        sampleTemperature()
    }

    private func sampleTemperature() {
        guard TemperatureReader.isSupported else { return }
        temperatureQueue.async { [weak self] in
            let celsius = TemperatureReader.cpuCelsius()
            Task { @MainActor in self?.apply(celsius: celsius) }
        }
    }

    private func apply(celsius: Double?) {
        let next = SystemSnapshot(
            cpuPercent: snapshot.cpuPercent, memoryPercent: snapshot.memoryPercent, cpuCelsius: celsius
        )
        if next != snapshot { snapshot = next }
    }
}

/// Pairs two optionals: both present or nil.
private func zip<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}
