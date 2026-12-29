import Foundation
import SwiftUI

/// Central constants. No magic numbers elsewhere.
enum Config {
    static let refreshInterval: TimeInterval = 60
    static let requestTimeout: TimeInterval = 15
    static let weekSeconds: TimeInterval = 7 * 24 * 60 * 60

    static let claudeKeychainService = "Claude Code-credentials"
    static let claudeUsageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    static let claudeOAuthBeta = "oauth-2025-04-20"
    static let claudeWebUsageURL = URL(string: "https://claude.ai/settings/usage")!

    static let codexHome = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex")
    static let codexAuthFile = codexHome.appendingPathComponent("auth.json")
    static let codexSessionsDir = codexHome.appendingPathComponent("sessions")
    static let codexUsageURL = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    static let codexWebUsageURL = URL(string: "https://chatgpt.com/codex/settings/usage")!
    static let codexLogTailBytes = 512 * 1024

    static let userAgent = "UsageBar/1.0"

    // Local token/cost stats (parsed from session logs).
    static let claudeProjectsDir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects")
    static let statsRangeDays = 7
    static let statsRefreshInterval: TimeInterval = 300
    static let statsStaleAfter: TimeInterval = 60
    static let scanChunkSize = 16 * 1024 * 1024
    static let topModelCount = 3

    // Model pricing: T3 Code's cached LiteLLM table first, then our own cached download.
    static let t3RatesFile = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent(".t3/userdata/usage-model-rates.json")
    static let ratesCacheFile = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("UsageBar/model-rates.json")
    static let ratesDownloadURL = URL(
        string: "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json"
    )!
    static let ratesMaxAge: TimeInterval = 7 * 24 * 60 * 60

    /// The pointer must rest on the widget this long before it opens. A click opens it at once.
    /// `defaults write io.github.pwntastickev.usagebar hoverDelay -float 1`
    static let hoverDelay: TimeInterval = 0.7
    static let hoverDelayKey = "hoverDelay"
    static let collapseDelay: TimeInterval = 0.3
    /// Main displays narrower than this (laptop screens) get the small widget and panel.
    static let smallScreenWidth: CGFloat = 1600
    /// How often to check whether the Dock grew, shrank or moved (it posts no notification).
    static let dockRefreshInterval: TimeInterval = 1

    // Disk space (startup volume). GB here are decimal, matching Finder.
    static let diskVolume = URL(fileURLWithPath: "/")
    static let diskRefreshInterval: TimeInterval = 60
    static let bytesPerGB: Double = 1_000_000_000
    static let diskLowFreeGB: Double = 60
    static let diskCriticalFreeGB: Double = 25
    /// Trend is measured over this window, and only once samples span at least diskTrendMinSpan.
    static let diskTrendWindow: TimeInterval = 60 * 60
    static let diskTrendMinSpan: TimeInterval = 10 * 60
    /// Below this rate (either way) the hover panel calls the disk "steady".
    static let diskSteadyBytesPerHour: Double = 1 * bytesPerGB

    // Optional hourly cleanup job. Shown only when its log exists; run via its LaunchAgent.
    static let janitorLogFile = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/Logs/storage-janitor.log")
    static let janitorLaunchLabel = "local.storage-janitor"
    static let janitorLaunchAgent = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/LaunchAgents/\(janitorLaunchLabel).plist")
    static let janitorLogTailBytes: UInt64 = 16 * 1024

    // CPU and memory (whole machine). Bars and numbers turn amber, then red, at these levels.
    static let systemRefreshInterval: TimeInterval = 2.5
    static let loadHighPercent: Double = 70
    static let loadCriticalPercent: Double = 90
    // Hottest point on the chip. Apple Silicon starts slowing itself down at a little over 100°C.
    static let temperatureHighCelsius: Double = 90
    static let temperatureCriticalCelsius: Double = 100

    // Optional second computer, read over SSH (Windows only).
    // `defaults write io.github.pwntastickev.usagebar remoteHost user@host`
    static let remoteHostKey = "remoteHost"
    static let remoteNameKey = "remoteName"
    static let remoteSampleSeconds = 4
    static let remoteSessionMinutes = 60
    static let remoteCheckInterval: TimeInterval = 3
    /// No reading for this long means offline.
    static let remoteStaleAfter: TimeInterval = 20
    static let remoteRetryDelay: TimeInterval = 30
    static let remoteMaxLineBytes = 16_384
    /// Busy apps and CI jobs are sent with every fifth reading (about 20 seconds).
    static let remoteActivityEvery = 5

