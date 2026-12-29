import SwiftUI

struct DiskIcon: View {
    var size: CGFloat = Layout.iconSize

    var body: some View {
        Image(systemName: "internaldrive")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(Palette.disk)
            .frame(width: size + 3)
    }
}

/// Free space at the end of a computer's row: drive icon, then the number with a small, dim unit.
struct DiskCell: View {
    let state: DiskState
    let metrics: CompactMetrics

    var body: some View {
        HStack(spacing: Layout.metricItemSpacing) {
            if metrics.showsMetricIcons {
                Image(systemName: "internaldrive")
                    .font(.system(size: Layout.metricIconSize, weight: .medium))
                    .foregroundStyle(Palette.systemLabel)
                    .frame(width: Layout.metricIconWidth)
            }
            valueText
                .lineLimit(1)
                .minimumScaleFactor(Layout.minTextScale)
                .frame(width: Layout.diskValueWidth, alignment: .trailing)
        }
    }

    private var valueText: Text {
        let numberFont = Font.system(size: Layout.percentFontSize, weight: .medium).monospacedDigit()
        switch state {
        case .loading:
            return Text("…").font(numberFont).foregroundColor(.white)
        case .failed:
            return Text("!").font(numberFont).foregroundColor(Palette.amber)
        case .ready(let snap):
            let (number, unit) = Format.gigabytesParts(snap.freeBytes)
            return Text(number).font(numberFont).foregroundColor(snap.level.textColor)
                + Text(unit).font(.system(size: Layout.resetFontSize)).foregroundColor(Palette.systemLabel)
        }
    }
}

extension DiskLevel {
    var textColor: Color {
        switch self {
        case .critical: return Palette.danger
        case .low: return Palette.amber
        case .normal: return .white
        }
    }
}
