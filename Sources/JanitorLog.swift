import Foundation

/// The most recent run of an optional hourly cleanup job that writes lines like:
///   2026-12-01 15:50:48 start (apply), 167 GB free
///   2026-12-01 15:51:34 end, 169 GB free (was 167 GB)
/// The widget works without it; the janitor line only shows when the log exists.
struct JanitorRun: Equatable {
    let startedAt: Date?
    let endedAt: Date?
    /// GB freed by the run (end minus start). Nil while running or when the log has no figures.
    let freedGB: Int?

    var isRunning: Bool { startedAt != nil && endedAt == nil }
}

enum JanitorLog {
    private static let timestamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    /// Reads the tail of the log file. Nil when the janitor isn't set up or the file can't be read.
    static func latestRun(at url: URL = Config.janitorLogFile) -> JanitorRun? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        do {
            let size = try handle.seekToEnd()
            try handle.seek(toOffset: size > Config.janitorLogTailBytes ? size - Config.janitorLogTailBytes : 0)
            guard let data = try handle.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }
            return parse(text)
        } catch {
            NSLog("UsageBar: could not read janitor log: \(error.localizedDescription)")
            return nil
        }
    }

    /// Finds the last "start" line and the "end" line that follows it, if any.
    static func parse(_ text: String) -> JanitorRun? {
        let lines = text.split(separator: "\n").map(String.init)
        guard let startIndex = lines.lastIndex(where: { body(of: $0)?.hasPrefix("start") == true }) else {
            return nil
        }
        let startLine = lines[startIndex]
        let endLine = lines[(startIndex + 1)...].first { body(of: $0)?.hasPrefix("end") == true }
        let freed = endLine.flatMap { line -> Int? in
            let numbers = gbFigures(in: line)
            guard numbers.count == 2 else { return nil }
            return numbers[0] - numbers[1]
        }
        return JanitorRun(startedAt: date(of: startLine), endedAt: endLine.flatMap(date(of:)), freedGB: freed)
    }

    private static func date(of line: String) -> Date? {
        guard line.count >= 19 else { return nil }
        return timestamp.date(from: String(line.prefix(19)))
    }

    /// The message after the timestamp, or nil when the line doesn't start with one.
    private static func body(of line: String) -> String? {
        guard date(of: line) != nil else { return nil }
        return String(line.dropFirst(20))
    }

    /// Integers that precede " GB" in a line, in order ("169 GB free (was 167 GB)" -> [169, 167]).
    private static func gbFigures(in line: String) -> [Int] {
        let words = line.split(separator: " ")
        return words.indices.compactMap { i in
            guard i + 1 < words.count, words[i + 1].hasPrefix("GB") else { return nil }
            return Int(words[i].trimmingCharacters(in: CharacterSet(charactersIn: "(")))
        }
    }
}
