import AppKit

/// Where the Dock's visible bar is. macOS has no public API for its horizontal extent (`visibleFrame` only
/// gives the height), so this asks HIServices. It needs no permissions, and is looked up at runtime so a
/// macOS release without it just means "unknown".
enum DockGeometry {
    private typealias GetRect = @convention(c) (UnsafeMutablePointer<CGRect>) -> Void

    private static let getRect: GetRect? = {
        let path = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        guard let handle = dlopen(path, RTLD_LAZY), let symbol = dlsym(handle, "CoreDockGetRect") else {
            NSLog("UsageBar: CoreDockGetRect unavailable; the widget will sit above the Dock")
            return nil
        }
        return unsafeBitCast(symbol, to: GetRect.self)
    }()

    /// The Dock bar in AppKit (bottom-left origin) coordinates, or nil when unknown.
    static func currentRect(primaryScreenHeight: CGFloat) -> CGRect? {
        var rect = CGRect.zero
        // It returns no usable status; a rect left empty means failure.
        getRect?(&rect)
        guard !rect.isEmpty else { return nil }
        return CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}

/// Where the widget goes so it never covers the Dock. Pure value, computed from screen and Dock geometry.
struct Placement: Equatable {
    /// Bottom-left corner of the card.
    let origin: CGPoint
    /// Widest the compact card may be.
    let widthLimit: CGFloat
    /// Height the hover detail must start at to clear the Dock; nil when it fits beside it.
    let detailFloor: CGFloat?

    static func compute(screen: CGRect, visible: CGRect, dock: CGRect?, minCardWidth: CGFloat, detailWidth: CGFloat) -> Placement {
        let margin = Layout.screenMargin
        // visible.minX clears a Dock on the left edge of the screen.
        let corner = CGPoint(x: visible.minX + margin, y: screen.minY + margin)
        let fullWidth = visible.width - margin * 2
        let bottomInset = visible.minY - screen.minY
        let aboveDock = Placement(
            origin: CGPoint(x: corner.x, y: visible.minY + margin), widthLimit: fullWidth, detailFloor: nil
        )

        guard let dock, dock.intersects(screen), dock.width > dock.height else {
            // No bottom Dock here, or its width is unknown: the strip it reserves tells the two apart.
            return dock == nil && bottomInset > margin
                ? aboveDock
                : Placement(origin: corner, widthLimit: fullWidth, detailFloor: nil)
        }
        let gap = dock.minX - margin - corner.x
        guard gap >= minCardWidth else {
            let y = max(visible.minY, dock.maxY) + margin
            return Placement(origin: CGPoint(x: corner.x, y: y), widthLimit: fullWidth, detailFloor: nil)
        }
        let detailFits = gap >= detailWidth + Layout.horizontalPadding * 2
        return Placement(
            origin: corner, widthLimit: min(gap, fullWidth), detailFloor: detailFits ? nil : dock.maxY + margin
        )
    }
}
