import Foundation

enum DiskReader {
    /// Reads free space the way Finder reports it: includes space macOS can purge on demand
    /// (caches, local snapshots), so the number matches what you'd see in Finder or About This Mac.
    static func read(now: Date = Date()) -> Result<DiskSnapshot, DiskReadError> {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        // URLs cache resource values, and only the main run loop clears that cache. This runs on a
        // background task, so without clearing it every read would repeat the first one.
        var volume = Config.diskVolume
        volume.removeAllCachedResourceValues()
        do {
            let values = try volume.resourceValues(forKeys: keys)
            guard let free = values.volumeAvailableCapacityForImportantUsage,
                  let total = values.volumeTotalCapacity, total > 0
            else {
                return .failure(.unavailable)
            }
            return .success(DiskSnapshot(freeBytes: free, totalBytes: Int64(total), takenAt: now))
        } catch {
            return .failure(.system(error.localizedDescription))
        }
    }
}

enum DiskReadError: LocalizedError, Equatable {
    case unavailable
    case system(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "macOS did not report disk capacity"
        case .system(let message): return "Could not read disk: \(message)"
        }
    }
}
