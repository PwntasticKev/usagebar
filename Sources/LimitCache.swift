import Foundation

/// Remembers each provider's last limit reading, so a restart shows it (marked as old) instead of nothing.
enum LimitCache {
    static func save(_ snapshot: UsageSnapshot, for provider: Provider, in defaults: UserDefaults = .standard) {
        do {
            defaults.set(try JSONEncoder().encode(snapshot), forKey: key(provider))
        } catch {
            NSLog("UsageBar: could not save the last limit: \(error.localizedDescription)")
        }
    }

    /// Nil once that week has reset, because the old number no longer means anything.
    static func load(_ provider: Provider, now: Date = Date(), from defaults: UserDefaults = .standard) -> UsageSnapshot? {
        guard let data = defaults.data(forKey: key(provider)),
              let snapshot = try? JSONDecoder().decode(UsageSnapshot.self, from: data),
              let resets = snapshot.resetsAt, resets > now
        else { return nil }
        return snapshot
    }

    private static func key(_ provider: Provider) -> String { "lastLimit.\(provider.rawValue)" }
}
