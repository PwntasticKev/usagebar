import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let usage = UsageStore()
    private let stats = StatsStore()
    private let disk = DiskStore()
    private let system = SystemStore()
    private let remote = RemoteStore()
    private let activity = ActivityStore()
    private let panelState = PanelState()
    private var panel: FloatingPanel?
    private var screenObserver: NSObjectProtocol?
    private var hoverWork: DispatchWorkItem?
    private var statsObserver: AnyCancellable?
    private var contentObservers: [AnyCancellable] = []
    private var widthObserver: AnyCancellable?
    private var dockTimer: Timer?
    private var isAnimating = false
    private var terminateSignal: DispatchSourceSignal?

    /// Double-clicking the app while it's already running brings the widget to the current desktop.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.showOnActiveSpace()
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let host = InteractiveHostingView(rootView: RootView(
            usage: usage, stats: stats, disk: disk, system: system, remote: remote, activity: activity,
            panel: panelState
        ))
        host.sizingOptions = [.intrinsicContentSize]  // Report content size only; we size/position the window ourselves.
        host.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        host.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        host.onClick = { [weak self] in self?.openFromClick() ?? false }

        let placement = currentPlacement()
        let panel = FloatingPanel(content: host, anchor: placement.origin)
        panel.orderFrontRegardless()
        self.panel = panel

        // Re-anchor when displays are plugged in/out or resolution changes.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updatePlacement()
                self?.panel?.pinToCorner(animated: false)
            }
        }
        // The optional width cap can change while running (`defaults write ... compactWidth`).
        widthObserver = UserDefaults.standard.publisher(for: \.compactWidth)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updatePlacement() }
        updatePlacement()
        let dockTimer = Timer(timeInterval: Config.dockRefreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updatePlacement() }
        }
        dockTimer.tolerance = Config.dockRefreshInterval / 4
        RunLoop.main.add(dockTimer, forMode: .common)
        self.dockTimer = dockTimer
        // Stats can arrive after the panel settled open (first scan); refit so the card isn't clipped.
        statsObserver = stats.$stats.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refitIfSettledOpen() }
        }
        // Compact content can change size (a value appears, an error shows); refit so the card is never clipped.
        contentObservers = [
            usage.objectWillChange.eraseToAnyPublisher(), disk.objectWillChange.eraseToAnyPublisher(),
            activity.objectWillChange.eraseToAnyPublisher(), remote.objectWillChange.eraseToAnyPublisher(),
        ]
            .map { $0.sink { [weak self] _ in DispatchQueue.main.async { self?.refitIfSettled() } } }
        usage.start()
        stats.start()
        disk.start()
        system.start()
        remote.start()
        quitCleanlyOnTerminate()
    }

    /// launchd and the install script stop the app with SIGTERM, which skips applicationWillTerminate
    /// and would leave the ssh connection running. Route it through a normal quit.
    private func quitCleanlyOnTerminate() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminateSignal = source
    }

    func applicationWillTerminate(_ notification: Notification) {
        remote.stop()
    }

    private func currentPlacement() -> Placement {
        guard let screen = NSScreen.screens.first ?? NSScreen.main else {
            return Placement(
                origin: CGPoint(x: Layout.screenMargin, y: Layout.screenMargin),
                widthLimit: .greatestFiniteMagnitude, detailFloor: nil
            )
        }
        return Placement.compute(
            screen: screen.frame,
            visible: screen.visibleFrame,
            dock: DockGeometry.currentRect(primaryScreenHeight: screen.frame.height),
            minCardWidth: CompactMetrics.minimumWidth,
            detailWidth: isSmallScreen ? Layout.smallDetailWidth : Layout.detailWidth
        )
    }

    private var isSmallScreen: Bool {
        (NSScreen.screens.first ?? NSScreen.main).map { $0.frame.width < Config.smallScreenWidth } ?? false
    }

    /// Keeps the card out of the Dock's way, and no wider than the user's compactWidth setting.
    /// Waits for a running expand/collapse to finish; the timer picks it up after.
    private func updatePlacement() {
        guard !isAnimating, let panel else { return }
        let placement = currentPlacement()
        let preferred = CGFloat(UserDefaults.standard.compactWidth)
        let small = isSmallScreen
        let available = small ? min(Layout.smallCompactWidth, placement.widthLimit) : placement.widthLimit
        let limit = preferred > 0 ? min(preferred, available) : available
        let compactTop = placement.origin.y + Layout.compactCardHeight
        let gap = placement.detailFloor.map { max(Layout.screenMargin, $0 - compactTop) }
        guard panelState.widthLimit != limit || panelState.detailGap != gap || panel.anchor != placement.origin
            || panelState.isSmallScreen != small
        else { return }
        panelState.widthLimit = limit
        panelState.detailGap = gap
        panelState.isSmallScreen = small
        panel.anchor = placement.origin
        DispatchQueue.main.async { [weak self] in self?.refitIfSettled() }
    }

    private func hoverChanged(_ inside: Bool) {
        hoverWork?.cancel()
        // Passing over the widget on the way to the Dock must not open it.
        let delay = inside ? openDelay : Config.collapseDelay
        let work = DispatchWorkItem { [weak self] in self?.setExpanded(inside) }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private var openDelay: TimeInterval {
        let custom = UserDefaults.standard.double(forKey: Config.hoverDelayKey)
        return custom > 0 ? custom : Config.hoverDelay
    }

    /// Clicking the closed widget opens it without the wait.
    private func openFromClick() -> Bool {
        guard !panelState.expanded else { return false }
        hoverWork?.cancel()
        setExpanded(true)
        return true
    }

    /// The window is first grown (invisibly — it's transparent) to a canvas big enough for the expanded card,
    /// then SwiftUI animates the card itself. Once the animation settles the window is trimmed to fit.
    func setExpanded(_ expanded: Bool) {
        guard panelState.expanded != expanded else { return }
        if expanded {
            stats.refreshIfStale()
            activity.start()
            panel?.growToCanvas()
        } else {
            activity.stop()
        }
        isAnimating = true
        withAnimation(expanded ? Motion.expand : Motion.collapse) {
            panelState.expanded = expanded
        } completion: { [weak self] in
            // Completion runs inside SwiftUI's layout pass, where fittingSize reads as zero. Defer it.
            DispatchQueue.main.async { self?.settleWindow() }
        }
    }

    /// Trims the window to the card and collapses if the pointer is no longer over it.
    private func settleWindow() {
        isAnimating = false
        guard let panel else { return }
        panel.pinToCorner(animated: false)
        if panelState.expanded, !panel.frame.contains(NSEvent.mouseLocation) {
            hoverChanged(false)
        }
    }

    /// Refits the window to the card whenever no expand/collapse animation is running.
    private func refitIfSettled() {
        guard !isAnimating else { return }
        panel?.pinToCorner(animated: false)
    }

    private func refitIfSettledOpen() {
        guard panelState.expanded, !isAnimating else { return }
        panel?.pinToCorner(animated: false)
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        if let updated = usage.lastUpdated {
            let title = "Updated \(DateFormatter.localizedString(from: updated, dateStyle: .none, timeStyle: .short))"
            let info = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            info.isEnabled = false
            menu.addItem(info)
            menu.addItem(.separator())
        }
        menu.addItem(item("Refresh Now", #selector(refreshNow)))
        menu.addItem(item("Open Claude Usage", #selector(openClaude)))
        menu.addItem(item("Open Codex Usage", #selector(openCodex)))
        if disk.canRunJanitor {
            menu.addItem(.separator())
            menu.addItem(item("Run Storage Janitor Now", #selector(runJanitor)))
            menu.addItem(item("Open Janitor Log", #selector(openJanitorLog)))
        }
        menu.addItem(.separator())
        menu.addItem(item("Quit UsageBar", #selector(quit)))
        return menu
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }

    @objc private func refreshNow() {
        usage.refresh()
        stats.refresh()
        disk.refresh()
        system.sample()
        remote.refresh()
    }

    @objc private func runJanitor() { disk.runJanitor() }
    @objc private func openJanitorLog() { NSWorkspace.shared.open(Config.janitorLogFile) }

    @objc private func openClaude() { NSWorkspace.shared.open(Config.claudeWebUsageURL) }
    @objc private func openCodex() { NSWorkspace.shared.open(Config.codexWebUsageURL) }
    @objc private func quit() { NSApp.terminate(nil) }
}

extension UserDefaults {
    /// KVO-observable accessor; the property name must match Config.compactWidthKey.
    @objc dynamic var compactWidth: Double { double(forKey: Config.compactWidthKey) }
}
