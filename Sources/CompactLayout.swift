import CoreGraphics

/// How much the compact card gives up to fit a narrower width, in order:
/// shrink the bars, then drop the reset countdowns, then tighten gaps, then drop the bars,
/// then drop the CPU, memory, temperature and disk icons (the numbers keep their order).
enum CompactTier: Equatable, CaseIterable {
    case full, hideReset, tight, numbers, minimal
}

/// Sizes for the compact card at one width. Pure value, so the layout never depends on text metrics
/// and the card never wraps or overflows.
struct CompactMetrics: Equatable {
    let tier: CompactTier
    /// Width of every flexible bar (usage, CPU and memory).
    let barWidth: CGFloat
    /// False when no computer shown has readable sensors, so no room is wasted on them.
    let hasTemperature: Bool

    var showsReset: Bool { tier == .full }
    var showsBars: Bool { tier != .numbers && tier != .minimal }
    var showsMetricIcons: Bool { tier != .minimal }
    private var isTight: Bool { tier == .tight || !showsBars }
    var itemSpacing: CGFloat { isTight ? Layout.tightItemSpacing : Layout.itemSpacing }
    var metricGap: CGFloat { isTight ? Layout.tightMetricGap : Layout.metricGap }
    var columnGap: CGFloat { isTight ? Layout.tightColumnGap : Layout.columnGap }
    var horizontalPadding: CGFloat { isTight ? Layout.tightHorizontalPadding : Layout.horizontalPadding }

    /// The widest layout that fits `width`: bars grow up to their max, and each tier is tried in order.
    /// Below `minimumWidth` the card simply stops shrinking.
    static func fitting(width: CGFloat, hasTemperature: Bool) -> CompactMetrics {
        for tier in [CompactTier.full, .hideReset, .tight] {
            // Whole points only: fractions get rounded up on screen and can push the card a point too wide.
            let bar = ((width - fixedWidth(tier, hasTemperature: hasTemperature)) / CGFloat(flexibleBarCount)).rounded(.down)
            if bar >= Layout.minBarWidth {
                return CompactMetrics(tier: tier, barWidth: min(bar, Layout.maxBarWidth), hasTemperature: hasTemperature)
            }
        }
        let numbersFit = width >= fixedWidth(.numbers, hasTemperature: hasTemperature)
        return CompactMetrics(tier: numbersFit ? .numbers : .minimal, barWidth: 0, hasTemperature: hasTemperature)
    }

    /// Narrowest the card can get: every value, no bars.
    static let minimumWidth = fixedWidth(.minimal, hasTemperature: true)

    /// Total card width for these metrics. Mirrors the view tree in BarView/SystemView.
    var cardWidth: CGFloat { Self.fixedWidth(tier, hasTemperature: hasTemperature) + CGFloat(Self.flexibleBarCount) * barWidth }

    /// Width of the hover detail when it shares a card with the compact rows: fills the card.
    func sharedDetailWidth(small: Bool) -> CGFloat {
        max(small ? Layout.smallDetailWidth : Layout.detailWidth, cardWidth - horizontalPadding * 2)
    }

    /// Width of a machine's CPU, memory, temperature and disk cells together.
    var metricsWidth: CGFloat {
        let icon = showsMetricIcons ? Layout.metricIconWidth + Layout.metricItemSpacing : 0
        let bar = showsBars ? barWidth + Layout.metricItemSpacing : 0
        let load = icon + bar + Layout.percentWidth
        let temperature = hasTemperature ? metricGap + icon + Layout.temperatureWidth : 0
        let disk = metricGap + icon + Layout.diskValueWidth
        return load * 2 + metricGap + temperature + disk
    }

    /// One in the usage column; CPU and memory in the machines column.
    private static let flexibleBarCount = 3

    private static func fixedWidth(_ tier: CompactTier, hasTemperature: Bool) -> CGFloat {
        let m = CompactMetrics(tier: tier, barWidth: 0, hasTemperature: hasTemperature)
        let s = m.itemSpacing
        let icon = Layout.iconSize + 3
        let reset = m.showsReset ? s + Layout.resetWidth : 0
        let barGap = m.showsBars ? s : 0
        let usageColumn = icon + s + barGap + Layout.percentWidth + reset
        let divider = m.columnGap * 2 + 1
        let machinesColumn = Layout.machineIconWidth + m.metricGap + m.metricsWidth
        return m.horizontalPadding * 2 + usageColumn + divider + machinesColumn
    }
}
