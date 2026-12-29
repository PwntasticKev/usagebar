import Foundation

/// Cumulative CPU ticks across all cores since boot, as macOS reports them. Immutable value type.
struct CPUTicks: Equatable {
    let user: UInt32
    let system: UInt32
    let idle: UInt32
    let nice: UInt32

    /// Overall busy share (0...100) between two readings. Counters are 32-bit and can wrap,
    /// so deltas use wrapping subtraction. Nil when no time has passed.
    static func busyPercent(from old: CPUTicks, to new: CPUTicks) -> Double? {
        let user = Double(new.user &- old.user)
        let system = Double(new.system &- old.system)
        let nice = Double(new.nice &- old.nice)
        let idle = Double(new.idle &- old.idle)
        let busy = user + system + nice
        let total = busy + idle
        guard total > 0 else { return nil }
        return min(100, max(0, busy / total * 100))
    }
}

/// Latest CPU and memory readings. Nil means not measured yet (CPU needs two samples) or, for the
/// temperature, not readable on this Mac.
struct SystemSnapshot: Equatable {
    let cpuPercent: Double?
    let memoryPercent: Double?
    let cpuCelsius: Double?

    static let empty = SystemSnapshot(cpuPercent: nil, memoryPercent: nil, cpuCelsius: nil)
}

/// Load level for a percentage: drives the bar fill and the number color.
enum LoadLevel: Equatable {
    case normal, high, critical

    init(percent: Double) {
        if percent >= Config.loadCriticalPercent {
            self = .critical
        } else if percent >= Config.loadHighPercent {
            self = .high
        } else {
            self = .normal
        }
    }

    init(celsius: Double) {
        if celsius >= Config.temperatureCriticalCelsius {
            self = .critical
        } else if celsius >= Config.temperatureHighCelsius {
            self = .high
        } else {
            self = .normal
        }
    }
}