    static let activityMonitorApp = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
    // Hover panel: busiest apps and the CPU chart.
    static let activityRefreshInterval: TimeInterval = 4
    static let activityAppCount = 5
    static let activityMinPercent: Double = 0.5
    static let historyWindow: TimeInterval = 15 * 60
    static let historySpacing: TimeInterval = 10
    static let historyMaxGap: TimeInterval = 60
    /// Too little of the week has passed before this to say where a limit is heading.
    static let outlookMinElapsed = 0.05

    /// Optional cap on the compact card's width, in points (0 = natural width).
    /// `defaults write io.github.pwntastickev.usagebar compactWidth -float 220`
    static let compactWidthKey = "compactWidth"
}

enum Layout {
    static let cornerRadius: CGFloat = 8
    static let screenMargin: CGFloat = 8
    /// Flexible bars shrink from max to min as the card narrows.
    static let maxBarWidth: CGFloat = 38
    static let minBarWidth: CGFloat = 20
    static let barHeight: CGFloat = 4
    static let iconSize: CGFloat = 9
    static let percentWidth: CGFloat = 26
    static let resetWidth: CGFloat = 27
    static let percentFontSize: CGFloat = 9.5
    static let resetFontSize: CGFloat = 8
    static let rowSpacing: CGFloat = 4
    /// Gap between items inside a compact row.
    static let itemSpacing: CGFloat = 4
    /// Fixed compact row height so the card's size never depends on text metrics.
    static let rowHeight: CGFloat = 12
    static let compactCardHeight = rowHeight * 2 + rowSpacing + verticalPadding * 2
    /// Fits "999G".
    static let diskValueWidth: CGFloat = 28
    static let columnGap: CGFloat = 6
    static let horizontalPadding: CGFloat = 8
    // Tight tier: used only when the card can't fit otherwise.
    static let tightItemSpacing: CGFloat = 3
    static let tightColumnGap: CGFloat = 4
    static let tightHorizontalPadding: CGFloat = 6
    // Machine rows: computer icon, then CPU, memory and temperature cells.
    static let machineIconWidth: CGFloat = 14
    static let metricIconSize: CGFloat = 8
    static let metricIconWidth: CGFloat = 11
    static let metricItemSpacing: CGFloat = 3
    static let metricGap: CGFloat = 7
    static let tightMetricGap: CGFloat = 4
    /// How far a label or value may shrink so three digits ("100%", "104°") are never cut off.
    static let minTextScale: CGFloat = 0.65
    /// Fits "100°".
    static let temperatureWidth: CGFloat = 22
    static let verticalPadding: CGFloat = 6
    static let detailWidth: CGFloat = 408
    static let smallDetailWidth: CGFloat = 236
    /// Cap on a small screen: numbers and icons, no bars.
    static let smallCompactWidth: CGFloat = 290
    static let chartHeight: CGFloat = 48
    static let loadChartHeight: CGFloat = 26
    static let detailSpacing: CGFloat = 10
    static let detailIconWidth: CGFloat = 14
    static let detailIconGap: CGFloat = 5
    static let detailRowSpacing: CGFloat = 4
    static let detailFontSize: CGFloat = 10
    static let detailSmallFontSize: CGFloat = 9
    static let headlineFontSize: CGFloat = 17
    /// Upper bound for the expanded card; the window briefly takes this size while animating.
    static let expandedCanvas = CGSize(width: 440, height: 620)
}

enum Motion {
    static let expand = Animation.smooth(duration: 0.32)
    static let collapse = Animation.smooth(duration: 0.22)
}

enum Palette {
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    static let codex = Color(red: 0.36, green: 0.78, blue: 0.62)
    static let danger = Color(red: 0.94, green: 0.33, blue: 0.31)
    static let warning = Color(red: 0.95, green: 0.72, blue: 0.30)
    static let disk = Color(red: 0.50, green: 0.64, blue: 0.88)
    static let columnDivider = Color.white.opacity(0.08)
    static let track = Color.white.opacity(0.12)
    static let paceTick = Color.white.opacity(0.6)
    /// Secondary text in the hover panel; readable at small sizes on the solid card.
    static let detailNote = Color.white.opacity(0.6)
    static let resetText = Color.white.opacity(0.35)
    static let systemLabel = Color.white.opacity(0.45)
    /// Attention yellow: stale usage values and high CPU, memory or temperature.
    static let amber = Color.yellow
    static let background = Color(red: 0.07, green: 0.09, blue: 0.12).opacity(0.94)
    /// Fully solid while expanded so the detail text is easy to read over busy windows.
    static let expandedBackground = Color(red: 0.07, green: 0.09, blue: 0.12)
    /// Bar turns red when this much (or less) of the week's allowance is left.
    static let dangerLeftPercent: Double = 10
}
