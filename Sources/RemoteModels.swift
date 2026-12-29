import Foundation

/// A second computer to watch over SSH. Set with `defaults write`, never stored in the code.
struct RemoteMachine: Equatable {
    let host: String
    let name: String

    static func configured(in defaults: UserDefaults = .standard) -> RemoteMachine? {
        let host = (defaults.string(forKey: Config.remoteHostKey) ?? "").trimmingCharacters(in: .whitespaces)
        // A leading dash would be read by ssh as an option.
        guard !host.isEmpty, !host.hasPrefix("-") else { return nil }
        let name = (defaults.string(forKey: Config.remoteNameKey) ?? "").trimmingCharacters(in: .whitespaces)
        return RemoteMachine(host: host, name: name.isEmpty ? host : name)
    }
}

/// Connection state of the remote machine. Old readings are never shown as if they were current.
enum RemoteState: Equatable {
    case connecting
    case online(SystemSnapshot)
    case offline(lastSeen: Date?)

    var snapshot: SystemSnapshot {
        if case .online(let snapshot) = self { return snapshot }
        return .empty
    }

    var isOffline: Bool {
        if case .offline = self { return true }
        return false
    }
}

/// One line from the remote script: "usagebar <cpu %> <memory %> <celsius>", with "-" for a missing value.
enum RemoteLine {
    static let prefix = "usagebar"

    static func parse(_ line: String) -> SystemSnapshot? {
        let parts = line.split(whereSeparator: \.isWhitespace)
        guard parts.count == 4, parts[0] == prefix else { return nil }
        let snapshot = SystemSnapshot(
            cpuPercent: value(parts[1], in: 0...100),
            memoryPercent: value(parts[2], in: 0...100),
            cpuCelsius: value(parts[3], in: 1...150)
        )
        return snapshot == .empty ? nil : snapshot
    }

    private static func value(_ text: Substring, in range: ClosedRange<Double>) -> Double? {
        Double(text).flatMap { range.contains($0) ? $0 : nil }
    }
}

/// Everything the remote script can send.
enum RemoteMessage: Equatable {
    case sample(SystemSnapshot)
    case activity(RemoteActivity)

    static let activityPrefix = "usagebar-activity"

    static func parse(_ line: String) -> RemoteMessage? {
        guard line.hasPrefix(activityPrefix + " ") else { return RemoteLine.parse(line).map(RemoteMessage.sample) }
        let json = Data(line.dropFirst(activityPrefix.count + 1).utf8)
        do {
            return .activity(try JSONDecoder().decode(RemoteActivity.self, from: json))
        } catch {
            NSLog("UsageBar: unreadable activity from the second computer: \(error)")
            return nil
        }
    }
}
