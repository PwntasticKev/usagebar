import Foundation

enum Format {
    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    static func celsius(_ value: Double) -> String {
        "\(Int(value.rounded()))°"
    }

    /// "1d 4h", "4h 12m", "12m", or "now".
    static func countdown(until date: Date?, now: Date) -> String {
        guard let date else { return "—" }
        let total = Int(date.timeIntervalSince(now))
        guard total > 60 else { return "now" }
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    /// 5.62B, 16.5M, 840K, 12
    static func tokens(_ value: Int) -> String {
        let v = Double(value)
        switch v {
        case 1e9...: return String(format: "%.2fB", v / 1e9)
        case 1e6...: return String(format: "%.1fM", v / 1e6)
        case 1e3...: return String(format: "%.0fK", v / 1e3)
        default: return "\(value)"
        }
    }

    private static let wholeDollars: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.maximumFractionDigits = 0
        return f
    }()

    /// $1,563 for large amounts, $2.38 below $100.
    static func cost(_ value: Double) -> String {
        if value >= 100 { return wholeDollars.string(from: NSNumber(value: value)) ?? "$\(Int(value))" }
        return String(format: "$%.2f", value)
    }

    private static let shortReset: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE h:mm a"
        return f
    }()

    static func resetLine(_ date: Date?) -> String {
        guard let date else { return "reset unknown" }
        return "resets \(shortReset.string(from: date))"
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.dateFormat = format
        return f
    }

    private static let dayHourFormatter = formatter("EEE h a")
    private static let dayFormatter = formatter("EEE")

    /// "Sat 7 PM"
    static func dayHour(_ date: Date) -> String { dayHourFormatter.string(from: date) }
    /// "Sat"
    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }

    /// "45s", "5m", "1h 12m"
    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds)
        if total < 60 { return "\(total)s" }
        return total < 3600 ? "\(total / 60)m" : "\(total / 3600)h \(total % 3600 / 60)m"
    }

    private static let resetFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE MMM d, h:mm a"
        return f
    }()

    static func tooltip(name: String, snap: UsageSnapshot, now: Date, warning: String?) -> String {
        var lines = ["\(name) weekly: \(percent(snap.usedPercent)) used, \(percent(snap.leftPercent)) left"]
        if let resetsAt = snap.resetsAt {
            lines.append("Resets \(resetFormatter.string(from: resetsAt)) (in \(countdown(until: resetsAt, now: now)))")
        }
        if let pace = snap.elapsedFraction(now: now) {
            lines.append("Week elapsed: \(percent(pace * 100)) (white tick)")
        }
        if let detail = snap.detail { lines.append(detail) }
        lines.append("Source: \(snap.source)")
        if let warning { lines.append("⚠︎ Showing last value — \(warning)") }
        return lines.joined(separator: "\n")
    }

    // MARK: Disk

    private static func gb(_ bytes: Int64) -> Double { Double(bytes) / Config.bytesPerGB }

    /// Compact number and unit, split so the unit can be styled smaller: ("127", "G"), ("8.4", "G"), ("1.2", "T").
    static func gigabytesParts(_ bytes: Int64) -> (String, String) {
        let value = gb(bytes)
        if value >= 1000 { return (String(format: "%.1f", value / 1000), "T") }
        if value < 10 { return (String(format: "%.1f", value), "G") }
        return ("\(Int(value.rounded()))", "G")
    }

    /// Compact: "127G", "8.4G", "1.2T".
    static func gigabytesShort(_ bytes: Int64) -> String {
        let (number, unit) = gigabytesParts(bytes)
        return number + unit
    }

    /// Detail: "127 GB", "8.4 GB", "1.2 TB".
    static func gigabytes(_ bytes: Int64) -> String {
        let value = gb(bytes)
        if value >= 1000 { return String(format: "%.1f TB", value / 1000) }
        if value < 10 { return String(format: "%.1f GB", value) }
        return "\(Int(value.rounded())) GB"
    }

    /// Detail rate: "−40 GB/hr", "+3 GB/hr".
    static func rateLong(_ bytesPerHour: Double) -> String {
        "\(sign(bytesPerHour))\(Int(abs(bytesPerHour / Config.bytesPerGB).rounded())) GB/hr"
    }

    private static func sign(_ value: Double) -> String { value < 0 ? "\u{2212}" : "+" }

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    static func clockTime(_ date: Date) -> String { clock.string(from: date) }
}
