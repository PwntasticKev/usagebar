import Foundation

/// How much of the whole computer's CPU one app is using.
struct AppLoad: Equatable, Decodable, Identifiable {
    let name: String
    let percent: Double
    var id: String { name }
}

/// A GitHub Actions job in progress. The runner's name is all the machine itself knows about it.
struct RunningJob: Equatable, Decodable, Identifiable {
    let name: String
    let seconds: Double
    var id: String { name }

    /// On a machine named "PC", "pc-build-1" reads as "build-1".
    func shortName(on machine: String) -> String {
        let prefix = machine.lowercased() + "-"
        return name.lowercased().hasPrefix(prefix) ? String(name.dropFirst(prefix.count)) : name
    }
}

/// Space on the second computer's system drive.
struct RemoteDisk: Equatable, Decodable {
    let freeBytes: Int64
    let totalBytes: Int64
}

/// What the second computer is busy with, and its disk space.
struct RemoteActivity: Equatable, Decodable {
    let runners: Int
    let jobs: [RunningJob]
    let apps: [AppLoad]
    var disk: RemoteDisk?

    /// The same shape the Mac's disk uses, so both are drawn the same way.
    var diskState: DiskState {
        guard let disk, disk.totalBytes > 0 else { return .failed("Not reported") }
        return .ready(DiskSnapshot(freeBytes: disk.freeBytes, totalBytes: disk.totalBytes, takenAt: Date()))
    }
}

/// CPU readings over the last few minutes, thinned to one point every few seconds. Immutable.
struct LoadHistory: Equatable {
    struct Point: Equatable {
        let at: Date
        let percent: Double
    }

    let points: [Point]
    static let empty = LoadHistory(points: [])

    var peak: Double? { points.map(\.percent).max() }

    func adding(_ percent: Double?, at now: Date = Date()) -> LoadHistory {
        guard let percent else { return self }
        if let last = points.last, now.timeIntervalSince(last.at) < Config.historySpacing { return self }
        let recent = points.filter { now.timeIntervalSince($0.at) <= Config.historyWindow }
        return LoadHistory(points: recent + [Point(at: now, percent: percent)])
    }

    /// Runs of points without a long silence between them, so time offline shows as a gap.
    var segments: [[Point]] {
        points.reduce(into: [[Point]]()) { result, point in
            if let last = result.last?.last, point.at.timeIntervalSince(last.at) <= Config.historyMaxGap {
                result[result.count - 1].append(point)
            } else {
                result.append([point])
            }
        }
    }
}
