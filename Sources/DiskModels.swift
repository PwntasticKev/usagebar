import Foundation

/// Free and total space on the startup volume at one moment. Immutable value type.
struct DiskSnapshot: Equatable {
    let freeBytes: Int64
    let totalBytes: Int64
    let takenAt: Date

    /// Share of the disk still free (0...1). Reads like the usage bars: fill = what's left.
    var freeFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(freeBytes) / Double(totalBytes)))
    }

    var level: DiskLevel { DiskLevel(freeBytes: freeBytes) }
}

enum DiskLevel: Equatable {
    case normal, low, critical

    init(freeBytes: Int64) {
        let gb = Double(freeBytes) / Config.bytesPerGB
        if gb < Config.diskCriticalFreeGB {
            self = .critical
        } else if gb < Config.diskLowFreeGB {
            self = .low
        } else {
            self = .normal
        }
    }
}

enum DiskState: Equatable {
    case loading
    case ready(DiskSnapshot)
    case failed(String)

    var snapshot: DiskSnapshot? {
        if case .ready(let s) = self { return s }
        return nil
    }
}

enum DiskTrend {
    /// Change in free space in bytes per hour, measured across the samples in the trend window.
    /// Negative means the disk is filling. Nil until the samples span enough time to be meaningful.
    static func bytesPerHour(_ samples: [DiskSnapshot], now: Date) -> Double? {
        let recent = samples.filter { now.timeIntervalSince($0.takenAt) <= Config.diskTrendWindow }
        guard let first = recent.first, let last = recent.last else { return nil }
        let span = last.takenAt.timeIntervalSince(first.takenAt)
        guard span >= Config.diskTrendMinSpan else { return nil }
        return Double(last.freeBytes - first.freeBytes) / (span / 3600)
    }

    /// Returns a new sample list with `sample` appended and anything older than the window dropped.
    static func appending(_ sample: DiskSnapshot, to samples: [DiskSnapshot]) -> [DiskSnapshot] {
        let kept = samples.filter { sample.takenAt.timeIntervalSince($0.takenAt) <= Config.diskTrendWindow }
        return kept + [sample]
    }
}
