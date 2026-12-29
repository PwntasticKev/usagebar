import Foundation

/// Where a weekly limit is heading if use continues at this week's average rate.
enum LimitOutlook: Equatable {
    case unknown
    case tooEarly(resets: Date)
    case lasts(usedByReset: Double, resets: Date)
    case runsOut(at: Date, resets: Date)
    case usedUp(resets: Date)

    init(_ snap: UsageSnapshot, now: Date) {
        guard let resets = snap.resetsAt, let elapsed = snap.elapsedFraction(now: now) else {
            self = .unknown
            return
        }
        if snap.usedPercent >= 100 {
            self = .usedUp(resets: resets)
        } else if elapsed < Config.outlookMinElapsed {
            self = .tooEarly(resets: resets)
        } else if snap.usedPercent / elapsed <= 100 {
            self = .lasts(usedByReset: snap.usedPercent / elapsed, resets: resets)
        } else {
            let start = resets.addingTimeInterval(-snap.windowSeconds)
            let runsOut = start.addingTimeInterval(snap.windowSeconds * elapsed * 100 / snap.usedPercent)
            self = .runsOut(at: runsOut, resets: resets)
        }
    }

    var isWarning: Bool {
        switch self {
        case .runsOut, .usedUp: return true
        case .unknown, .tooEarly, .lasts: return false
        }
    }

    func text(short: Bool) -> String {
        switch self {
        case .unknown: return "Reset time unknown"
        case .tooEarly(let resets): return "Resets \(Format.dayHour(resets))"
        case .lasts(let used, let resets):
            return short ? "Lasts to \(Format.day(resets))" : "On pace to use \(Format.percent(used)) by \(Format.dayHour(resets))"
        case .runsOut(let date, let resets):
            return short ? "Out by \(Format.dayHour(date))" : "Runs out \(Format.dayHour(date)), resets \(Format.dayHour(resets))"
        case .usedUp(let resets): return "Back \(Format.dayHour(resets))"
        }
    }
}
