import AppKit
import OSLog
import SwiftUI

@MainActor
final class StackBar {
    private var pills: [ZoneID: StackPill] = [:]
    private var visible: [ZoneID: StackSnapshot] = [:]
    /// A tab being dragged to another zone (one at a time, from any stack). The app sets its callbacks.
    let lift = TabLift()
    private var badgeTimer: Timer?
    private var badgePIDs: Set<pid_t> = []
    private var badgeRequest: UUID?
    private var badges: Set<pid_t> = []
    private let readBadges: (Set<pid_t>, @escaping @MainActor @Sendable (Set<pid_t>) -> Void) -> Void
    /// The stack whose pill is taking keystrokes (the stack picker), if any.
    private var pickingZone: ZoneID?

    var isPicking: Bool { pickingZone != nil }
    /// Pill or Tab bar. Set by the app from `StackStylePreference`; changing it rebuilds every panel.
    var style = StackStylePreference.current {
        didSet { if style != oldValue { resetPanel() } }
    }
    /// The pill's and the strip's style button: flips the global setting.
    var onToggleStyle: () -> Void = {}
    /// Right-click on a tab: the window, and where to show the menu (view and point in it).
    var onTabMenu: ((ZoneID, WindowID, NSView, NSPoint) -> Void)?
    /// The × on a tab: close that window.
    var onCloseWindow: ((ZoneID, WindowID) -> Void)?
    /// A tab's right-click menu is open: pills keep their size and the panels are left as they are, so
    /// the menu isn't taken away while the pointer moves to it.
    var isShowingMenu = false {
        didSet { for pill in pills.values { pill.menuOpen = isShowingMenu } }
    }

    /// Reads the window each stack's tabs sit above (`WindowController.tabAnchors`), then calls back with
    /// them; set by the app.
    var readAnchors: ((@escaping @MainActor @Sendable ([ZoneID: StackCover.TabAnchor]) -> Void) -> Void)?
    private var mouseUpMonitor: Any?
    private var orderRequest: UUID?
    /// The clear layer under a pill a finger opened: a tap anywhere else closes that pill (`TouchCatcher`).
    private let catcher = TouchCatcher()
    /// Sound: the Core Audio monitor (macOS 14.2 and later) while tabs are shown, the processes it last
    /// reported, and the apps among the tabs that are playing.
    private var audio: AnyObject?
    private var audioProcesses: [AudioOwners.Process] = []
    private var playing: Set<pid_t> = []

    init(readBadges: @escaping (Set<pid_t>, @escaping @MainActor @Sendable (Set<pid_t>) -> Void) -> Void) {
        self.readBadges = readBadges
        catcher.onHit = { [weak self] point, how, layer in self?.tappedElsewhere(at: point, how: how, layer: layer) }
        Logger(subsystem: "com.multisway.app", category: "Touch")
            .notice("touch: at launch, a touch screen is \(TouchScreens.connected ? "connected: still pills take touches" : "not connected", privacy: .public)")
        // A touch screen connected or gone: collapsed pills take touches, or work as before (`TouchScreens`).
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.touchScreensChanged() }
        }
    }

    private func touchScreensChanged() {
        guard TouchScreens.refresh() else { return }
        Logger(subsystem: "com.multisway.app", category: "Touch")
            .notice("touch: a touch screen is \(TouchScreens.connected ? "connected: still pills take touches" : "no longer connected", privacy: .public)")
        for pill in pills.values { pill.touchScreensChanged() }
    }

    /// Puts each panel directly above its stack's anchor window (`StackCover.tabAnchor`).
    func order(_ anchors: [ZoneID: StackCover.TabAnchor]) {
        for (zone, pill) in pills where visible[zone] != nil && zone != pickingZone {
            pill.order(above: anchors[zone])
        }
        resolveOverlaps()
    }

    /// Stacks whose tab bars or pills overlap show only the one whose selected window is in front; the
    /// others are hidden (in place, see-through to clicks) until their window comes forward or they no
    /// longer overlap. A stack spanning two zones and a stack in one of them both put their tab bar along
    /// the same top edge, where no window covers either: ordering alone left the one behind showing
    /// through the translucent one in front. Runs after every re-order and refresh; reads the window list
    /// only when two shown panels overlap.
    func resolveOverlaps() {
        let shown = visible.keys.compactMap { zone -> (pill: StackPill, frame: CGRect)? in
            guard let pill = pills[zone], pill.isVisible, zone != pickingZone else { return nil }
            return (pill, pill.drawnFrame)
        }
        let overlapping = shown.indices.contains { i in
            shown.indices.contains { j in
                j > i && { let o = shown[i].frame.intersection(shown[j].frame); return !o.isNull && o.width > 1 && o.height > 1 }()
            }
        }
        guard overlapping else {
            for item in shown { item.pill.setCovered(false) }
            return
        }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var rank: [CGWindowID: Int] = [:]
        for (index, info) in list.enumerated() {
            if let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value { rank[number] = index }
        }
        // Front to back by selected window; a panel whose window isn't on screen counts as furthest back.
        let ordered = shown.sorted {
            ($0.pill.orderedAbove.flatMap { rank[$0] } ?? .max) < ($1.pill.orderedAbove.flatMap { rank[$0] } ?? .max)
        }
        var kept: [CGRect] = []
        for item in ordered {
            let hidden = kept.contains { frame in
                let o = frame.intersection(item.frame)
                return !o.isNull && o.width > 1 && o.height > 1
            }
            item.pill.setCovered(hidden)
            if !hidden { kept.append(item.frame) }
        }
    }

    /// Re-orders the panels after something may have raised a window over them: an app coming forward,
    /// a click, a switch. Each delay is one check; a newer request replaces the pending ones.
    func orderSoon(after delays: [Int] = [0, 120, 400]) {
        guard !visible.isEmpty, let readAnchors else { return }
        let request = UUID()
        orderRequest = request
        for delay in delays {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self] in
                guard let self, self.orderRequest == request, !self.visible.isEmpty else { return }
                readAnchors { [weak self] anchors in self?.order(anchors) }
            }
        }
    }

    /// Listens for sound while tabs are shown; stops when none are.
    private func updateAudioMonitoring() {
        guard #available(macOS 14.2, *) else { return }
        #if DEBUG
        // For measuring what the listener costs at rest.
        if UserDefaults.standard.bool(forKey: "MultiswayDebugNoAudio") { return }
        #endif
        if visible.isEmpty || !SoundBadgePreference.enabled {
            (audio as? AudioActivity)?.stop()
            audio = nil
            audioProcesses = []
            playing = []
            for zone in visible.keys { pills[zone]?.setPlaying([]) }
            return
        }
        if audio == nil {
            let activity = AudioActivity()
            audio = activity
            activity.start { [weak self] processes in
                self?.audioProcesses = processes
                self?.applyPlaying()
            }
        } else {
            applyPlaying()
        }
    }

    /// Marks the tabs of apps that are playing sound (every tab of such an app: sound is per process).
    private func applyPlaying() {
        let pids = Set(visible.values.flatMap { $0.choices.map(\.pid) })
        let apps = Dictionary(uniqueKeysWithValues: pids.map { ($0, NSRunningApplication(processIdentifier: $0)?.bundleIdentifier) })
        let now = AudioOwners.playingApps(audioProcesses, apps: apps, parent: ProcessTree.parent(of:))
        guard now != playing else { return }
        playing = now
        for zone in visible.keys { pills[zone]?.setPlaying(now) }
    }

    /// A click can raise a window over a panel without any other event saying so; look after each one
    /// while panels are shown. A press on a stack's selected window raises that window over its own
    /// panel: the panel floats through it (`clickStarted`).
    private func updateMouseUpMonitor() {
        if visible.isEmpty {
            if let mouseUpMonitor { NSEvent.removeMonitor(mouseUpMonitor) }
            mouseUpMonitor = nil
        } else if mouseUpMonitor == nil {
            mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                let down = event.type == .leftMouseDown
                MainActor.assumeIsolated {
                    if down { self?.clickStarted(at: NSEvent.mouseLocation) } else { self?.orderSoon(after: [30, 250]) }
                }
            }
        }
    }

    /// A press at `point` (AppKit coordinates) in another app. When it lands on a stack's selected window
    /// (the window its panel sits directly above), that window's app raises it over the panel; the panel
    /// floats until the raise has landed and is then ordered above it again. A press on any other window
    /// leaves the panels alone, so they never show over the window the user clicked.
    private func clickStarted(at point: CGPoint) {
        let zones = pills.filter { zone, pill in
            visible[zone] != nil && zone != pickingZone && pill.orderedAbove != nil && pill.zoneContains(point)
        }
        guard !zones.isEmpty else { return }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let location = CGPoint(x: point.x, y: top - point.y)
        let own = getpid()
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        guard let hit = list.first(where: { info in
            (info[kCGWindowLayer as String] as? Int) == 0 && (info[kCGWindowOwnerPID as String] as? pid_t) != own
                && (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?
                    .contains(location) == true
        }), let number = (hit[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return }
        var held = false
        for pill in zones.values where pill.orderedAbove == number {
            pill.holdThroughSwitch()
            held = true
        }
        if held { orderSoon() }
    }

    func update(_ snapshots: [StackSnapshot], below settings: NSWindow? = nil,
                onSelect: @escaping (ZoneID, WindowID) -> Void) {
        let incoming = Set(snapshots.map(\.zone))
        for zone in visible.keys where !incoming.contains(zone) && zone != pickingZone { pills[zone]?.resetPanel() }
        let picking = pickingZone.flatMap { zone in visible[zone].map { (zone, $0) } }
        visible.removeAll(keepingCapacity: true)
        if let picking { visible[picking.0] = picking.1 }
        for snapshot in snapshots where snapshot.zone != pickingZone {
            let pill = pills[snapshot.zone] ?? StackPill()
            pills[snapshot.zone] = pill
            pill.update(snapshot, below: settings, style: style, onToggleStyle: onToggleStyle) { id in
                onSelect(snapshot.zone, id)
            }
            pill.onTabMenu = { [weak self] id, view, point in self?.onTabMenu?(snapshot.zone, id, view, point) }
            pill.onTouch = { [weak self, weak pill] in if let pill { self?.fingerOn(pill) } }
            pill.onTouchOpenChanged = { [weak self] in self?.syncCatcher() }
            pill.onNeedsOrder = { [weak self] in self?.orderSoon() }
            pill.onClose = { [weak self] id in self?.onCloseWindow?(snapshot.zone, id) }
            pill.lift = lift
            pill.setBadges(badges)
            pill.setPlaying(playing)
            if pill.isVisible { visible[snapshot.zone] = snapshot }
        }
        resolveOverlaps()
        updateBadgeMonitoring()
        updateMouseUpMonitor()
        updateAudioMonitoring()
        syncCatcher()
    }

    /// The selected window of each stack, as soon as it changes (no window titles read). Moves the
    /// highlight at once; the full refresh that follows brings titles up to date.
    func applySelections(_ selections: [ZoneID: WindowID]) {
        var changed = false
        for (zone, id) in selections {
            guard let snapshot = visible[zone], snapshot.selected != id, snapshot.memberIDs.contains(id) else { continue }
            #if DEBUG
            StackPanelTrace.note("selection -> \(snapshot.choices.first { $0.id == id }?.title ?? "?")")
            #endif
            visible[zone] = snapshot.selecting(id)
            pills[zone]?.holdThroughSwitch()
            pills[zone]?.select(id)
            changed = true
        }
        // The newly selected window is raised by its app; the tabs follow it.
        if changed { orderSoon() }
    }

    /// A divider or shared window edge is being dragged: each panel follows its zone's new frame.
    func follow(_ layouts: DisplayLayouts, displays: [WindowDisplay]) {
        for zone in visible.keys where zone != pickingZone {
            guard let display = displays.first(where: { $0.id == zone.display }),
                  let region = layouts.layout(for: display.id).region(zone, in: display.usableBounds) else { continue }
            pills[zone]?.follow(zone: region.frame)
        }
    }

    /// Something came forward outside the stack bars: app `pid` (activated), or with `window`, another of its
    /// windows took focus while it is in front. Each pill or tab bar a finger opened shrinks unless that was
    /// its own doing (`StackPill.focusMoved`).
    func focusMoved(to pid: pid_t, window: Bool) {
        for pill in pills.values { pill.focusMoved(to: pid, window: window) }
    }

    /// A finger touched `pill`: any other pill or tab bar a finger opened shrinks.
    private func fingerOn(_ pill: StackPill) {
        for other in pills.values where other !== pill { other.otherBarTouched() }
    }

    /// The layer for taps elsewhere is up exactly while a finger has a pill open (`StackPill.needsCatcher`).
    /// Called whenever a pill's touch state opens, closes or is reset, and after every refresh and hide.
    private func syncCatcher() {
        if pills.values.contains(where: \.needsCatcher) {
            catcher.show { [weak self] in self?.pills.values.contains(where: \.needsCatcher) == true }
        } else {
            catcher.hide()
        }
    }

    /// A tap, click or scroll reached the layer at `point` (AppKit coordinates): somewhere other than the open
    /// pill, which sits above the layer. When the window it would have reached is another stack's collapsed
    /// pill, that pill opens as if tapped (and this one shrinks, as for any touch on another stack's pill);
    /// anywhere else, the open pill shrinks. The layer is gone by now; the tap itself is not passed on.
    private func tappedElsewhere(at point: CGPoint, how: String, layer: Set<Int>) {
        if how == TouchCatcher.pointerMove {
            for pill in pills.values where pill.needsCatcher { pill.pointerMovedElsewhere() }
            syncCatcher()
            return
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let location = CGPoint(x: point.x, y: top - point.y)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        // The front-most window there at or below the layer's level, leaving out the layer's own panels.
        let reached = list.first { info in
            (info[kCGWindowLayer as String] as? Int ?? 0) <= TouchCatcher.level.rawValue
                && !layer.contains(info[kCGWindowNumber as String] as? Int ?? 0)
                && (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.01
                && (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?
                    .contains(location) == true
        }.flatMap { $0[kCGWindowNumber as String] as? Int }
        if how.hasPrefix("tap") || how.hasPrefix("touch"), let reached,
           let other = pills.values.first(where: { !$0.needsCatcher && $0.panelNumber == reached && $0.drawnFrame.contains(point) }) {
            other.tappedThroughLayer()
        } else {
            for pill in pills.values where pill.needsCatcher { pill.tappedElsewhere(how) }
        }
        syncCatcher()
    }

    #if DEBUG
    /// For the Debug command runner: menus are printed and closed after `debugMenuStub` seconds instead of shown.
    static var debugMenuStub: Double?
    #endif

    /// Shows a tab's right-click menu from its panel. While it is open the pills hold still and their
    /// pointer monitors return at once (`isShowingMenu`), so moving over the menu costs Multisway nothing.
    func presentMenu(_ menu: NSMenu, at point: NSPoint, in view: NSView) {
        #if DEBUG
        if let seconds = Self.debugMenuStub {
            print(String(format: "MENU %.4f shown (stub): %@", ProcessInfo.processInfo.systemUptime,
                         menu.items.map(\.title).filter { !$0.isEmpty }.joined(separator: "|"))); fflush(stdout)
            isShowingMenu = true
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
                self?.isShowingMenu = false
                print(String(format: "MENU %.4f closed (stub)", ProcessInfo.processInfo.systemUptime)); fflush(stdout)
                self?.orderSoon()
            }
            return
        }
        #endif
        isShowingMenu = true
        menu.popUp(positioning: nil, at: point, in: view)
        isShowingMenu = false
        orderSoon()
    }

    func hideIfUnrelated(to pid: pid_t?) {
        if !isShowingStack(for: pid) { hide() }
    }

    func isShowingStack(for pid: pid_t?) -> Bool {
        visible.values.contains { snapshot in
            pills[snapshot.zone]?.isVisible == true && snapshot.choices.contains { $0.pid == pid }
        }
    }

    func hide() {
        for zone in visible.keys where zone != pickingZone { pills[zone]?.hide() }
        visible = visible.filter { $0.key == pickingZone }
        updateBadgeMonitoring()
        updateMouseUpMonitor()
        updateAudioMonitoring()
        syncCatcher()
    }

    /// The stack picker: expands the stack's pill and takes the keyboard. ←/→ (or ↑/↓) move the
    /// highlight, 1–9 pick directly, typing filters by title or app, Return picks, Escape cancels.
    func pick(_ snapshot: StackSnapshot, onSelect: @escaping (ZoneID, WindowID) -> Void) {
        if let previous = pickingZone, previous != snapshot.zone { pills[previous]?.endPicking() }
        let pill = pills[snapshot.zone] ?? StackPill()
        pills[snapshot.zone] = pill
        pill.restoreDismissed()
        pill.update(snapshot, below: nil, style: style, onToggleStyle: onToggleStyle) { id in onSelect(snapshot.zone, id) }
        pill.lift = lift
        pill.onTouch = { [weak self, weak pill] in if let pill { self?.fingerOn(pill) } }
        pill.onTouchOpenChanged = { [weak self] in self?.syncCatcher() }
        pill.setBadges(badges)
        guard pill.isVisible else { NSSound.beep(); return }
        visible[snapshot.zone] = snapshot
        pickingZone = snapshot.zone
        pill.beginPicking { [weak self] in
            if self?.pickingZone == snapshot.zone { self?.pickingZone = nil }
        }
        updateBadgeMonitoring()
    }

    func resetPanel() {
        if let pickingZone { pills[pickingZone]?.endPicking() }
        pickingZone = nil
        hide()
        for pill in pills.values { pill.resetPanel() }
        syncCatcher()
    }

    func restoreDismissed() {
        for pill in pills.values { pill.restoreDismissed() }
    }

    #if DEBUG
    /// For the Debug command runner: the state of the layer for taps elsewhere, and a finger going down on
    /// it and lifting.
    var debugCatcher: String { catcher.debugState }
    func debugCatcherDown(at point: CGPoint) { catcher.debugFingerDown(at: point) }
    func debugCatcherUp() { catcher.debugFingerUp() }

    /// For the Debug command runner: the centre of tab `index` of the stack in `zone`, in AppKit coordinates.
    func debugTabCenter(_ zone: ZoneID, index: Int) -> CGPoint? {
        pills[zone]?.debugTabCenter(index)
    }

    /// For the Debug command runner: a point on the pill that isn't a tab (its leading edge), AppKit coordinates.
    func debugPillBackground(_ zone: ZoneID) -> CGPoint? {
        pills[zone]?.debugBackground
    }

    func debugPillEdge(_ zone: ZoneID) -> CGPoint? {
        pills[zone]?.debugEdge
    }

    /// For the Debug command runner: what a finger does, through the entry points the touch gestures and the
    /// buttons call ("tap", "app:<index>", "menu:<index>", "rightclick:<index>"), and the stack's touch state.
    func debugTouch(_ zone: ZoneID, _ action: String) -> String? {
        pills[zone]?.debugTouch(action)
    }

    /// One sample of a finger drag: `start` in the panel as the drag began, `screen` where the finger is now.
    func debugTouchDrag(_ zone: ZoneID, _ phase: TouchDragPhase, start: CGPoint, screen: CGPoint) {
        pills[zone]?.debugTouchDrag(phase, start: start, screen: screen)
    }

    /// A screen point (AppKit) in that stack's panel (top-left), as a touch gesture reports it.
    func debugPanelPoint(_ zone: ZoneID, _ screen: CGPoint) -> CGPoint? {
        pills[zone]?.debugPanelPoint(screen)
    }

    /// For the Debug command runner: the centre of the expanded pill's close (×) or style button.
    func debugPillButton(_ zone: ZoneID, close: Bool) -> CGPoint? {
        pills[zone]?.debugButton(close: close)
    }

    /// For the Debug command runner: each visible panel's window number and drawn frame (AppKit).
    var debugWindows: [ZoneID: (number: Int, frame: CGRect, above: CGWindowID?)] {
        pills.compactMapValues { $0.debugWindow }
    }

    /// For the Debug command runner: the centre of tab `index`'s × (AppKit coordinates), when it can show.
    func debugCloseCenter(_ zone: ZoneID, index: Int) -> CGPoint? {
        pills[zone]?.debugCloseCenter(index)
    }

    func debugHoveringClose(_ zone: ZoneID) -> String {
        pills[zone]?.debugHoverState ?? "no pill"
    }

    /// For the Debug command runner: the first tab that isn't selected.
    func debugUnselectedTab(_ zone: ZoneID) -> Int? {
        visible[zone].flatMap { snapshot in snapshot.choices.firstIndex { $0.id != snapshot.selected } }
    }

    /// For the Debug command runner: the apps whose tabs show the sound badge.
    var debugPlaying: [pid_t] { playing.sorted() }

    /// For the Debug command runner: each visible panel's kind and frame (AppKit coordinates).
    var debugPanels: [String] {
        pills.compactMap { zone, pill in
            pill.debugPanel.map { "PANEL zone=\(zone.keys.joined(separator: "+")) \($0)" }
        }
    }
    #endif

    func applyPreferences() {
        for zone in visible.keys { pills[zone]?.applyPreferences() }
        updateAudioMonitoring()
        // Start or stop Dock badge polling when its preference changes.
        if !BadgePreference.enabled, !badges.isEmpty {
            badges.removeAll()
            for zone in visible.keys { pills[zone]?.setBadges([]) }
        }
        badgePIDs = [-1]
        updateBadgeMonitoring()
    }

    private func updateBadgeMonitoring() {
        let pids = BadgePreference.enabled ? Set(visible.values.flatMap { $0.choices.map(\.pid) }) : []
        guard pids != badgePIDs else { return }
        badgePIDs = pids
        badges.formIntersection(pids)
        badgeRequest = nil
        badgeTimer?.invalidate()
        badgeTimer = nil
        guard !pids.isEmpty else { return }
        refreshBadges()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBadges() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        badgeTimer = timer
    }

    private func refreshBadges() {
        // A user-dismissed pill stops contributing to the next sample.
        let visiblePIDs = Set(visible.values.filter { pills[$0.zone]?.isVisible == true }
            .flatMap { $0.choices.map(\.pid) })
        guard !visiblePIDs.isEmpty else { hide(); return }
        guard badgeRequest == nil else { return }
        let request = UUID()
        badgeRequest = request
        readBadges(visiblePIDs) { [weak self] badges in
            guard let self, self.badgeRequest == request else { return }
            self.badgeRequest = nil
            self.badges = badges
            for zone in self.visible.keys { self.pills[zone]?.setBadges(badges) }
        }
    }
}

#if DEBUG
/// For the Debug command runner: panel order and visibility changes, printed while set.
@MainActor
enum StackPanelTrace {
    static var enabled = false
    static func note(_ text: String) {
        guard enabled else { return }
        print(String(format: "PANELTRACE %.3f %@", ProcessInfo.processInfo.systemUptime, text)); fflush(stdout)
    }
}
#endif

@MainActor
private final class StackPill: NSObject {
    private struct Drag {
        let pointer: CGPoint
        let center: CGPoint
        var edgeGapAtCapture: CGFloat?
        var moving = false
        var centerCaptured = false
    }

    private let model = StackBarModel()
    private var panel: StackPanel?
    private var picking = false
    private var pickMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var onPickingEnded: (() -> Void)?
    private var onSelect: ((WindowID) -> Void)?
    private var dismissed: (members: Set<WindowID>, snapRevision: UUID?)?
    private var placement = StackPillPlacement(position: PillPositionPreference.current)
    private var drag: Drag?
    private var dragCenter: CGPoint?
    private var suppressClick = false
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var displayLink: CADisplayLink?
    private var lastFrameTime: TimeInterval?
    private var expansionTarget: CGFloat = 0
    private var expansionStart: (value: CGFloat, time: TimeInterval)?
    private var selectionSlide: (from: CGFloat, to: CGFloat, start: TimeInterval)?
    private var hoverTimeScale = StackAppearance.hoverTimeScale
    private var dockProgress: CGFloat = 0
    private var dockTarget: CGFloat { placement.dock.map { $0 == .left ? -1 : 1 } ?? 0 }
    private var bounds = CGRect.zero
    /// Where the pill is drawn (AppKit coordinates). The panel is larger (`envelope`) and stays put
    /// while the pill grows and shrinks inside it.
    private var pillFrame = CGRect.zero
    private var fadeStarted: TimeInterval?
    /// Room around the pill for its shadow. The one macOS draws around lit glass (`StackPanel.litGlass`)
    /// reaches further, most of all below a docked pill. With a touch screen, while an open pill moves, its panel takes
    /// a finger's taps in this room, so it stays small: only the pill's own shadow (`PillShadow`) fits.
    private var shadowMargin: CGFloat { model.surface == .glass && !TouchScreens.connected ? 46 : PillShadow.reach }
    /// With a touch screen: the pill's shadow, in a panel under the pill's.
    private var shadow: PillShadow?

    var isVisible: Bool { panel?.isVisible == true }
    /// The window this panel was last ordered directly above: the stack's selected window.
    private(set) var orderedAbove: CGWindowID?
    /// Where the strip or pill is drawn (AppKit coordinates).
    var drawnFrame: CGRect { tabBar ? (panel?.frame ?? .zero) : pillFrame }
    /// Hidden because another stack's bar or pill, whose window is in front, overlaps it
    /// (`StackBar.resolveOverlaps`).
    private(set) var covered = false

    func setCovered(_ hidden: Bool) {
        guard covered != hidden, let panel else { return }
        covered = hidden
        panel.alphaValue = hidden ? 0 : 1
        shadow?.alpha = panel.alphaValue
        if !hidden { fadeStarted = nil }
        updateMousePassThrough()
        #if DEBUG
        StackPanelTrace.note(hidden ? "hidden under another stack's bar" : "shown again")
        #endif
    }

    /// True when `point` (AppKit coordinates) is in this stack's zone.
    func zoneContains(_ point: CGPoint) -> Bool {
        model.snapshot.map { WindowDisplay.appKitFrame($0.frame).contains(point) } ?? false
    }
    #if DEBUG
    func debugTabCenter(_ index: Int) -> CGPoint? {
        guard let panel, panel.isVisible else { return nil }
        if model.tabBar {
            let tabs = model.tabBarTabs()
            return CGPoint(x: panel.frame.minX + tabs.start + tabs.step * (CGFloat(index) + 0.5),
                           y: panel.frame.maxY - tabs.height / 2)
        }
        let vertical = model.docking >= 0.5
        let tabs = model.pillTabs(vertical: vertical)
        let along = tabs.start + tabs.step * (CGFloat(index) + 0.5)
        return vertical ? CGPoint(x: pillFrame.midX, y: pillFrame.maxY - along)
            : CGPoint(x: pillFrame.minX + along, y: pillFrame.midY)
    }

    var debugHoverState: String {
        "hoveringClose=\(model.hoveringClose != nil) expansion=\(String(format: "%.2f", model.expansion)) ignores=\(panel?.ignoresMouseEvents == true) covered=\(covered) closeMode=\(model.closeButtons.rawValue) pointerInPill=\(pillFrame.contains(NSEvent.mouseLocation)) pill=\(pillFrame) mouse=\(NSEvent.mouseLocation)"
    }

    func debugCloseCenter(_ index: Int) -> CGPoint? {
        guard let panel, panel.isVisible else { return nil }
        if model.tabBar {
            let tabs = model.tabBarTabs()
            return CGPoint(x: panel.frame.minX + tabs.start + tabs.step * CGFloat(index + 1) - 16,
                           y: panel.frame.maxY - tabs.height / 2)
        }
        guard model.expansion > 0.9, model.docking < 0.5 else { return nil }
        let s = model.scale
        let tabs = model.pillTabs(vertical: false)
        let iconMaxX = pillFrame.minX + tabs.start + tabs.step * CGFloat(index) + 2 * s + 7 * s + 16 * s
        return CGPoint(x: iconMaxX + 4 * s - 5.5 * s, y: pillFrame.midY + 6.5 * s)
    }

    var debugBackground: CGPoint? {
        guard let panel, panel.isVisible, !model.tabBar else { return nil }
        return CGPoint(x: pillFrame.minX + 2, y: pillFrame.midY)
    }

    /// 6 pt in from the end without the buttons: over the first app's cell, inside the end grip.
    var debugEdge: CGPoint? {
        guard let panel, panel.isVisible, !model.tabBar else { return nil }
        return model.docking >= 0.5 ? CGPoint(x: pillFrame.midX, y: pillFrame.maxY - 6)
            : CGPoint(x: pillFrame.minX + 6, y: pillFrame.midY)
    }

    func debugButton(close: Bool) -> CGPoint? {
        guard let panel, panel.isVisible, !model.tabBar, model.expansion > 0.9 else { return nil }
        let vertical = model.docking >= 0.5
        let tabs = model.pillTabs(vertical: vertical)
        let count = CGFloat(max(1, model.snapshot?.choices.count ?? 1))
        let tabsEnd = tabs.start * 2 + tabs.step * count
        // Horizontal: [tabs][style][×]. Docked: [tabs] then × then the style button below it.
        let slot: CGFloat = vertical ? (close ? 0 : 1) : (close ? 1 : 0)
        let along = tabsEnd + model.close * (slot + 0.5)
        return vertical ? CGPoint(x: pillFrame.midX, y: pillFrame.maxY - along)
            : CGPoint(x: pillFrame.minX + along, y: pillFrame.midY)
    }

    var debugWindow: (number: Int, frame: CGRect, above: CGWindowID?)? {
        guard let panel, panel.isVisible else { return nil }
        return (panel.windowNumber, model.tabBar ? panel.frame : pillFrame, orderedAbove)
    }

    func debugTouch(_ action: String) -> String {
        if action == "tap" {
            touchTap()
        } else if action.hasPrefix("app:"), let index = Int(action.dropFirst(4)),
                  let id = model.snapshot?.choices[safe: index]?.id {
            // As the app's button runs its action for a touch (the same guards).
            if drag?.moving != true, !suppressClick { touchSelect(id) }
        } else if action.hasPrefix("menu:"), let index = Int(action.dropFirst(5)),
                  let id = model.snapshot?.choices[safe: index]?.id {
            // The pill's long press on that app.
            touchMenu(id)
        } else if action.hasPrefix("rightclick:"), let index = Int(action.dropFirst(11)), let view = panel?.contentView {
            // A right-click on that app, as the panel's view passes it on (`StackBarHost.rightMouseDown`).
            let point = tabCenter(index)
            _ = showTabMenu(at: point, in: view, location: NSPoint(x: point.x, y: view.isFlipped ? point.y : view.bounds.height - point.y))
        }
        let panelFrame = panel?.frame ?? .zero
        return String(format: "TOUCH %@ hoverClose=%@ open=%@ shown=%@ touch=%.2f expansion=%.2f row=%.0f control=%.0f compact=%@ ignores=%@ pill=(%.0f,%.0f,%.0f,%.0f) panel=(%.0f,%.0f,%.0f,%.0f) deadline=%@",
                      styleName, "\(model.hoveringClose != nil)", "\(touchState.isOpen)", "\(model.touchOpen)", model.touch, model.expansion, model.row, model.close,
                      "\(compactPanel)", "\(panel?.ignoresMouseEvents ?? true)",
                      pillFrame.minX, pillFrame.minY, pillFrame.width, pillFrame.height,
                      panelFrame.minX, panelFrame.minY, panelFrame.width, panelFrame.height,
                      touchState.deadline.map { String(format: "+%.1f s", $0 - now) } ?? "none")
            + String(format: " mouse=(%.0f,%.0f)", NSEvent.mouseLocation.x, NSEvent.mouseLocation.y)
            + " menu=\(menuOpen) own=\(touchState.own.keys.sorted().map(String.init).joined(separator: ","))"
            + " level=\(panel?.level.rawValue ?? -1) covered=\(covered) still=\(isStill)"
    }

    func debugTouchDrag(_ phase: TouchDragPhase, start: CGPoint, screen: CGPoint) {
        guard let local = debugPanelPoint(screen) else { return }
        touchDrag(phase, start: start, location: local)
    }

    func debugPanelPoint(_ screen: CGPoint) -> CGPoint? {
        guard let panel else { return nil }
        return CGPoint(x: screen.x - panel.frame.minX, y: panel.frame.maxY - screen.y)
    }

    var debugPanel: String? {
        guard let panel, panel.isVisible else { return nil }
        let f = model.tabBar ? panel.frame : pillFrame
        return String(format: "%@ frame=(%.0f,%.0f,%.0f,%.0f) tabs=%d", model.tabBar ? "tabBar" : "pill",
                      f.minX, f.minY, f.width, f.height, model.snapshot?.choices.count ?? 0)
            + " lifted=\(model.lifted != nil)"
    }
    #endif
    private var onToggleStyle: (() -> Void)?
    /// Asks for every panel to be put back above its stack's selected window.
    var onNeedsOrder: (() -> Void)?
    /// Drawn as a tab bar: a fixed strip along the top of the zone, no hover, no dragging, no docking.
    private var tabBar: Bool { model.tabBar }

    func update(_ snapshot: StackSnapshot, below settings: NSWindow?, style: StackStyle = .pill,
                onToggleStyle: (() -> Void)? = nil, onSelect: @escaping (WindowID) -> Void) {
        // A zone too short for the strip keeps its windows at full height, so it keeps the pill.
        let wasTabBar = model.tabBar
        model.tabBar = style == .tabBar
            && StackFrames.topInset(zone: snapshot.frame, style: .tabBar, members: snapshot.memberIDs.count) > 0
        if wasTabBar != model.tabBar {
            resetTouch()
            model.hoveringClose = nil
            model.pointerTab = nil
        }
        self.onToggleStyle = onToggleStyle
        if let dismissed, settings == nil, !model.tabBar {
            if snapshot.snapRevision == dismissed.snapRevision,
               snapshot.memberIDs.isSubset(of: dismissed.members) {
                hide()
                return
            }
            self.dismissed = nil
        }
        self.onSelect = onSelect
        if model.snapshot == nil {
            if let dock = placement.dock, !snapshot.dockEdges.contains(dock) { placement.dock = nil }
            dockProgress = dockTarget
            model.docking = abs(dockProgress)
        }
        if model.snapshot?.choices.map(\.pid) != snapshot.choices.map(\.pid) {
            model.icons = Dictionary(uniqueKeysWithValues: Set(snapshot.choices.map(\.pid)).compactMap { pid in
                NSRunningApplication(processIdentifier: pid)?.icon.map { (pid, $0) }
            })
        }
        if let dock = placement.dock, !snapshot.dockEdges.contains(dock) { setDock(nil) }
        let previous = model.snapshot?.selected
        if model.snapshot != snapshot { model.snapshot = snapshot }
        if let lifted = model.lifted, lift?.window != lifted, !snapshot.memberIDs.contains(lifted) { model.lifted = nil }
        applySelection(from: previous)
        guard let fitted = panelBounds(forZone: snapshot.frame) else { hide(); return }
        bounds = fitted

        let window = panel ?? makePanel()
        applyPreferences()
        let showing = !window.isVisible
        if !picking && switchHold == nil && !floatsOverCatcher { window.level = .normal }
        if showing {
            if !MotionPreference.reduce {
                fadeStarted = CACurrentMediaTime()
                if !covered {
                    window.alphaValue = 0.70
                    shadow?.alpha = 0.70
                }
                #if DEBUG
                StackPanelTrace.note("fade-in from 0.70")
                #endif
            }
            // The strip has no hover or drag, so it needs no mouse monitors.
            if !tabBar { startMonitoring() }
        }
        if let settings {
            window.order(.below, relativeTo: settings.windowNumber)
        } else if !picking {
            order(above: snapshot.anchor, showing: showing)
        }
        orderShadow()
        startMotion()
        updateProximity(at: NSEvent.mouseLocation)
    }

    /// The pill keeps this far inside its zone's sides and bottom, and `pillTopInset` from its top.
    static let pillSideInset: CGFloat = 6
    static let pillTopInset: CGFloat = 7

    /// Where the panel goes for a zone (Accessibility coordinates), in AppKit coordinates: the tab bar's
    /// strip, reaching one corner radius below it to fill the gaps beside the rounded top corners of the
    /// window under it (see `TabStripShape`); or the area the pill moves in. Nil when the zone is too small.
    private func panelBounds(forZone zone: CGRect) -> CGRect? {
        if model.tabBar {
            let strip = WindowDisplay.appKitFrame(StackFrames.tabBarFrame(zone: zone))
            let fillet = TabStripShape.windowCornerRadius
            let bounds = CGRect(x: strip.minX, y: strip.minY - fillet, width: strip.width, height: strip.height + fillet)
            return bounds.width >= 44 ? bounds : nil
        }
        let frame = WindowDisplay.appKitFrame(zone)
        let side = Self.pillSideInset, top = Self.pillTopInset
        let bounds = CGRect(x: frame.minX + side, y: frame.minY + side,
                            width: frame.width - 2 * side, height: frame.height - side - top)
        return bounds.width >= 44 && bounds.height >= 44 ? bounds : nil
    }

    /// A divider or a shared window edge is being dragged: the zone is `zone` now (Accessibility
    /// coordinates). Only the panel's frame follows (no new snapshot, no window queries); the refresh
    /// when the drag ends sets the same frame from the stack's new snapshot.
    func follow(zone: CGRect) {
        guard let panel, panel.isVisible, model.snapshot != nil, let fitted = panelBounds(forZone: zone),
              fitted != bounds else { return }
        bounds = fitted
        layoutPanel()
    }

    /// When the stack switches windows, the newly selected window is raised over everything, this panel
    /// included, a moment before the panel can be ordered above it: the pill blinked out for 10–40 ms.
    /// While a switch is under way the panel floats above all windows; `order(above:)` puts it back at
    /// the normal level, directly above the new window, once that window's raise has landed.
    private var switchHold: TimeInterval?
    private static let switchSettle: TimeInterval = 0.1
    private static let switchLimit: TimeInterval = 0.35

    func holdThroughSwitch() {
        guard let panel, panel.isVisible, !picking else { return }
        let started = ProcessInfo.processInfo.systemUptime
        switchHold = started
        // If the switch doesn't happen (the app refused it), nothing else asks for an order: ask once.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.switchLimit + 0.05) { [weak self] in
            if self?.switchHold == started { self?.onNeedsOrder?() }
        }
        if panel.level.rawValue < NSWindow.Level.floating.rawValue {
            panel.level = .floating
            orderShadow()
            #if DEBUG
            StackPanelTrace.note("float through the switch")
            #endif
        }
    }

    /// Puts the panel directly above the stack's anchor window (`StackCover.tabAnchor`: the selected window
    /// while it is in its zone, otherwise the front-most member that is), so windows in front of that window
    /// cover it, a member maximized over the zone included. Without an anchor (no member on screen in its
    /// zone yet), a panel being shown goes to the front. During a switch, the panel stays above everything
    /// until the selected window itself has landed.
    func order(above anchor: StackCover.TabAnchor?, showing: Bool = false) {
        guard let panel, panel.isVisible || showing, !picking else { return }
        let number = anchor?.number
        if let hold = switchHold {
            let elapsed = ProcessInfo.processInfo.systemUptime - hold
            guard (anchor?.isSelection == true && elapsed >= Self.switchSettle) || elapsed >= Self.switchLimit else { return }
            switchHold = nil
            applyLevel()
            #if DEBUG
            StackPanelTrace.note("back to normal level after \(Int(elapsed * 1000)) ms")
            #endif
        }
        if floatsOverCatcher {
            // Above everything while a finger has it open; it goes back above its window when that ends.
            orderedAbove = number ?? orderedAbove
            return
        }
        if let number, number != 0 {
            #if DEBUG
            StackPanelTrace.note("order above \(number) showing=\(showing)")
            #endif
            panel.order(.above, relativeTo: Int(number))
            orderedAbove = number
        } else if showing {
            panel.orderFrontRegardless()
        }
        orderShadow()
    }

    /// Moves the highlight to `id` straight away, before the app has confirmed the switch.
    func select(_ id: WindowID) {
        guard let snapshot = model.snapshot, snapshot.selected != id,
              snapshot.choices.contains(where: { $0.id == id }) else { return }
        let previous = snapshot.selected
        model.snapshot = snapshot.selecting(id)
        applySelection(from: previous)
        startMotion()
    }

    /// Slides the highlight from where it is now to the selected tab.
    private func applySelection(from previous: WindowID?) {
        guard let snapshot = model.snapshot,
              let index = snapshot.choices.firstIndex(where: { $0.id == snapshot.selected }) else {
            selectionSlide = nil
            model.selectionPosition = nil
            return
        }
        let target = CGFloat(index)
        if previous != snapshot.selected, let current = model.selectionPosition,
           current != target, !MotionPreference.reduce {
            selectionSlide = (current, target, CACurrentMediaTime())
        } else if selectionSlide?.to != target {
            selectionSlide = nil
            model.selectionPosition = target
        }
    }

    func setBadges(_ badges: Set<pid_t>) {
        if model.badges != badges { model.badges = badges }
    }

    func setPlaying(_ playing: Set<pid_t>) {
        if model.playing != playing { model.playing = playing }
    }

    func hide() {
        if picking { endPicking() }
        endPress()
        switchHold = nil
        orderedAbove = nil
        covered = false
        springWork?.cancel()
        springWork = nil
        dropSession = nil
        model.dropTarget = nil
        #if DEBUG
        if panel?.isVisible == true { StackPanelTrace.note("hide (order out)") }
        #endif
        panel?.orderOut(nil)
        shadow?.hide()
        finishFade()
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        resetPresentation()
        model.snapshot = nil
        model.icons = [:]
        onSelect = nil
    }

    func resetPanel() {
        hide()
        panel?.close()
        panel = nil
        shadow?.close()
        shadow = nil
    }

    func restoreDismissed() {
        dismissed = nil
    }

    func applyPreferences() {
        let defaults = UserDefaults.standard
        model.scale = CGFloat(StackAppearance.limit(defaults.object(forKey: StackAppearance.sizeKey) as? Double ?? 1,
                                                   to: StackAppearance.sizeRange))
        // The pill and the tab bar each have their own opacity.
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        if model.solid != solid { model.solid = solid }
        let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        if model.highContrast != highContrast { model.highContrast = highContrast }
        let background = StackBackground.current
        if model.background != background { model.background = background }
        model.opacity = solid ? 1
            : model.tabBar ? StackAppearance.tabBarOpacity : StackAppearance.pillOpacity
        let labelAlignment = TabLabelAlignmentPreference.current.alignment
        if model.tabLabelAlignment != labelAlignment { model.tabLabelAlignment = labelAlignment }
        // A new Position setting moves the pill there, forgetting where it was dragged and its dock.
        if placement.apply(PillPositionPreference.current) {
            dragCenter = nil
            startMotion()
        }
        panel?.appearance = AppAppearance.current.native
        hoverTimeScale = StackAppearance.hoverTimeScale
        let closeButtons = CloseButtonsPreference.current
        if model.closeButtons != closeButtons { model.closeButtons = closeButtons }
        model.reduceMotion = MotionPreference.reduce
        if model.reduceMotion {
            finishSelectionSlide()
            finishFade()
            expansionStart = nil
            model.expansion = expansionTarget
            dockProgress = dockTarget
            model.docking = abs(dockProgress)
            stopMotion()
        }
        layoutPanel()
    }


    // MARK: Files dragged onto the tabs

    /// One drag of files, or of something that only passes through (`TabStrip.DragContent`), over this pill or tab bar.
    private struct DropSession {
        let sequence: Int
        /// The dragged files. Empty for a drag that passes through.
        let urls: [URL]
        /// Whether each app (by process) can open every dragged file, worked out once per drag.
        var opens: [pid_t: Bool] = [:]
        var tab: Int?
        /// The tab whose window this drag already raised.
        var sprung: Int?
    }

    private var dropSession: DropSession?
    private var springWork: DispatchWorkItem?
    /// A press on a tab or on the pill, from mouse-down to mouse-up: a click, a pill move, or a lift.
    private var gesture: TabLiftGesture?
    private var pressedChoice: StackChoice?
    /// The press landed on the pill's end grip, over the first app's cell: its click selects nothing.
    private var pressOnEndGrip = false
    /// The press being tracked is a finger's.
    private var pressByFinger = false
    /// The tab bar's tracking of one press (local: the press is on this panel, so AppKit sends the drag
    /// and the release here wherever the pointer goes). Removed at mouse-up.
    private var pressMonitor: Any?
    var lift: TabLift?
    /// Right-click on a tab (Split Right, Split Below, Merge).
    var onTabMenu: ((WindowID, NSView, NSPoint) -> Void)?
    /// The × on a tab was clicked.
    var onClose: ((WindowID) -> Void)?
    /// The press began on a ×: it neither selects, lifts nor moves anything; the button acts on release.
    private var pressOnClose = false

    private func close(_ id: WindowID) {
        guard drag?.moving != true, !suppressClick else { return }
        actedOn(id)
        onClose?(id)
    }

    /// The pill switched to, dropped or closed window `id`: what its app brings forward next is the pill's own
    /// doing, not a tap elsewhere (`TouchPill.State.acted`).
    private func actedOn(_ id: WindowID) {
        guard let pid = model.snapshot?.choices.first(where: { $0.id == id })?.pid else { return }
        touchState.acted(on: [pid], at: now)
    }

    // MARK: Touch

    /// A pill a finger opened (`TouchPill.State`), and on the tab bar the time its × show after a touch.
    private var touchState = TouchPill.State()
    private var touchTarget: CGFloat = 0
    private var touchStart: (value: CGFloat, time: TimeInterval)?
    private var touchTimer: DispatchWorkItem?
    private var touchMoveMonitors: [Any] = []
    /// Where the pointer was when a finger opened the pill: only a real move of the mouse shrinks it.
    private var parkedPointer: CGPoint?
    /// A finger drag on this pill or tab bar is in progress (`touchDrag`), from this screen point.
    private var touchPressing = false
    private var touchDragStart: CGPoint?
    /// The panel is the pill's own size (`layoutPanel`).
    private var compactPanel = false
    /// The panel's `ignoresMouseEvents` has been set at least once (`updateMousePassThrough`).
    private var passThroughWritten = false
    private let touchLog = Logger(subsystem: "com.multisway.app", category: "Touch")
    /// A finger touched this pill or tab bar: `StackBar` shrinks any other one a finger opened.
    var onTouch: (() -> Void)?
    /// A finger opened this pill, or that ended: `StackBar` puts the layer for taps elsewhere up or takes it away.
    var onTouchOpenChanged: (() -> Void)?
    /// A finger has this pill open: the layer for taps elsewhere is up, with this panel just above it
    /// (`TouchCatcher`). Never for the tab bar, which has nothing to close.
    var needsCatcher: Bool { touchState.isOpen && !tabBar && panel?.isVisible == true }
    private var floatsOverCatcher: Bool { touchState.isOpen && !tabBar }
    /// The panel's window number while it shows.
    var panelNumber: Int? { panel?.isVisible == true ? panel?.windowNumber : nil }

    /// The level the panel belongs at: just above the layer for taps elsewhere while a finger has the pill
    /// open; floating through a switch and for the picker; else normal, ordered above its window.
    private func applyLevel() {
        guard let panel else { return }
        let level: NSWindow.Level = floatsOverCatcher ? TouchCatcher.pillLevel : picking || switchHold != nil ? .floating : .normal
        if panel.level != level { panel.level = level }
        orderShadow()
    }

    /// Keeps the shadow's panel directly under the pill's, whatever ordered or raised that one.
    private func orderShadow() {
        guard let shadow, let panel else { return }
        if panel.isVisible, !tabBar, TouchScreens.connected { shadow.order(below: panel) } else { shadow.hide() }
    }

    /// Draws the shadow under the pill as `layoutPanel` has just placed it, in a panel that covers `room`.
    private func layoutShadow(in room: CGRect) {
        guard TouchScreens.connected else {
            shadow?.close()
            shadow = nil
            return
        }
        let isNew = shadow == nil
        let shadow = shadow ?? PillShadow()
        self.shadow = shadow
        shadow.draw(RoundedRectangle(cornerRadius: model.pillRadius), at: pillFrame, in: room, opacity: model.castShadow)
        guard isNew else { return }
        shadow.alpha = panel?.alphaValue ?? 1
        orderShadow()
    }

    /// A tap, click or scroll landed somewhere else while a finger had this pill open (`TouchCatcher`).
    func tappedElsewhere(_ how: String) {
        closeTouch("touch: a \(how) somewhere else")
    }

    /// The mouse moved over the layer for taps elsewhere: the same as a move the pill's own monitors see.
    func pointerMovedElsewhere() {
        closeTouch("mouse: the pointer moved")
    }

    /// A tap on this collapsed pill landed on the layer under another stack's open pill: as a tap on it.
    func tappedThroughLayer() {
        touchLog.notice("touch: a tap on this pill came through the layer under another stack's open pill")
        touchTap()
    }
    /// One tab menu per hold (`TouchPill.MenuGate`), and the app whose menu this pill asked for: what its item
    /// does is the pill's own action (`TouchPill.State.acted`).
    private var menuGate = TouchPill.MenuGate()
    private var menuPID: pid_t?

    /// SwiftUI ran a button's action for a finger: AppKit is handling a direct touch.
    private static var inputIsTouch: Bool { NSApp.currentEvent?.type == .directTouch }

    /// What a button's action ran for, for the log: "touch", "mouse", or the event's type. A mouse event that
    /// isn't a plain mouse's (macOS's right-click for a finger held still may be one) says its subtype.
    private static var input: String {
        guard let event = NSApp.currentEvent else { return "no event" }
        switch event.type {
        case .directTouch: return "touch"
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp:
            return event.subtype == .mouseEvent ? "mouse" : "mouse (subtype \(event.subtype.rawValue))"
        case .keyDown, .keyUp: return "keyboard"
        default: return "event type \(event.type.rawValue)"
        }
    }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var styleName: String { tabBar ? "tab bar" : "pill" }

    /// Not moving: no hover, touch or dock motion, and no press, picker or file drag.
    private var isStill: Bool {
        expansionStart == nil && model.expansion == expansionTarget && touchStart == nil && model.touch == touchTarget
            && dockProgress == dockTarget && drag == nil && gesture == nil && !picking && dropSession == nil
    }

    /// A touch screen was connected or disconnected: the collapsed pill's panel changes size (`layoutPanel`).
    func touchScreensChanged() {
        layoutPanel()
        updateMousePassThrough()
    }

    private func setTouch(_ target: CGFloat) {
        guard touchTarget != target else { return }
        touchStart = (model.touch, CACurrentMediaTime())
        touchTarget = target
        startMotion()
    }

    /// A finger opened the pill (or touched the tab bar): touch size and every × shown, until a choice, a
    /// while without a touch, or a mouse move (`TouchPill.State`).
    private func openByTouch(_ what: String) {
        touchState.open(at: now)
        parkedPointer = NSEvent.mouseLocation
        model.touchOpen = true
        if !tabBar {
            setTouch(1)
            setExpanded(true)
        }
        installTouchMoveMonitor()
        updateMousePassThrough()
        scheduleTouchCheck()
        touchLog.notice("touch: \(what, privacy: .public) on the \(self.styleName, privacy: .public): open at touch size, every × shown")
        applyLevel()
        onTouchOpenChanged?()
    }

    private func touched() {
        touchState.touched(at: now)
        scheduleTouchCheck()
    }

    private func closeTouch(_ why: String) {
        guard touchState.isOpen else { return }
        touchState.close()
        touchTimer?.cancel()
        touchTimer = nil
        removeTouchMoveMonitor()
        parkedPointer = nil
        model.touchOpen = false
        setTouch(0)
        touchLog.notice("\(why, privacy: .public): the \(self.styleName, privacy: .public) goes back to the mouse's size")
        updateProximity(at: NSEvent.mouseLocation)
        // Back to the normal level, above its window again.
        applyLevel()
        onNeedsOrder?()
        onTouchOpenChanged?()
    }

    /// Hidden, or the style changed: no touch state, nothing pending.
    private func resetTouch() {
        let wasOpen = touchState.isOpen
        defer {
            if wasOpen {
                applyLevel()
                onTouchOpenChanged?()
            }
        }
        touchTimer?.cancel()
        touchTimer = nil
        removeTouchMoveMonitor()
        touchState.close()
        parkedPointer = nil
        touchPressing = false
        touchStart = nil
        touchTarget = 0
        model.touch = 0
        model.touchOpen = false
    }

    private func scheduleTouchCheck() {
        touchTimer?.cancel()
        touchTimer = nil
        guard let deadline = touchState.deadline else { return }
        let afterChoice = touchState.closesAt.map { $0 <= deadline } ?? false
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.touchTimer != nil else { return }
            self.touchTimer = nil
            if self.touchState.shouldClose(at: self.now) {
                self.closeTouch(afterChoice ? "touch: \(String(format: "%.0f", TouchPill.afterChoice)) s after choosing an app"
                                : "touch: no touch for \(String(format: "%.0f", TouchPill.idle)) s")
            } else {
                self.scheduleTouchCheck()
            }
        }
        touchTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.02, deadline - now), execute: work)
    }

    /// While a finger has the pill or the tab bar open: the mouse moving shrinks it at once.
    private func installTouchMoveMonitor() {
        guard touchMoveMonitors.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            self?.mouseMovedWhileTouchOpen()
        }) { touchMoveMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            self?.mouseMovedWhileTouchOpen()
            return event
        }) { touchMoveMonitors.append(local) }
    }

    private func removeTouchMoveMonitor() {
        for monitor in touchMoveMonitors { NSEvent.removeMonitor(monitor) }
        touchMoveMonitors.removeAll()
    }

    private func mouseMovedWhileTouchOpen() {
        guard touchState.isOpen, !touchPressing, let parkedPointer else { return }
        let pointer = NSEvent.mouseLocation
        guard hypot(pointer.x - parkedPointer.x, pointer.y - parkedPointer.y) > 1 else { return }
        closeTouch("mouse: the pointer moved")
    }

    /// A finger is on this pill or tab bar: other stacks' ones a finger opened shrink (`StackBar.fingerOn`).
    private func fingerOn() {
        onTouch?()
    }

    /// A finger touched another stack's pill or tab bar.
    func otherBarTouched() {
        closeTouch("touch: another stack's \(styleName) was touched")
    }

    /// App `pid` came forward, or (`window`) another of its windows took focus while it is in front: from a tap
    /// somewhere else, the pill or tab bar a finger opened shrinks. Not for its own choices, drops, × or menu
    /// items, nor while a finger is on it or its menu is open (`TouchPill.State.closes(forFocusOf:at:)`).
    /// A tap inside the window already in front changes nothing here: the idle time shrinks it.
    func focusMoved(to pid: pid_t, window: Bool) {
        guard touchState.isOpen else { return }
        let name = "\(NSRunningApplication(processIdentifier: pid)?.localizedName ?? "an app") (pid \(pid))"
        if touchState.closes(forFocusOf: pid, at: now) {
            closeTouch(window ? "touch: another window of \(name) took focus" : "touch: another app came forward: \(name)")
            return
        }
        let what = window ? "a window of \(name) took focus" : "\(name) came forward"
        let why = touchState.ownAction(pid, at: now).map {
            String(format: "%.2f s after the %@'s own action on it", $0, styleName)
        } ?? "while a finger or the menu is on the \(styleName)"
        touchLog.notice("touch: \(what, privacy: .public) \(why, privacy: .public): stays open")
    }

    /// A finger tapped app `id` (its button's action ran for a direct touch). On a collapsed pill the first
    /// tap only opens it; on the open pill it switches like a click, and the pill shrinks a moment later. On
    /// the tab bar it switches at once, and the tabs show their × for a while.
    private func touchSelect(_ id: WindowID) {
        fingerOn()
        if tabBar {
            if touchState.isOpen { touched() } else { openByTouch("tap on a tab") }
            touchLog.notice("touch: tap on a tab: switches to its window")
            activate(id)
            return
        }
        if !touchState.isOpen {
            if expansionTarget == 0 {
                openByTouch("tap on an app")
            } else {
                // Open already for the mouse (the pointer is over it): the tap is a click.
                touchLog.notice("touch: tap on an app on the pill the mouse opened: switches to its window")
                activate(id)
            }
            return
        }
        // The tap that opened the pill can reach the app's button too.
        guard !touchState.isOpeningTap(at: now) else {
            touchLog.notice("touch: the tap that opened the pill reached an app's button too: not a choice")
            return
        }
        touchState.chose(at: now)
        scheduleTouchCheck()
        touchLog.notice("touch: tap on an app: switches to its window; the pill shrinks in \(String(format: "%.0f", TouchPill.afterChoice), privacy: .public) s")
        activate(id)
    }

    /// A finger tapped the pill or the tab bar (outside a button, or on one as well: see `isOpeningTap`).
    private func touchTap() {
        fingerOn()
        if touchState.isOpen {
            touchLog.notice("touch: tap on the open \(self.styleName, privacy: .public): stays open")
            touched()
        } else {
            openByTouch("tap")
        }
    }

    /// A finger dragging on the pill or the tab bar: `start` and `location` in the panel (top-left), from the
    /// gesture, since a finger never moves the pointer. The same press as the mouse's: the pill's grip moves
    /// and docks it, an app or a tab lifts to another zone (`TabLiftGesture`, `TabLift`).
    fileprivate func touchDrag(_ phase: TouchDragPhase, start: CGPoint, location: CGPoint) {
        guard let panel, panel.isVisible else { return }
        func screen(_ point: CGPoint) -> CGPoint { CGPoint(x: panel.frame.minX + point.x, y: panel.frame.maxY - point.y) }
        switch phase {
        case .changed:
            if !touchPressing {
                fingerOn()
                guard !picking, drag == nil, gesture == nil else {
                    touchLog.notice("touch: drag on the \(self.styleName, privacy: .public) ignored: \(self.picking ? "the stack picker is open" : "a press is in progress", privacy: .public)")
                    return
                }
                touchPressing = true
                touchState.pressBegan(at: now)
                touchTimer?.cancel()
                touchTimer = nil
                let pointer = screen(start)
                if tabBar {
                    endPress()
                    beginPress(at: start, pointer: pointer, touch: true)
                } else {
                    pressDown(at: start, pointer: pointer, touch: true)
                }
                let what = pressOnClose ? "on a ×"
                    : gesture?.source == .grip ? pillControl(at: start).map { "on \($0) (it moves the pill, as the grip does)" } ?? "on the grip"
                    : gesture == nil ? "with nothing to drag" : tabBar ? "on a tab" : "on an app"
                touchDragStart = pointer
                let frame = panel.frame
                touchLog.notice("touch: drag began \(what, privacy: .public) on the \(self.styleName, privacy: .public): at \(Int(start.x), privacy: .public),\(Int(start.y), privacy: .public) in the panel (\(Int(frame.minX), privacy: .public),\(Int(frame.minY), privacy: .public) \(Int(frame.width), privacy: .public)x\(Int(frame.height), privacy: .public)), \(Int(pointer.x), privacy: .public),\(Int(pointer.y), privacy: .public) on screen; the finger is at \(Int(location.x), privacy: .public),\(Int(location.y), privacy: .public) in the panel")
            }
            let pointer = screen(location)
            if tabBar { _ = pressMoved(to: pointer) } else { pressDragged(to: pointer) }
            // A finger lifted over the button it started on would also be a tap on it.
            if drag?.moving == true || gesture?.phase == .lifted { suppressClick = true }
        case .ended, .cancelled:
            guard touchPressing else { return }
            touchPressing = false
            if phase == .cancelled {
                gesture?.cancel()
                lift?.cancel()
            }
            let pointer = screen(location)
            let release = tabBar ? pressEnded(at: pointer) : pressUp(at: pointer, hover: NSEvent.mouseLocation)
            // A tap that wandered a little (under the lift's threshold) is still a tap on its button.
            if release != .click {
                suppressClick = true
                DispatchQueue.main.async { [weak self] in self?.suppressClick = false }
            }
            touchState.pressEnded(at: now)
            scheduleTouchCheck()
            let outcome = release.map { "\($0)" } ?? "nothing"
            let travel = touchDragStart.map { hypot(pointer.x - $0.x, pointer.y - $0.y) } ?? 0
            touchDragStart = nil
            touchLog.notice("touch: drag \(phase == .cancelled ? "cancelled" : "ended", privacy: .public) on the \(self.styleName, privacy: .public) at \(Int(pointer.x), privacy: .public),\(Int(pointer.y), privacy: .public) on screen, \(Int(travel), privacy: .public) pt from its start: \(outcome, privacy: .public)")
        }
    }

    /// A finger held on app `id` (the pill's long press): its menu, as a right-click on it shows. macOS may send
    /// that right-click for the same hold (`showTabMenu`); `openMenu` shows one menu.
    private func touchMenu(_ id: WindowID) {
        fingerOn()
        guard drag == nil, !picking, let view = panel?.contentView,
              let index = model.snapshot?.choices.firstIndex(where: { $0.id == id }) else {
            let why = drag != nil ? "the finger has moved: a drag is under way" : picking ? "the stack picker is open" : "the app is gone"
            touchLog.notice("touch: long press on an app on the \(self.styleName, privacy: .public): no menu, \(why, privacy: .public)")
            return
        }
        var location = tabCenter(index)
        if !view.isFlipped { location.y = view.bounds.height - location.y }
        // Lifting the finger after the menu would also be a tap on the app's button: held back a moment.
        suppressClick = true
        _ = openMenu(id, in: view, at: location, how: "touch: long press")
        acceptClicksSoon()
    }

    /// Ends `suppressClick` after a long press: a moment later, and not before the menu is closed (`menuOpen`).
    private func acceptClicksSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            if self?.menuOpen == false { self?.suppressClick = false }
        }
    }

    /// The tab menu of app `id` at `location` in `view`, from a long press or a right-click (`how`, for the log).
    /// One per hold while a touch screen is connected (`TouchPill.MenuGate`); without one, as before. True when
    /// the request was handled, shown or not.
    private func openMenu(_ id: WindowID, in view: NSView, at location: NSPoint, how: String) -> Bool {
        guard let onTabMenu else { return false }
        if TouchScreens.connected {
            guard menuGate.request(at: now) else {
                touchLog.notice("\(how, privacy: .public) on an app on the \(self.styleName, privacy: .public): a menu was just asked for, or is open: not another")
                return true
            }
            touchLog.notice("\(how, privacy: .public) on an app on the \(self.styleName, privacy: .public): its menu")
        }
        menuPID = model.snapshot?.choices.first { $0.id == id }?.pid
        touched()
        onTabMenu(id, view, location)
        return true
    }

    /// The centre of tab `index` in the panel (top-left).
    private func tabCenter(_ index: Int) -> CGPoint {
        if model.tabBar {
            let tabs = model.tabBarTabs()
            return CGPoint(x: tabs.start + tabs.step * (CGFloat(index) + 0.5), y: tabs.height / 2)
        }
        let vertical = model.docking >= 0.5
        let tabs = model.pillTabs(vertical: vertical)
        let along = tabs.start + tabs.step * (CGFloat(index) + 0.5)
        return vertical ? CGPoint(x: model.origin.x + model.size.width / 2, y: model.origin.y + along)
            : CGPoint(x: model.origin.x + along, y: model.origin.y + model.size.height / 2)
    }
    /// A tab menu is open (`StackBar.isShowingMenu`). For a pill a finger opened it counts as a finger on it: no
    /// shrinking meanwhile. When it closes, what its item did is this pill's own action, if it asked for it.
    var menuOpen = false {
        didSet {
            guard menuOpen != oldValue else { return }
            if menuOpen {
                menuGate.opened()
                if touchState.isOpen {
                    touchState.pressBegan(at: now)
                    scheduleTouchCheck()
                }
            } else {
                if suppressClick { acceptClicksSoon() }
                menuGate.closed(at: now)
                if let menuPID { touchState.acted(on: [menuPID], at: now) }
                menuPID = nil
                if touchState.isOpen {
                    touchState.pressEnded(at: now)
                    scheduleTouchCheck()
                }
            }
        }
    }

    /// A right-click at `point` (panel coordinates, top-left origin): by the mouse, or by macOS for a finger
    /// held still. True when it was on a tab.
    func showTabMenu(at point: CGPoint, in view: NSView, location: NSPoint) -> Bool {
        guard drag == nil, !picking, let index = tabIndex(at: point),
              let id = model.snapshot?.choices[safe: index]?.id else { return false }
        return openMenu(id, in: view, at: location, how: "\(Self.input): right-click")
    }

    /// The pill's hide or style button at `location` (panel coordinates, top-left), for the log: a drag that
    /// starts on either moves the pill, as the grip does.
    private func pillControl(at location: CGPoint) -> String? {
        guard !tabBar, model.expansion > 0 else { return nil }
        let vertical = model.docking >= 0.5
        let tabs = model.pillTabs(vertical: vertical)
        let count = CGFloat(max(1, model.snapshot?.choices.count ?? 1))
        let buttons = 2 * tabs.start + tabs.step * count
        let along = vertical ? location.y - model.origin.y : location.x - model.origin.x
        guard along >= buttons else { return nil }
        // Horizontal: the style button, then hide. Docked: hide, then the style button.
        return (along < buttons + model.close) != vertical ? "the style button" : "the hide button"
    }

    /// The same path as clicking the tab: the highlight moves at once, then the window is raised. Its app coming
    /// forward is the pill's own doing (`focusMoved`).
    private func activate(_ id: WindowID) {
        actedOn(id)
        if model.snapshot?.selected != id { holdThroughSwitch() }
        select(id)
        onSelect?(id)
    }

    /// The tab at `point` (panel coordinates, top-left origin), or nil.
    private func tabIndex(at point: CGPoint) -> Int? {
        guard let count = model.snapshot?.choices.count, count > 0 else { return nil }
        if tabBar {
            let tabs = model.tabBarTabs()
            guard point.y >= 0, point.y <= tabs.height else { return nil }
            return TabStrip.index(at: point.x, start: tabs.start, step: tabs.step, count: count)
        }
        let local = CGPoint(x: point.x - model.origin.x, y: point.y - model.origin.y)
        guard CGRect(origin: .zero, size: model.size).contains(local) else { return nil }
        let vertical = model.docking >= 0.5
        let tabs = model.pillTabs(vertical: vertical)
        guard (vertical ? local.x : local.y) <= tabs.across + 8 * model.scale else { return nil }
        return TabStrip.index(at: vertical ? local.y : local.x, start: tabs.start, step: tabs.step, count: count)
    }

    /// True when the app of the tab's window can open every dragged file.
    private func opens(_ index: Int) -> Bool {
        guard var session = dropSession, !session.urls.isEmpty, let choice = model.snapshot?.choices[safe: index] else { return false }
        if let known = session.opens[choice.pid] { return known }
        var result = false
        if let app = NSRunningApplication(processIdentifier: choice.pid)?.bundleURL?.resolvingSymlinksInPath().path {
            result = session.urls.allSatisfy { url in
                NSWorkspace.shared.urlsForApplications(toOpen: url).contains { $0.resolvingSymlinksInPath().path == app }
            }
        }
        session.opens[choice.pid] = result
        dropSession = session
        return result
    }

    func dragMoved(_ info: NSDraggingInfo, at point: CGPoint) -> NSDragOperation {
        guard let panel, panel.isVisible, picking == false, drag == nil else { return [] }
        if dropSession?.sequence != info.draggingSequenceNumber {
            let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                           options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            guard TabStrip.content(files: urls.count, types: info.draggingPasteboard.types?.map(\.rawValue) ?? []) != .nothing else {
                dragEnded()
                return []
            }
            springWork?.cancel()
            dropSession = DropSession(sequence: info.draggingSequenceNumber, urls: urls)
            if !tabBar { setExpanded(true) }
        }
        let index = tabIndex(at: point)
        if index != dropSession?.tab {
            dropSession?.tab = index
            springWork?.cancel()
            springWork = nil
            let springs = UserDefaults.standard.object(forKey: "com.apple.springing.enabled") as? Bool != false
            if springs, let index, index != dropSession?.sprung, let id = model.snapshot?.choices[safe: index]?.id {
                // Resting on a tab raises its window, as the Dock and Finder spring-load. The drag goes on,
                // so the files can be dropped into the window itself.
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.dropSession?.tab == index else { return }
                    self.dropSession?.sprung = index
                    self.activate(id)
                }
                springWork = work
                let delay = TabStrip.springDelay(UserDefaults.standard.object(forKey: "com.apple.springing.delay") as? Double)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            }
        }
        let accepts = index.map(opens) ?? false
        let target = index.map { StackBarModel.DropTarget(index: $0, accepts: accepts) }
        if model.dropTarget != target { model.dropTarget = target }
        return accepts ? .copy : []
    }

    func canDrop(_ info: NSDraggingInfo, at point: CGPoint) -> Bool {
        guard dropSession?.sequence == info.draggingSequenceNumber, let index = tabIndex(at: point) else { return false }
        return opens(index)
    }

    /// Opens the files with the tab's app, as dropping them on its Dock icon would. The app decides
    /// which of its windows gets them; its window in this stack is raised first.
    func drop(_ info: NSDraggingInfo, at point: CGPoint) -> Bool {
        guard canDrop(info, at: point), let session = dropSession, let index = tabIndex(at: point),
              let choice = model.snapshot?.choices[safe: index],
              let app = NSRunningApplication(processIdentifier: choice.pid)?.bundleURL else { return false }
        if session.sprung != index { activate(choice.id) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(session.urls, withApplicationAt: app, configuration: configuration)
        dragEnded()
        return true
    }

    func dragEnded() {
        springWork?.cancel()
        springWork = nil
        guard dropSession != nil || model.dropTarget != nil else { return }
        dropSession = nil
        model.dropTarget = nil
        updateProximity(at: NSEvent.mouseLocation)
    }

    // MARK: Dragging a tab to another zone

    /// A press on the tab bar at `location` (panel coordinates, top-left origin). Tracks it until the
    /// button is released; the click itself goes on to the tab as usual.
    func tabBarPressed(at location: CGPoint) {
        guard tabBar, let panel, panel.isVisible else { return }
        endPress()
        beginPress(at: location, pointer: NSEvent.mouseLocation)
        guard gesture != nil else { return }
        pressMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self else { return event }
            if event.type == .leftMouseDragged {
                _ = self.pressMoved(to: NSEvent.mouseLocation)
            } else {
                _ = self.pressEnded(at: NSEvent.mouseLocation)
                self.removePressMonitor()
            }
            return event
        }
    }

    /// Where the × of tab bar tab `index` takes clicks, in panel coordinates (top-left origin), as in `TabBarContent`.
    private func tabBarCloseRect(_ index: Int) -> CGRect? {
        guard tabBar, model.closeButtons != .off else { return nil }
        let tabs = model.tabBarTabs()
        guard tabs.step >= 70 else { return nil }
        let right = tabs.start + tabs.step * CGFloat(index + 1)
        let size: CGFloat = model.touchOpen ? min(TouchPill.target, tabs.height) : 16
        let trailing: CGFloat = model.touchOpen ? max(0, 16 - size / 2) : 8
        return CGRect(x: right - trailing - size, y: (tabs.height - size) / 2, width: size, height: size)
            .insetBy(dx: -1, dy: -1)
    }

    /// Where the × of pill tab `index` takes clicks, in panel coordinates (top-left origin), when the pill can show it.
    private func pillCloseRect(_ index: Int) -> CGRect? {
        guard !tabBar, model.expansion >= 0.75, model.closeButtons != .off else { return nil }
        let vertical = model.docking >= 0.5
        let tabs = model.pillTabs(vertical: vertical)
        let rowHeight = vertical ? tabs.step : model.row
        let along = tabs.start + tabs.step * CGFloat(index)
        let cell = CGPoint(x: model.origin.x + (vertical ? tabs.side : along), y: model.origin.y + (vertical ? along : tabs.side))
        if model.touchOpen {
            // At the cell's end, a finger's size, where there is room for it (`TabContent`).
            let width = vertical ? tabs.across : tabs.step
            guard let target = TouchPill.closeTarget(in: CGSize(width: width, height: rowHeight), scale: model.scale) else { return nil }
            return CGRect(x: cell.x + width - 2 * model.scale - target, y: cell.y + (rowHeight - target) / 2,
                          width: target, height: target)
        }
        let origin = StackBarModel.pillCloseOrigin(rowHeight: rowHeight, scale: model.scale, expansion: model.expansion)
        let size = StackBarModel.pillCloseSize * model.scale
        return CGRect(x: cell.x + origin.x, y: cell.y + origin.y, width: size, height: size).insetBy(dx: -1, dy: -1)
    }

    /// Starts classifying a press at `location` (panel coordinates, top-left origin); `pointer` on screen.
    /// An app entry (its whole cell, on a docked pill the pill's whole width) can be lifted; on the pill, anything else
    /// is the grip that moves it.
    /// The tab bar has no grip: its style button stays a plain button.
    private func beginPress(at location: CGPoint, pointer: CGPoint, touch: Bool = false) {
        gesture = nil
        pressedChoice = nil
        pressOnEndGrip = false
        pressByFinger = touch
        // By the ×'s place, not SwiftUI's hover: that can outlive the pointer (a tab bar appearing under a
        // resting pointer kept a × hovered after the pointer moved on, and its press then lifted nothing).
        // A finger never hovers: a × it can press is one that shows anyway (opened by touch, or Always).
        let closeShows = !touch || model.touchOpen || model.closeButtons == .always
        pressOnClose = closeShows
            && tabIndex(at: location).flatMap { tabBar ? tabBarCloseRect($0) : pillCloseRect($0) }?.contains(location) == true
        guard !pressOnClose, let snapshot = model.snapshot, !picking, dropSession == nil else { return }
        pressedChoice = tabIndex(at: location).flatMap { snapshot.choices[safe: $0] }
        let dragsOut = TabDragPreference.enabled
        // Where a lifted entry can be dragged back to: the tab bar, or the pill as it is when expanded
        // (it is, under the pointer), so it stays the same size if it collapses during the drag.
        let home = tabBar ? panel?.frame : pillFrame.union(frame(expansion: 1, docking: dockTarget))
        if tabBar {
            guard pressedChoice != nil, dragsOut else { return }
            gesture = TabLiftGesture(source: .entry, press: pointer, home: home)
            return
        }
        // The pill's end without the buttons (left, or top when docked) is a grip even over the first icon.
        let vertical = model.docking >= 0.5
        let along = vertical ? location.y - model.origin.y : location.x - model.origin.x
        let fingerGrip = touch ? TouchPill.endGrip(step: model.pillTabs(vertical: vertical).step, open: model.expansion >= 0.5) : 0
        let source = TabLiftGesture.pillSource(along: along, length: vertical ? model.size.height : model.size.width,
                                               onEntry: pressedChoice != nil && dragsOut, minimumGrip: fingerGrip)
        if source == .grip, pressedChoice != nil, dragsOut {
            // A click there is a click on the pill, not on that app.
            pressedChoice = nil
            pressOnEndGrip = true
        }
        gesture = TabLiftGesture(source: source, press: pointer, home: home)
    }

    /// The pointer moved with the button down. Returns the press's phase (nil when no press is tracked).
    private func pressMoved(to pointer: CGPoint) -> TabLiftGesture.Phase? {
        guard var gesture else { return nil }
        let before = gesture.phase
        let phase = gesture.update(pointer: pointer)
        self.gesture = gesture
        switch (before, phase) {
        case (.lifted, .lifted):
            lift?.move(to: pointer, reach: reach(of: gesture, at: pointer))
        case (_, .lifted):
            liftPressedTab(at: pointer)
        case (.lifted, .docked):
            // Dragged back over its tab bar or pill: the lift is undone at once; the press goes on.
            if let id = pressedChoice?.id, lift?.window == id { lift?.putBack() }
            model.lifted = nil
        default:
            break
        }
        return self.gesture?.phase
    }

    /// The pull passed the threshold: the pressed entry's window is lifted. Its tab dims until the drop
    /// moves the window or the lift is cancelled.
    private func liftPressedTab(at pointer: CGPoint) {
        guard let choice = pressedChoice, let snapshot = model.snapshot, let lift, let gesture else {
            self.gesture?.cancel()
            return
        }
        suppressClick = true
        model.lifted = choice.id
        model.pulledOut = true
        lift.begin(.init(zone: snapshot.zone, window: choice.id, title: choice.title, icon: model.icons[choice.pid],
                         home: gesture.press, byFinger: pressByFinger), at: pointer, reach: reach(of: gesture, at: pointer)) { [weak self] in
            guard let self else { return }
            self.gesture?.cancel()
            self.model.lifted = nil
        }
    }

    private func reach(of gesture: TabLiftGesture, at pointer: CGPoint) -> TabLift.Reach {
        .init(isHome: gesture.isHome(pointer), distance: gesture.distanceFromHome(pointer))
    }

    /// The button was released. Returns what the press was (nil when no press is tracked).
    private func pressEnded(at pointer: CGPoint) -> TabLiftGesture.Release? {
        guard let gesture else { return nil }
        self.gesture = nil
        let release = gesture.release
        let lifted = pressedChoice?.id
        pressedChoice = nil
        model.pulledOut = false
        switch release {
        case .drop:
            // The dropped window is focused in its new zone: the pill's own doing.
            if let lifted { actedOn(lifted) }
            let dropped = lift?.window == lifted && lift?.finish(at: pointer, reach: reach(of: gesture, at: pointer)) == true
            if dropped, let lifted {
                // The tab stays dimmed until its window has left this stack (`update`), or a moment passes.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    if self?.model.lifted == lifted, self?.lift?.window != lifted { self?.model.lifted = nil }
                }
            } else {
                model.lifted = nil
            }
        case .nothing:
            model.lifted = nil
        case .click, .pillMoved:
            return release
        }
        // Whatever the release lands on, it isn't a click on the tab.
        suppressClick = true
        DispatchQueue.main.async { [weak self] in self?.suppressClick = false }
        return release
    }

    /// Stops tracking a press (the panel is going away): a lift in progress is cancelled.
    private func endPress() {
        if gesture?.phase == .lifted, let lifted = pressedChoice?.id, lift?.window == lifted { lift?.cancel() }
        gesture = nil
        pressedChoice = nil
        model.lifted = nil
        model.pulledOut = false
        removePressMonitor()
    }

    private func removePressMonitor() {
        if let pressMonitor { NSEvent.removeMonitor(pressMonitor) }
        pressMonitor = nil
    }

    // MARK: Stack picker

    func beginPicking(ended: @escaping () -> Void) {
        guard let panel, let snapshot = model.snapshot else { ended(); return }
        if picking { endPicking() }
        picking = true
        onPickingEnded = ended
        model.filter = ""
        model.pickerIndex = snapshot.choices.firstIndex { $0.id == snapshot.selected } ?? 0
        setExpanded(true)
        // The picker takes the keyboard, so it comes in front of everything while it is open.
        applyLevel()
        panel.allowsKey = true
        // A non-activating panel can take the keyboard without bringing Multisway forward.
        panel.makeKeyAndOrderFront(nil)
        orderShadow()
        pickMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.picking, event.window === self.panel else { return event }
            self.handlePickerKey(event)
            return nil
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                                object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.endPicking() }
        }
        announceHighlight()
    }

    func endPicking() {
        guard picking else { return }
        picking = false
        if let pickMonitor { NSEvent.removeMonitor(pickMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        pickMonitor = nil
        resignObserver = nil
        model.pickerIndex = nil
        model.filter = ""
        if let panel {
            panel.allowsKey = false
            applyLevel()
            if panel.isKeyWindow {
                // Give the keyboard back to the app the user was in, and keep the pill on screen.
                panel.orderOut(nil)
                panel.orderFrontRegardless()
                orderShadow()
            }
        }
        onNeedsOrder?()
        let ended = onPickingEnded
        onPickingEnded = nil
        ended?()
        updateProximity(at: NSEvent.mouseLocation)
    }

    private var pickerMatches: [Int] {
        guard let choices = model.snapshot?.choices else { return [] }
        let filter = model.filter.trimmingCharacters(in: .whitespaces)
        return choices.indices.filter { index in
            filter.isEmpty || choices[index].title.localizedCaseInsensitiveContains(filter)
                || choices[index].appName.localizedCaseInsensitiveContains(filter)
        }
    }

    private func handlePickerKey(_ event: NSEvent) {
        guard let choices = model.snapshot?.choices, !choices.isEmpty else { endPicking(); return }
        let matches = pickerMatches
        func step(_ delta: Int) {
            guard !matches.isEmpty else { NSSound.beep(); return }
            let position = matches.firstIndex(of: model.pickerIndex ?? matches[0]) ?? 0
            model.pickerIndex = matches[(position + delta + matches.count) % matches.count]
            announceHighlight()
        }
        switch Int(event.keyCode) {
        case 53: endPicking()                                              // Escape
        case 36, 76:                                                       // Return, Enter
            if let index = model.pickerIndex, matches.contains(index) { choose(choices[index].id) } else { NSSound.beep() }
        case 123, 126: step(-1)                                            // ← ↑
        case 124, 125, 48: step(event.modifierFlags.contains(.shift) ? -1 : 1)  // → ↓ Tab
        case 51:                                                           // Delete
            if !model.filter.isEmpty { model.filter.removeLast() }
            model.pickerIndex = pickerMatches.first ?? model.pickerIndex
        default:
            guard let text = event.charactersIgnoringModifiers, !text.isEmpty,
                  event.modifierFlags.intersection([.command, .control]).isEmpty else { return }
            if model.filter.isEmpty, let digit = Int(text), (1...9).contains(digit) {
                if choices.indices.contains(digit - 1) { choose(choices[digit - 1].id) } else { NSSound.beep() }
                return
            }
            guard text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return }
            model.filter += text
            if let first = pickerMatches.first { model.pickerIndex = first; announceHighlight() } else { NSSound.beep() }
        }
    }

    private func choose(_ id: WindowID) {
        let select = onSelect
        endPicking()
        select?(id)
    }

    private func announceHighlight() {
        guard NSWorkspace.shared.isVoiceOverEnabled, let index = model.pickerIndex,
              let choices = model.snapshot?.choices, choices.indices.contains(index) else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: "\(choices[index].title), \(index + 1) of \(choices.count)",
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func makePanel() -> StackPanel {
        passThroughWritten = false
        let window = StackPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: true)
        window.title = "Window Stack"
        // At the normal level, ordered just above the stack's selected window (`order(above:)`), so any
        // window in front of that window covers the tabs as well.
        window.level = .normal
        window.isFloatingPanel = false
        window.isOpaque = false
        window.backgroundColor = .clear
        // The pill draws its own shadow (`StackBarContent`): the panel is larger than the pill, so a
        // window shadow would outline the whole panel.
        window.hasShadow = false
        window.hidesOnDeactivate = false
        // Tabs work also while an alert of Multisway's own waits for an answer.
        window.worksWhenModal = true
        window.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
        window.isReleasedWhenClosed = false
        let host = StackBarHost(rootView: StackBarContent(model: model, onSelect: { [weak self] id in
            #if DEBUG
            StackPanelTrace.note("tab clicked: moving=\(self?.drag?.moving == true) suppressClick=\(self?.suppressClick == true)")
            #endif
            guard let self else { return }
            let input = Self.input
            guard self.drag?.moving != true, !self.suppressClick else {
                if TouchScreens.connected {
                    self.touchLog.notice("\(input, privacy: .public): an app's button on the \(self.styleName, privacy: .public) after a drag or a menu: ignored")
                }
                return
            }
            if Self.inputIsTouch {
                self.touchSelect(id)
            } else {
                if TouchScreens.connected {
                    self.touchLog.notice("\(input, privacy: .public): an app's button on the \(self.styleName, privacy: .public): switches to its window")
                }
                self.activate(id)
            }
        }, onClose: { [weak self] id in
            guard let self else { return }
            if Self.inputIsTouch {
                self.fingerOn()
                self.touched()
                guard self.touchState.takesClose(at: self.now) else {
                    self.touchLog.notice("touch: × on an app right after the tap that opened the \(self.styleName, privacy: .public): ignored")
                    return
                }
            }
            if TouchScreens.connected {
                self.touchLog.notice("\(Self.input, privacy: .public): × on an app on the \(self.styleName, privacy: .public): closes its window")
            }
            self.close(id)
        }, onDismiss: { [weak self] in
            guard let self else { return }
            if Self.inputIsTouch { self.fingerOn() }
            // A press that moved the pill (from either button, as from the grip) ends over the button it began on.
            guard self.drag?.moving != true, !self.suppressClick else {
                if TouchScreens.connected {
                    self.touchLog.notice("\(Self.input, privacy: .public): the pill's hide button after a drag or a menu: ignored")
                }
                return
            }
            if TouchScreens.connected { self.touchLog.notice("\(Self.input, privacy: .public): the pill's hide button") }
            self.dismiss()
        }, onToggleStyle: { [weak self] in
            guard let self else { return }
            if Self.inputIsTouch { self.fingerOn() }
            guard self.drag?.moving != true, !self.suppressClick else {
                if TouchScreens.connected {
                    self.touchLog.notice("\(Self.input, privacy: .public): the style button after a drag or a menu: ignored")
                }
                return
            }
            if TouchScreens.connected { self.touchLog.notice("\(Self.input, privacy: .public): the style button") }
            self.onToggleStyle?()
        }, onTouchTap: { [weak self] in
            self?.touchTap()
        }, onTouchDrag: { [weak self] phase, start, location in
            self?.touchDrag(phase, start: start, location: location)
        }, onTouchMenu: { [weak self] id in
            self?.touchMenu(id)
        }))
        // The panel owns geometry. Don't let SwiftUI's changing ideal size also resize it.
        host.sizingOptions = []
        // Files dragged from Finder or any app: spring-loading and drops on a tab. Pictures out of a web page and
        // promised files: spring-loading only.
        host.drops = self
        host.registerForDraggedTypes([.fileURL] + TabStrip.passingTypes.map { NSPasteboard.PasteboardType($0) })
        window.contentView = host
        panel = window
        return window
    }

    private func dismiss() {
        guard drag?.moving != true, !suppressClick, let snapshot = model.snapshot else { return }
        dismissed = (snapshot.memberIDs, snapshot.snapRevision)
        hide()
    }

    private func resetPresentation() {
        stopMotion()
        drag = nil
        dragCenter = nil
        suppressClick = false
        expansionTarget = 0
        expansionStart = nil
        selectionSlide = nil
        model.selectionPosition = nil
        model.expansion = 0
        resetTouch()
    }

    private func startMonitoring() {
        let movement: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: movement) { [weak self] _ in
            self?.updateProximity(at: NSEvent.mouseLocation)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: movement.union([.leftMouseDown, .leftMouseUp])
        ) { [weak self] event in
            self?.track(event)
            return event
        }
    }

    private func track(_ event: NSEvent) {
        guard let panel, panel.isVisible, !tabBar else { return }
        let pointer = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown where event.window === panel:
            pressDown(at: CGPoint(x: event.locationInWindow.x, y: panel.frame.height - event.locationInWindow.y),
                      pointer: pointer)
        case .leftMouseDragged where drag != nil && !pressOnClose:
            pressDragged(to: pointer)
        case .leftMouseUp:
            _ = pressUp(at: pointer, hover: pointer)
        default:
            updateProximity(at: pointer)
        }
    }

    /// A press on the pill at `location` (panel coordinates, top-left), `pointer` on screen: by the mouse, or
    /// by a finger (`touchDrag`, with positions from the touch).
    private func pressDown(at location: CGPoint, pointer: CGPoint, touch: Bool = false) {
        guard let panel else { return }
        let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        drag = Drag(pointer: pointer, center: center, edgeGapAtCapture: placement.dock.map {
            StackPillPlacement.edgeGap(at: center.x, on: $0, in: bounds)
        })
        suppressClick = false
        beginPress(at: location, pointer: pointer, touch: touch)
    }

    private func pressDragged(to pointer: CGPoint) {
        guard drag != nil, !pressOnClose else { return }
        // Only the grip moves the pill; an app entry waits for its lift (no press is tracked while
        // the stack picker is open, and then the pill moves as before). A press on a × moves nothing.
        switch pressMoved(to: pointer) {
        case .movingPill?, nil: moveDrag(to: pointer)
        case .pending?, .lifted?, .docked?, .cancelled?: break
        }
    }

    /// The press ended at `pointer`; `hover` is where the pointer is (the same for the mouse; for a finger,
    /// where the pointer was left), for whether the pill stays expanded.
    private func pressUp(at pointer: CGPoint, hover: CGPoint) -> TabLiftGesture.Release? {
        pressOnClose = false
        if pressOnEndGrip {
            pressOnEndGrip = false
            suppressClick = true
            DispatchQueue.main.async { [weak self] in self?.suppressClick = false }
        }
        let release = pressEnded(at: pointer)
        if drag?.moving == true {
            // A cancelled press leaves the pill where it was.
            if release == nil || release == .pillMoved {
                moveDrag(to: pointer)
                placement.remember(dragCenter ?? placement.center(in: bounds), in: bounds)
            }
            dragCenter = nil
            suppressClick = true
            DispatchQueue.main.async { [weak self] in self?.suppressClick = false }
        }
        drag = nil
        layoutPanel()
        updateProximity(at: hover)
        return release
    }

    private func moveDrag(to pointer: CGPoint) {
        guard var drag, let snapshot = model.snapshot else { return }
        let dx = pointer.x - drag.pointer.x
        let dy = pointer.y - drag.pointer.y
        guard drag.moving || hypot(dx, dy) >= 4 else { return }
        drag.moving = true
        let center = CGPoint(x: drag.center.x + dx, y: drag.center.y + dy)
        let previousDock = placement.dock
        let side = placement.dock ?? snapshot.dockEdges.min {
            StackPillPlacement.edgeGap(at: center.x, on: $0, in: bounds)
                < StackPillPlacement.edgeGap(at: center.x, on: $1, in: bounds)
        }
        let gap = side.map { StackPillPlacement.edgeGap(at: center.x, on: $0, in: bounds) }
            ?? .greatestFiniteMagnitude
        let captureDistance = StackPillPlacement.edgeCaptureDistance(expandedWidth: sizes(expansion: 1).horizontal.width,
                                                                    in: bounds)
        if let capture = drag.edgeGapAtCapture {
            let releaseDistance = max(capture + min(64, bounds.width * 0.22), captureDistance + 10)
            if gap >= releaseDistance {
                drag.edgeGapAtCapture = nil
                setDock(nil)
            }
        }
        if drag.edgeGapAtCapture == nil,
           let nearest = snapshot.dockEdges.min(by: {
               StackPillPlacement.edgeGap(at: center.x, on: $0, in: bounds)
                   < StackPillPlacement.edgeGap(at: center.x, on: $1, in: bounds)
           }) {
            let nearestGap = StackPillPlacement.edgeGap(at: center.x, on: nearest, in: bounds)
            if nearestGap <= captureDistance {
                drag.edgeGapAtCapture = nearestGap
                setDock(nearest)
            }
        }
        if placement.dock != previousDock { drag.centerCaptured = false }
        dragCenter = StackPillPlacement.magnetizeCenter(center, in: bounds, dock: placement.dock,
                                                       captured: &drag.centerCaptured)
        self.drag = drag
        setExpanded(true)
        layoutPanel()
    }

    /// The pill as it is drawn. `pillFrame` is the box around it, which the round ends of a glass pill don't fill.
    private var pillShape: Path { RoundedRectangle(cornerRadius: model.pillRadius).path(in: pillFrame) }

    /// The panel is larger than the pill. Clicks outside the pill go to the window below, also while the stack picker is
    /// open (the picker then closes). A panel of the pill's own size (`compactPanel`), a pill a finger opened and, with a
    /// touch screen, the picker take input wherever the pointer is: a finger never moves the pointer onto the pill. Only the pointer itself in a corner beside a round end lets input
    /// through there; a finger's tap in that corner is used up.
    private func updateMousePassThrough(at pointer: CGPoint = NSEvent.mouseLocation) {
        guard let panel else { return }
        let ignores = covered || (!tabBar && drag == nil && !(picking && TouchScreens.connected) && !touchState.isOpen
                                  && !pillShape.contains(pointer)
                                  && (!compactPanel || pillFrame.contains(pointer)))
        // Until the flag has been written, clicks go through wherever the panel looks empty to the window server
        // (`BackgroundTint`). That is right for the corners under a tab bar, but a clear pill looks empty all over.
        if !tabBar, !passThroughWritten {
            passThroughWritten = true
            panel.ignoresMouseEvents = !ignores
        }
        if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    private func updateProximity(at pointer: CGPoint) {
        guard !menuOpen else { return }
        updateMousePassThrough(at: pointer)
        guard let panel, panel.isVisible, drag == nil, !tabBar else { return }
        // Opened by a finger: open until it shrinks (`TouchPill.State`), wherever the pointer is.
        if touchState.isOpen {
            if model.pointerTab != nil { model.pointerTab = nil }
            setExpanded(true)
            return
        }
        let local = CGPoint(x: pointer.x - panel.frame.minX, y: panel.frame.maxY - pointer.y)
        let under = pillFrame.contains(pointer) ? tabIndex(at: local).flatMap { model.snapshot?.choices[safe: $0]?.id } : nil
        if model.pointerTab != under { model.pointerTab = under }
        let expanded = expansionTarget == 1
        // Hold the expanded state through the entire motion, including while
        // the pill grows inward from a screen edge.
        let collapsed = frame(expansion: 0, docking: dockTarget)
        let hitFrame = expanded ? collapsed.union(frame(expansion: 1, docking: dockTarget)) : collapsed
        setExpanded(picking || dropSession != nil
                    || StackPillPlacement.hoverBounds(hitFrame, expanded: expanded).contains(pointer))
    }

    private func setExpanded(_ expanded: Bool) {
        let target: CGFloat = expanded ? 1 : 0
        guard expansionTarget != target else { return }
        // Collapsing, no × can be under the pointer. The panel may shrink to the pill (`compactPanel`) before
        // SwiftUI sees the pointer leave one, and a press would then count as on a ×.
        if !expanded, model.hoveringClose != nil { model.hoveringClose = nil }
        expansionStart = (model.expansion, CACurrentMediaTime())
        expansionTarget = target
        startMotion()
    }

    private func setDock(_ side: ZoneSide?) {
        guard placement.dock != side else { return }
        placement.dock = side
        startMotion()
    }

    private func startMotion() {
        if MotionPreference.reduce {
            finishSelectionSlide()
            expansionStart = nil
            model.expansion = expansionTarget
            touchStart = nil
            model.touch = touchTarget
            dockProgress = dockTarget
            model.docking = abs(dockProgress)
            layoutPanel()
            stopMotion()
            return
        }
        guard displayLink == nil, selectionSlide != nil || fadeStarted != nil || model.expansion != expansionTarget
                || model.touch != touchTarget || dockProgress != dockTarget,
              let panel else { return }
        lastFrameTime = CACurrentMediaTime()
        let link = panel.displayLink(target: self, selector: #selector(advance(_:)))
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func advance(_ link: CADisplayLink) {
        let time = link.targetTimestamp
        let elapsed = min(1.0 / 30.0, max(0, time - (lastFrameTime ?? time)))
        lastFrameTime = time
        let previousExpansion = model.expansion
        let previousDock = dockProgress
        let previousTouch = model.touch
        if let touchStart {
            // Toward the touch size and back, at the pace of the hover expansion.
            let duration = (touchTarget == 1 ? 0.27 : 0.23) * hoverTimeScale
            let t = min(max((time - touchStart.time) / duration, 0), 1)
            let eased = 1 - pow(1 - t, 4)
            model.touch = t == 1 ? touchTarget : touchStart.value + (touchTarget - touchStart.value) * eased
            if t == 1 { self.touchStart = nil }
        }
        if let expansionStart {
            // Ease out: most of the travel happens early and the last part settles slowly.
            let duration = (expansionTarget == 1 ? 0.27 : 0.23) * hoverTimeScale
            let t = min(max((time - expansionStart.time) / duration, 0), 1)
            let eased = 1 - pow(1 - t, 4)
            model.expansion = t == 1 ? expansionTarget
                : expansionStart.value + (expansionTarget - expansionStart.value) * eased
            if t == 1 { self.expansionStart = nil }
        }
        if let slide = selectionSlide {
            // Quick to leave and soft to land: most of the way in the first 60 ms.
            let t = min(max((time - slide.start) / 0.2, 0), 1)
            model.selectionPosition = slide.from + (slide.to - slide.from) * (1 - pow(1 - t, 4))
            if t == 1 { finishSelectionSlide() }
        }
        dockProgress = StackPillPlacement.approach(dockProgress, target: dockTarget, response: 18, elapsed: elapsed)
        model.docking = abs(dockProgress)
        if let fadeStarted {
            let t = min(max((time - fadeStarted) / 0.20, 0), 1)
            if !covered {
                panel?.alphaValue = 0.70 + 0.30 * t * t * (3 - 2 * t)
                shadow?.alpha = panel?.alphaValue ?? 1
            }
            if t == 1 { finishFade() }
        }
        if previousExpansion != model.expansion || previousDock != dockProgress || previousTouch != model.touch { layoutPanel() }
        if fadeStarted == nil, selectionSlide == nil, model.expansion == expansionTarget, model.touch == touchTarget,
           dockProgress == dockTarget { stopMotion() }
    }

    private func finishSelectionSlide() {
        if let selectionSlide { model.selectionPosition = selectionSlide.to }
        selectionSlide = nil
    }

    private func finishFade() {
        fadeStarted = nil
        if !covered {
            panel?.alphaValue = 1
            shadow?.alpha = 1
        }
    }

    private func stopMotion() {
        displayLink?.invalidate()
        displayLink = nil
        lastFrameTime = nil
    }

    /// `touch`: how far toward the touch size (`TouchPill`); the current value when nil.
    private func sizes(expansion: CGFloat, touch: CGFloat? = nil) -> (horizontal: CGSize, vertical: CGSize) {
        let count = CGFloat(model.snapshot?.choices.count ?? 0)
        let metrics = TouchPill.metrics(scale: model.scale, expansion: expansion, touch: touch ?? model.touch)
        let row = metrics.row
        let tab = metrics.tab
        // The × and the style button.
        let controls = 2 * metrics.control
        let inset = 8 * model.scale
        return (CGSize(width: min(bounds.width, count * tab + controls + inset), height: row),
                CGSize(width: min(bounds.width, tab + inset), height: min(bounds.height, count * row + controls + inset)))
    }

    private func frame(expansion: CGFloat, docking: CGFloat, touch: CGFloat? = nil) -> CGRect {
        let sizes = sizes(expansion: expansion, touch: touch)
        let center = dragCenter ?? placement.center(in: bounds)
        let horizontal = StackPillPlacement.frame(size: sizes.horizontal, near: center, in: bounds)
        let vertical = StackPillPlacement.frame(size: sizes.vertical, near: center,
                                                dock: docking < 0 ? .left : .right, in: bounds)
        let docking = abs(docking)
        return CGRect(x: horizontal.minX + (vertical.minX - horizontal.minX) * docking,
                      y: horizontal.minY + (vertical.minY - horizontal.minY) * docking,
                      width: horizontal.width + (vertical.width - horizontal.width) * docking,
                      height: horizontal.height + (vertical.height - horizontal.height) * docking)
    }

    private func layoutPanel() {
        guard let panel, model.snapshot != nil, bounds.width >= 44 else { return }
        if tabBar {
            let scale = panel.backingScaleFactor
            let aligned = CGRect(x: (bounds.minX * scale).rounded() / scale, y: (bounds.minY * scale).rounded() / scale,
                                 width: (bounds.width * scale).rounded() / scale, height: (bounds.height * scale).rounded() / scale)
            model.size = aligned.size
            model.canvas = aligned.size
            model.origin = .zero
            pillFrame = aligned
            if aligned != panel.frame { panel.setFrame(aligned, display: false) }
            updateMousePassThrough()
            return
        }
        guard bounds.height >= 44 else { return }
        let sizes = sizes(expansion: model.expansion)
        model.horizontal = sizes.horizontal
        model.vertical = sizes.vertical
        let ideal = frame(expansion: model.expansion, docking: dockProgress)
        // Snap the size to pairs of pixels around a fixed centre, so both edges step together.
        // Rounding each edge on its own lets them step on alternate frames, which reads as a wobble
        // during the slow end of the hover animation.
        let scale = panel.backingScaleFactor
        let pair = 2 / scale
        let width = (ideal.width / pair).rounded() * pair
        let height = (ideal.height / pair).rounded() * pair
        let left = ((ideal.midX - width / 2) * scale).rounded() / scale
        let bottom = ((ideal.midY - height / 2) * scale).rounded() / scale
        let aligned = CGRect(x: left, y: bottom, width: width, height: height)
        // The panel covers every frame the pill can take from here (collapsed and expanded, and docked
        // while docking), plus room for the shadow. It moves only when the pill is dragged or docks,
        // so hovering redraws the pill inside a still window. Resizing the window on every frame of
        // the hover animation let the window and its content update out of step, which flickered.
        var docks: [CGFloat] = [0]
        if dockTarget != 0 { docks.append(dockTarget) }
        if dockProgress != 0 { docks.append(dockProgress < 0 ? -1 : 1) }
        // With a touch screen, also room for the pill a finger opens (`TouchPill`).
        var touches: [CGFloat] = [model.touch]
        if TouchScreens.connected || touchTarget > 0 { touches.append(1) }
        var reach = CGRect.null
        for docking in docks {
            for expansion: CGFloat in [0, 1] {
                for touch in touches { reach = reach.union(frame(expansion: expansion, docking: docking, touch: touch)) }
            }
        }
        reach = reach.union(aligned).insetBy(dx: -shadowMargin, dy: -shadowMargin)
        let envelope = CGRect(x: (reach.minX * scale).rounded(.down) / scale, y: (reach.minY * scale).rounded(.down) / scale,
                              width: 0, height: 0)
        let top = (reach.maxY * scale).rounded(.up) / scale
        let right = (reach.maxX * scale).rounded(.up) / scale
        // With a touch screen, a pill that is still (no hover, touch or dock motion, no press) gets a panel of
        // its own size that takes input: a finger never moves the pointer onto the pill, so the click-through
        // margin would drop its touches on the window below, while a click or tap beside the pill still reaches
        // that window. Moving, it takes the larger panel again.
        let compact = TouchScreens.connected && isStill
        if model.shadowless != TouchScreens.connected { model.shadowless = TouchScreens.connected }
        let room = CGRect(x: envelope.minX, y: envelope.minY, width: right - envelope.minX, height: top - envelope.minY)
        let canvas = compact ? aligned : room
        pillFrame = aligned
        model.size = aligned.size
        model.canvas = canvas.size
        model.origin = CGPoint(x: aligned.minX - canvas.minX, y: canvas.maxY - aligned.maxY)
        if canvas != panel.frame {
            if compact != compactPanel {
                // The pill moves inside the panel as the panel changes size: lay out first, then show both.
                panel.contentView?.layoutSubtreeIfNeeded()
                panel.setFrame(canvas, display: true)
            } else {
                panel.setFrame(canvas, display: false)
            }
        }
        compactPanel = compact
        layoutShadow(in: room)
        updateMousePassThrough()
    }
}

/// Takes the keyboard only while the stack picker is open.
private final class StackPanel: NSPanel {
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }

    /// Liquid Glass drawn lit (bright lines along its top and bottom, a shadow), as macOS does it only in an active
    /// window. This panel is one only while the stack picker is open, so it answers AppKit's question itself, whatever
    /// the background: AppKit doesn't ask again when that changes. The method is undocumented, so the App Store build
    /// leaves it out. There, and on a macOS version that no longer asks, the glass has its plain edge (on such a version
    /// the tab bar's colour also leaves out one pixel more than it has to).
    #if APPSTORE
    static let litGlass = false
    #else
    static let litGlass = true
    @objc(_hasActiveAppearance) private var looksActive: Bool { true }
    #endif

    /// AppKit keeps a window that is ordered in from reaching under the menu bar. The pill's panel is
    /// larger than the pill (room for its shadow, `StackPill.shadowMargin`), so near the top of a zone
    /// that pushed the whole panel, and the pill with it, down. The panel is placed
    /// exactly where `layoutPanel` puts it; the part under the menu bar is transparent.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class StackBarHost<Content: View>: NSHostingView<Content> {
    /// Files dragged over the tabs (`StackPill`'s drop handling).
    weak var drops: StackPill?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The drag's position in the panel, top-left origin.
    private func location(_ sender: NSDraggingInfo) -> CGPoint {
        var point = convert(sender.draggingLocation, from: nil)
        if !isFlipped { point.y = bounds.height - point.y }
        return point
    }

    override func mouseDown(with event: NSEvent) {
        var point = convert(event.locationInWindow, from: nil)
        if !isFlipped { point.y = bounds.height - point.y }
        drops?.tabBarPressed(at: point)
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        var point = convert(event.locationInWindow, from: nil)
        let location = point
        if !isFlipped { point.y = bounds.height - point.y }
        if drops?.showTabMenu(at: point, in: self, location: location) != true { super.rightMouseDown(with: event) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        drops?.dragMoved(sender, at: location(sender)) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        drops?.dragMoved(sender, at: location(sender)) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        drops?.dragEnded()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        drops?.dragEnded()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        drops?.canDrop(sender, at: location(sender)) ?? false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        drops?.drop(sender, at: location(sender)) ?? false
    }

    override func wantsPeriodicDraggingUpdates() -> Bool { true }
}

@MainActor
@Observable
private final class StackBarModel {
    var snapshot: StackSnapshot?
    var expansion: CGFloat = 0
    var docking: CGFloat = 0
    var scale: CGFloat = 1
    var opacity = StackAppearance.defaultOpacity
    /// Reduce Transparency is on: a solid background, whatever `background` says.
    var solid = false
    /// Increase Contrast is on: nearly solid, with a clear outline.
    var highContrast = false
    var background = StackBackground.current
    /// What is drawn: `background`, or the plain colour with Reduce Transparency.
    var surface: StackBackground { solid ? .plain : background }
    /// How strongly the background colour shows with the glass or the blur (`StackBackdrop`). Icons and titles don't fade
    /// with Opacity, or they couldn't be read.
    var tint: Double {
        if solid { return 1 }
        // On the pill it lies under the glass, which takes some of it away.
        let underGlass = background == .glass && !tabBar
        return max(highContrast ? (underGlass ? 1 : 0.9) : 0, background.tint(opacity: opacity, underGlass: underGlass))
    }
    /// How much of the glass is macOS's clear kind (`GlassLayer`): the less Opacity, the more.
    var clarity: Double { surface == .glass && !highContrast ? StackBackground.clarity(opacity: opacity) : 0 }
    func legibleTitle(dimming: Double = 0) -> LegibleTitle { LegibleTitle(tint: tint, clarity: clarity, dimming: dimming) }
    /// The same for the soft shadow around app icons, which have none on glass (`LegibilityShadow`).
    var iconTint: Double { surface == .glass ? 1 : tint }
    var reduceMotion = false
    var selectionPosition: CGFloat?
    /// The tab highlighted by the stack picker, and what the user has typed to filter.
    var pickerIndex: Int?
    var filter = ""
    var badges: Set<pid_t> = []
    /// Apps playing sound: a speaker at the top left of their icon.
    var playing: Set<pid_t> = []
    var size = CGSize.zero
    /// The panel's size and where the pill sits in it (top-left). The tab bar fills its panel.
    var canvas = CGSize.zero
    var origin = CGPoint.zero
    var horizontal = CGSize.zero
    var vertical = CGSize.zero
    var icons: [pid_t: NSImage] = [:]
    /// Drawn as a tab bar strip instead of a pill.
    var tabBar = false
    /// The tab under files being dragged over the stack, and whether a drop there would open them.
    var dropTarget: DropTarget?
    /// The tab whose window is being dragged to another zone: dimmed.
    var lifted: WindowID?
    /// A tab was dragged out during this press, and the button is still down. The tab may be back over its own
    /// place, where nothing is lifted: still no × comes up under the pointer.
    var pulledOut = false
    /// When each tab shows its ×, and the tab whose × is under the pointer.
    var closeButtons = CloseButtonsPreference.Mode.hover
    var hoveringClose: WindowID?
    /// Where the icon and title sit in each tab of the tab bar.
    var tabLabelAlignment = Alignment.center
    /// The pill's tab under the pointer, worked out from the pointer's position: the pill's panel lets the
    /// mouse through until the pointer is over the pill, so SwiftUI's own hover tracking misses it.
    var pointerTab: WindowID?
    /// How far the pill has grown toward its touch size (0 the mouse's, 1 a finger's; `TouchPill.metrics`).
    var touch: CGFloat = 0
    /// Opened by a finger (or, on the tab bar, touched): every × shows, with a finger-sized target.
    var touchOpen = false

    /// A pill tab's ×: its target, and the disc drawn in the middle of it.
    static let pillCloseSize: CGFloat = 11
    static let pillCloseDisc: CGFloat = 9
    /// Where a pill tab's × sits in its tab (top-left, tab coordinates): at the icon's top-right corner.
    static func pillCloseOrigin(rowHeight: CGFloat, scale: CGFloat, expansion: CGFloat) -> CGPoint {
        let iconMinX = 2 * scale + (5 + 2 * expansion) * scale
        return CGPoint(x: iconMinX + 16 * scale + 4 * scale - pillCloseSize * scale,
                       y: rowHeight / 2 - 8 * scale - 4 * scale)
    }

    func showsClose(_ id: WindowID, hovered: WindowID?) -> Bool {
        closeButtons != .off && TabStrip.showsClose(always: touchOpen || closeButtons == .always,
                                                    hovered: hovered == id || hoveringClose == id,
                                                    isLifted: lifted == id, anyLifted: lifted != nil || pulledOut)
    }

    struct DropTarget: Equatable {
        let index: Int
        let accepts: Bool
    }

    static let tabBarControlWidth: CGFloat = 30

    /// The pill's tabs, in the pill's own coordinates (top-left).
    func pillTabs(vertical: Bool) -> TouchPill.Tabs {
        TouchPill.tabs(in: vertical ? self.vertical : horizontal, vertical: vertical, count: snapshot?.choices.count ?? 1,
                       metrics: metrics, scale: scale)
    }

    /// The tab bar's tabs: where the first starts, each one's width, and the bar's height (the panel
    /// reaches one window-corner radius below it).
    func tabBarTabs() -> (start: CGFloat, step: CGFloat, height: CGFloat) {
        let radius = TabStripShape.windowCornerRadius
        let side = max(6, radius * 0.6)
        let count = CGFloat(max(1, snapshot?.choices.count ?? 1))
        let available = max(0, size.width - Self.tabBarControlWidth - side - 4)
        return (side, available / count, max(0, size.height - radius))
    }

    var metrics: TouchPill.Metrics { TouchPill.metrics(scale: scale, expansion: expansion, touch: touch) }
    var row: CGFloat { metrics.row }
    var tab: CGFloat { metrics.tab }
    var close: CGFloat { metrics.control }
    /// The round glass of the pill's hide and style buttons: it grows with their cells as the pill opens.
    var buttonDisc: CGFloat { min(close - 6 * scale, 22 * scale) }
    var titleOpacity: Double { Double(min(max((expansion - 0.25) / 0.55, 0), 1)) }
    /// The pill's own shadow; a plain pill gets a fainter one the clearer it is. (macOS adds one around lit
    /// glass.) While a touch screen is connected the panel is the pill's own size at rest and would cut it off, so
    /// the pill's panel draws none (`shadowless`) and a panel under it does (`PillShadow`). The glass is cut to its
    /// shape for the same reason.
    var castShadow: Double { 0.22 * (surface == .plain ? tint : 1) }
    var shadowOpacity: Double { shadowless ? 0 : castShadow }
    /// Glass is a capsule, like the system's own controls; the others keep small corners.
    var pillRadius: CGFloat { surface == .glass ? horizontal.height / 2 : 9 * scale }
    /// The corners of what lies in the pill, 3 pt inside it.
    var pillTabRadius: CGFloat { surface == .glass ? max(6 * scale, pillRadius - 3 * scale) : 6 * scale }
    var shadowless = false
}

private struct StackBarContent: View {
    let model: StackBarModel
    let onSelect: (WindowID) -> Void
    let onClose: (WindowID) -> Void
    let onDismiss: () -> Void
    let onToggleStyle: () -> Void
    /// A finger: a tap, a drag (in the panel's coordinates, top-left), a long press on an app.
    var onTouchTap: () -> Void = {}
    var onTouchDrag: (TouchDragPhase, CGPoint, CGPoint) -> Void = { _, _, _ in }
    var onTouchMenu: (WindowID) -> Void = { _ in }
    @State private var hovered: WindowID?
    @Environment(\.displayScale) private var displayScale
    private static let shadowReach = PillShadow.reach

    var body: some View {
        Group {
            if model.tabBar {
                // No tap gesture: the tab buttons take a finger's tap themselves (the path the Sidecar log proved).
                TabBarContent(model: model, onSelect: onSelect, onClose: onClose, onToggleStyle: onToggleStyle,
                              onTouchMenu: onTouchMenu)
                    .modifier(TouchGestures(onTap: nil, onDrag: onTouchDrag))
            } else {
                pill
                    .modifier(TouchGestures(onTap: onTouchTap, onDrag: onTouchDrag))
                    .offset(x: model.origin.x, y: model.origin.y)
                    .frame(width: model.canvas.width, height: model.canvas.height, alignment: .topLeading)
            }
        }
        .coordinateSpace(.named(TouchGestures.space))
    }

    private var pill: some View {
        let shape = RoundedRectangle(cornerRadius: model.pillRadius)
        return ZStack {
            if model.docking < 1 {
                strip(vertical: false)
                    .opacity(1 - model.docking)
                    .allowsHitTesting(model.docking == 0)
                    .accessibilityHidden(model.docking > 0)
            }
            if model.docking > 0 {
                strip(vertical: true)
                    .opacity(model.docking)
                    .allowsHitTesting(model.docking == 1)
                    .accessibilityHidden(model.docking < 1)
            }
        }
        .frame(width: model.size.width, height: model.size.height)
        .compositingGroup()
        .clipShape(shape)
        // Not clipped: the edge and the shadow of the glass reach past the shape.
        .background {
            StackBackdrop(shape: shape, surface: model.surface, tint: model.tint) {
                // The colour lies under the glass, so the edge macOS draws on the glass stays whole at any Opacity.
                let room = model.shadowless ? 1 / displayScale : 0
                BackgroundTint(tint: model.tint).clipShape(shape).padding(room)
                if model.shadowless {
                    GlassLayer(shape: shape, clarity: model.clarity).padding(room).clipShape(shape)
                } else {
                    GlassLayer(shape: shape, clarity: model.clarity)
                }
            }
        }
        .overlay {
            if model.surface != .glass || model.highContrast {
                // On the plain colour the outline fades with it: around an almost clear pill it would stand out.
                shape.strokeBorder(model.highContrast ? Color.primary.opacity(0.6)
                    : Color(nsColor: .separatorColor).opacity(0.44 * (model.surface == .plain ? model.tint : 1)))
                    .allowsHitTesting(false)
            }
        }
        .background {
            if model.shadowOpacity > 0 {
                // Only the shadow: the shape itself is cut out, so the translucent pill shows what is behind it.
                shape.fill(Color.black)
                    .shadow(color: .black.opacity(model.shadowOpacity), radius: PillShadow.radius, y: PillShadow.down)
                    .mask {
                        Rectangle().padding(-Self.shadowReach)
                            .overlay { shape.blendMode(.destinationOut) }
                            .compositingGroup()
                    }
                    .allowsHitTesting(false)
            }
        }
        // All of the pill takes a finger's tap or drag (`TouchGestures`), also between the apps and at its ends.
        .contentShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Window Stack")
    }

    private func strip(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let size = vertical ? model.vertical : model.horizontal
        // Tabs shrink to fit rather than scroll: a scroll view here started scrolling (and flashed its
        // scroller) whenever the animated size made the tabs a fraction larger than the pill, which
        // showed as a flicker on every hover. `pillTabs` is shared with the drop hit test.
        let tabs = model.pillTabs(vertical: vertical)
        let (step, across) = (tabs.step, tabs.across)
        let along = 2 * tabs.start + step * CGFloat(max(1, model.snapshot?.choices.count ?? 1))
        return layout {
            layout {
                ForEach(model.snapshot?.choices ?? []) { choice in
                    tab(choice, width: vertical ? across : step, height: vertical ? step : model.row)
                }
            }
            .background(alignment: .topLeading) { selectionHighlight(vertical: vertical, step: step, across: across) }
            .overlay(alignment: .topLeading) { selectionIndicator(vertical: vertical, step: step, across: across) }
            .padding(vertical ? .vertical : .horizontal, tabs.start)
            .padding(vertical ? .horizontal : .vertical, tabs.side)
            .frame(width: vertical ? size.width : along, height: vertical ? along : size.height, alignment: .topLeading)
            .clipped()
            if model.expansion > 0 {
                let width = vertical ? size.width : model.close
                let height = vertical ? model.close : size.height
                // Horizontal: [style][×] at the end. Docked vertically: × first, the style button below it.
                if vertical {
                    closeButton(width: width, height: height)
                    styleButton(width: width, height: height)
                } else {
                    styleButton(width: width, height: height)
                    closeButton(width: width, height: height)
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func closeButton(width: CGFloat, height: CGFloat) -> some View {
        Button(action: onDismiss) {
            Image(systemName: "xmark")
                .font(.system(size: 10 * model.scale, weight: .semibold))
                .modifier(ButtonSymbol(model: model))
                .background { ButtonBackground(model: model, size: model.buttonDisc) }
                .frame(width: width, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(model.titleOpacity)
        .allowsHitTesting(model.expansion >= 0.75)
        .accessibilityHidden(model.expansion < 0.75)
        .accessibilityLabel("Hide Window Stack")
        .help("Hide this stack pill")
    }

    /// Switches every stack to the tab bar (the same setting as Settings → Window Stacks → Stack style).
    private func styleButton(width: CGFloat, height: CGFloat) -> some View {
        Button(action: onToggleStyle) {
            Image(systemName: StackStyle.tabBar.switchSymbol)
                .font(.system(size: 10 * model.scale, weight: .semibold))
                .modifier(ButtonSymbol(model: model))
                .background { ButtonBackground(model: model, size: model.buttonDisc) }
                .frame(width: width, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(model.titleOpacity)
        .allowsHitTesting(model.expansion >= 0.75)
        .accessibilityHidden(model.expansion < 0.75)
        .accessibilityLabel("Use Tab Bar for Window Stacks")
        .help(StackStyle.tabBar.switchHelp)
    }

    /// The tinted background of the selected tab. One shape that slides with `selectionPosition`, so
    /// switching windows moves it across instead of turning one tab off and another on.
    @ViewBuilder
    private func selectionHighlight(vertical: Bool, step: CGFloat, across: CGFloat) -> some View {
        if let selectionPosition = model.selectionPosition {
            let scale = model.scale
            let width = vertical ? across : step
            let height = vertical ? step : model.row
            RoundedRectangle(cornerRadius: model.pillTabRadius)
                .fill(Color.accentColor.opacity(0.24))
                .frame(width: max(0, width - 4 * scale), height: max(0, height - 6 * scale))
                .offset(x: 2 * scale + (vertical ? 0 : selectionPosition * step),
                        y: 3 * scale + (vertical ? selectionPosition * step : 0))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func selectionIndicator(vertical: Bool, step: CGFloat, across: CGFloat) -> some View {
        if let selectionPosition = model.selectionPosition {
            let scale = model.scale
            let width = vertical ? across : step
            let height = vertical ? step : model.row
            Capsule()
                .fill(Color.accentColor)
                .frame(width: 12 * scale, height: 2)
                .offset(x: (width - 12 * scale) / 2 + (vertical ? 0 : selectionPosition * step),
                        y: height - 7 + (vertical ? selectionPosition * step : 0))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func matchesFilter(_ choice: StackChoice) -> Bool {
        let filter = model.filter.trimmingCharacters(in: .whitespaces)
        return filter.isEmpty || choice.title.localizedCaseInsensitiveContains(filter)
            || choice.appName.localizedCaseInsensitiveContains(filter)
    }

    private func tab(_ choice: StackChoice, width: CGFloat, height rowHeight: CGFloat) -> some View {
        let selected = choice.id == model.snapshot?.selected
        let scale = model.scale
        // 1 on the selected tab, 0 elsewhere, and in between while the selection slides. It drives the
        // title's weight, so the text thickens and thins smoothly instead of jumping.
        let index = CGFloat(model.snapshot?.choices.firstIndex { $0.id == choice.id } ?? 0)
        let emphasis = model.selectionPosition.map { max(0, 1 - abs($0 - index)) } ?? (selected ? 1 : 0)
        // Only on the expanded pill: collapsed, the icons are too small to share with a button. Opened by a
        // finger, every × shows, at the end of its app's cell, a finger's size, or none where there is no room for it.
        let touchOpen = model.touchOpen && model.closeButtons != .off
        let touchTarget = touchOpen ? TouchPill.closeTarget(in: CGSize(width: width, height: rowHeight), scale: scale) : nil
        let closeShown = model.expansion >= 0.75
            && (!touchOpen || touchTarget != nil) && model.showsClose(choice.id, hovered: model.pointerTab ?? hovered)
        let closeOrigin = StackBarModel.pillCloseOrigin(rowHeight: rowHeight, scale: scale, expansion: model.expansion)
        return Button {
            onSelect(choice.id)
        } label: {
            ZStack(alignment: .leading) {
                TabTitle(text: choice.title, size: 12 * scale, emphasis: emphasis)
                    .modifier(model.legibleTitle())
                    .padding(.leading, 28 * scale)
                    .padding(.trailing, touchTarget ?? 6 * scale)
                    .opacity(model.titleOpacity)

                Group {
                    if let icon = model.icons[choice.pid] {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: "macwindow").modifier(model.legibleTitle())
                    }
                }
                .frame(width: 16 * scale, height: 16 * scale)
                .overlay(alignment: .topTrailing) {
                    if !closeShown || touchOpen, model.badges.contains(choice.pid) {
                        Circle()
                            .fill(Color(nsColor: .systemRed))
                            .overlay { Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1) }
                            .frame(width: 7 * scale, height: 7 * scale)
                            .offset(x: 2 * scale, y: -2 * scale)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if model.playing.contains(choice.pid) { SoundBadge(size: 8 * scale).offset(x: -5 * scale, y: -4 * scale) }
                }
                .modifier(LegibilityShadow(tint: model.iconTint))
                .padding(.leading, (5 + 2 * model.expansion) * scale)
            }
            .frame(width: max(0, width - 4 * scale), height: max(0, rowHeight - 6 * scale), alignment: .leading)
            .clipped()
            .background {
                if (hovered == choice.id || model.dropTarget?.index == Int(index)), !selected {
                    RoundedRectangle(cornerRadius: model.pillTabRadius).fill(Color.primary.opacity(0.1))
                }
            }
            .overlay {
                // The stack picker's keyboard highlight, or a file drop that this tab's app would open.
                if model.pickerIndex == Int(index) || model.dropTarget == .init(index: Int(index), accepts: true) {
                    RoundedRectangle(cornerRadius: model.pillTabRadius).strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .overlay(alignment: .topTrailing) {
                if model.pickerIndex != nil, Int(index) < 9, model.filter.isEmpty {
                    Text("\(Int(index) + 1)")
                        .font(.system(size: 9 * scale, weight: .bold, design: .rounded))
                        .modifier(model.legibleTitle(dimming: 0.45))
                        // Clear of the ring's round end on glass.
                        .padding(.trailing, (model.surface == .glass ? 9 : 4) * scale)
                        .padding(.top, (model.surface == .glass ? 3.5 : 2) * scale)
                        .opacity(model.titleOpacity)
                }
            }
            .opacity((matchesFilter(choice) ? 1 : 0.35) * (model.lifted == choice.id ? 0.35 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: width, height: rowHeight)
        .modifier(TouchLongPress { onTouchMenu(choice.id) })
        .overlay(alignment: touchOpen ? .trailing : .topLeading) {
            // Beside the tab's button, not inside it, at the icon's top-right corner. It shows from three
            // quarters of the pill's expansion and fades in over the rest of it, rather than popping.
            FadingClose(shown: closeShown, animated: model.closeButtons == .hover || touchOpen) {
                if let touchTarget {
                    CloseButton(model: model, id: choice.id, title: choice.title, size: 16 * scale,
                                target: touchTarget) {
                        onClose(choice.id)
                    }
                    .opacity(min(1, max(0, (model.expansion - 0.75) / 0.25)))
                    .padding(.trailing, 2 * scale)
                } else {
                    CloseButton(model: model, id: choice.id, title: choice.title, size: StackBarModel.pillCloseDisc * scale,
                                target: StackBarModel.pillCloseSize * scale) {
                        onClose(choice.id)
                    }
                    .opacity(min(1, max(0, (model.expansion - 0.75) / 0.25)))
                    .offset(x: closeOrigin.x, y: closeOrigin.y)
                }
            }
        }
        .onHover { inside in
            if inside { hovered = choice.id }
            else if hovered == choice.id { hovered = nil }
        }
        .help(choice.title)
        .accessibilityLabel("\(choice.title), \(choice.appName)")
        .accessibilityValue([model.badges.contains(choice.pid) ? "Dock badge" : nil,
                             model.playing.contains(choice.pid) ? "Playing sound" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The tab bar style: a strip of tabs along the top of the zone, with the stack's windows directly below
/// it. The strip has the background chosen in Settings and rounded top corners, and fills the small gaps
/// beside the rounded top corners of the window under it, so strip and window read as one shape.
/// Tabs share the width evenly (as in Safari); the selected one is filled and marked. A small button at
/// the end switches back to pills.
private struct TabBarContent: View {
    let model: StackBarModel
    let onSelect: (WindowID) -> Void
    let onClose: (WindowID) -> Void
    let onToggleStyle: () -> Void
    let onTouchMenu: (WindowID) -> Void
    @State private var hovered: WindowID?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.controlActiveState) private var active

    private static let controlWidth = StackBarModel.tabBarControlWidth

    var body: some View {
        let choices = model.snapshot?.choices ?? []
        let radius = TabStripShape.windowCornerRadius
        let (side, tabWidth, barHeight) = model.tabBarTabs()
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                        tab(choice, index: index, width: tabWidth, barHeight: barHeight)
                    }
                }
                .background(alignment: .leading) { selectionHighlight(tabWidth: tabWidth, barHeight: barHeight) }
                .padding(.leading, side)
                Spacer(minLength: 0)
                Button(action: onToggleStyle) {
                    Image(systemName: StackStyle.pill.switchSymbol)
                        .font(.system(size: 10, weight: .semibold))
                        .modifier(ButtonSymbol(model: model))
                        .background { ButtonBackground(model: model, size: barHeight - 10) }
                        .frame(width: Self.controlWidth, height: barHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .accessibilityLabel("Use Pills for Window Stacks")
                .help(StackStyle.pill.switchHelp)
            }
            .frame(height: barHeight)
            // The fillet area stays empty and lets clicks through to the window's corners.
            Color.clear.frame(height: radius).allowsHitTesting(false)
        }
        .frame(width: model.size.width, height: model.size.height)
        .background {
            let shape = TabStripShape(barHeight: barHeight, radius: radius)
            let glass = UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius)
            let pixel = 1 / displayScale
            StackBackdrop(shape: shape, surface: model.surface, tint: model.tint) {
                // All but invisible, and all over: what makes the whole tab bar take clicks (`BackgroundTint`). The pill's
                // panel takes them wherever the pointer is on the pill.
                BackgroundTint(tint: 0.02).clipShape(shape)
                // The glass goes on under the window and is cut to the strip: an edge of its own at the window would draw
                // a line between the two. Its shadow goes too; the panel ends at the strip and would show only scraps of it.
                GlassLayer(shape: glass, clarity: model.clarity)
                    .padding([.horizontal, .top], pixel)
                    .padding(.bottom, -40)
                    .clipShape(shape)
                // The colour lies over the glass here: under it, the glass would mix in the window below, and the bar would
                // fade toward its bottom and corners. It leaves out the edge: the line around the glass, and the bright
                // one along the top that macOS draws while a window is active.
                BackgroundTint(tint: model.tint)
                    .clipShape(shape.intersection(glass.inset(by: active == .inactive && !StackPanel.litGlass ? pixel : 2 * pixel)))
            }
            if model.highContrast {
                // The strip as one outline: the glass's, less the window under it.
                glass.inset(by: 0.5).subtracting(glass.offset(y: barHeight)).stroke(Color.primary.opacity(0.6))
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Window Stack Tabs")
    }

    /// Capsules on glass, like the system's own tabs.
    private func tabRadius(_ barHeight: CGFloat) -> CGFloat { model.surface == .glass ? max(0, barHeight - 6) / 2 : 7 }

    /// The selected tab's fill and accent mark: one shape that slides with `selectionPosition`, so
    /// switching windows moves it across instead of turning one tab off and another on.
    @ViewBuilder
    private func selectionHighlight(tabWidth: CGFloat, barHeight: CGFloat) -> some View {
        if let position = model.selectionPosition, tabWidth > 4 {
            RoundedRectangle(cornerRadius: tabRadius(barHeight))
                .fill(Color.primary.opacity(0.13))
                .overlay(alignment: .bottom) {
                    Capsule().fill(Color.accentColor).frame(width: 16, height: 2).padding(.bottom, 2)
                }
                .frame(width: tabWidth - 4, height: max(0, barHeight - 6))
                .offset(x: 2 + position * tabWidth)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// 1 on the selected tab, 0 elsewhere, and in between while the highlight slides.
    private func emphasis(_ index: Int, selected: Bool) -> CGFloat {
        model.selectionPosition.map { max(0, 1 - abs($0 - CGFloat(index))) } ?? (selected ? 1 : 0)
    }

    private func tab(_ choice: StackChoice, index: Int, width: CGFloat, barHeight: CGFloat) -> some View {
        let selected = choice.id == model.snapshot?.selected
        let height = max(0, barHeight - 6)
        let shape = RoundedRectangle(cornerRadius: tabRadius(barHeight))
        let hasNext = model.snapshot?.choices.indices.contains(index + 1) == true
        let weight = emphasis(index, selected: selected)
        // A divider between neighbours fades out where the highlight is.
        let dividerOpacity = hasNext ? 1 - max(weight, emphasis(index + 1, selected: false)) : 0
        // After a touch, every tab shows its ×, with a target as large as the bar allows (`TouchPill`).
        let touchOpen = model.touchOpen && model.closeButtons != .off
        let closeShown = width >= 70 && model.showsClose(choice.id, hovered: hovered)
        return Button {
            onSelect(choice.id)
        } label: {
            HStack(spacing: 6) {
                Group {
                    if let icon = model.icons[choice.pid] {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: "macwindow").modifier(model.legibleTitle())
                    }
                }
                .frame(width: 16, height: 16)
                .overlay(alignment: .topTrailing) {
                    if model.badges.contains(choice.pid) {
                        Circle()
                            .fill(Color(nsColor: .systemRed))
                            .overlay { Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1) }
                            .frame(width: 7, height: 7)
                            .offset(x: 2, y: -2)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if model.playing.contains(choice.pid) { SoundBadge(size: 8).offset(x: -5, y: -4) }
                }
                .modifier(LegibilityShadow(tint: model.iconTint))
                TabTitle(text: choice.title, size: 12, emphasis: weight)
                    .modifier(model.legibleTitle())
            }
            .padding(.leading, 10)
            // Room for the × whenever it can show, so the label never runs under it or shifts on hover.
            .padding(.trailing, model.closeButtons != .off && width >= 70 ? 26 : 10)
            .frame(width: max(0, width - 4), height: height, alignment: model.tabLabelAlignment)
            .background {
                if hovered == choice.id || model.dropTarget?.index == index, weight < 0.5 {
                    shape.fill(Color.primary.opacity(model.dropTarget?.index == index ? 0.1 : 0.06))
                }
            }
            .overlay {
                // The stack picker's keyboard highlight, or a file drop that this tab's app would open.
                if model.pickerIndex == index || model.dropTarget == .init(index: index, accepts: true) {
                    shape.strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .overlay(alignment: .topTrailing) {
                if model.pickerIndex != nil, index < 9, model.filter.isEmpty {
                    Text("\(index + 1)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .modifier(model.legibleTitle(dimming: 0.45))
                        .padding(.trailing, 6)
                        .padding(.top, 2)
                }
            }
            .overlay(alignment: .trailing) {
                // A thin divider between two neighbouring tabs that are both unselected.
                if dividerOpacity > 0 {
                    Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1, height: height * 0.5)
                        .offset(x: 2)
                        .opacity(dividerOpacity)
                }
            }
            .opacity((matchesFilter(choice) ? 1 : 0.35) * (model.lifted == choice.id ? 0.35 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: width, height: barHeight)
        .modifier(TouchLongPress { onTouchMenu(choice.id) })
        .overlay(alignment: .trailing) {
            // Beside the tab's button, not inside it, at the tab's right end.
            FadingClose(shown: closeShown, animated: model.closeButtons == .hover || touchOpen) {
                if touchOpen {
                    let target = min(TouchPill.target, barHeight)
                    CloseButton(model: model, id: choice.id, title: choice.title, size: 16, target: target) {
                        onClose(choice.id)
                    }
                    .padding(.trailing, max(0, 16 - target / 2))
                } else {
                    CloseButton(model: model, id: choice.id, title: choice.title, size: 13, target: 16) { onClose(choice.id) }
                        .padding(.trailing, 8)
                }
            }
        }
        .onHover { inside in
            if inside { hovered = choice.id } else if hovered == choice.id { hovered = nil }
        }
        .help(choice.title)
        .accessibilityLabel("\(choice.title), \(choice.appName)")
        .accessibilityValue([model.badges.contains(choice.pid) ? "Dock badge" : nil,
                             model.playing.contains(choice.pid) ? "Playing sound" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func matchesFilter(_ choice: StackChoice) -> Bool {
        let filter = model.filter.trimmingCharacters(in: .whitespaces)
        return filter.isEmpty || choice.title.localizedCaseInsensitiveContains(filter)
            || choice.appName.localizedCaseInsensitiveContains(filter)
    }
}

/// A tab's title, regular when unselected and semibold when selected, cross-faded while the highlight
/// slides. Each weight is laid out on its own and shortened with "…" to the room it has. A font whose
/// weight changed continuously was measured at one weight and drawn at another, so the bolder title
/// ran past its tab and was cut off at the right instead of being shortened.
/// A small speaker over the top left of an app's icon while the app plays sound: the glyph alone, in the
/// text colour, with a thin halo in the background colour so it reads over the icon on light and dark tabs.
/// The × that closes a tab's window. Hovering it tells the panel, so a press there neither selects the
/// tab, lifts it, nor moves the pill.
/// What a finger's drag on the pill or the tab bar is doing.
enum TouchDragPhase {
    case changed, ended, cancelled
}

/// A finger on the pill or the tab bar (macOS 27; direct touches only, so the mouse never reaches these): a
/// tap, and a drag reported in the panel's coordinates (top-left, `space`). The drag also says when it was
/// cancelled, which SwiftUI reports only by resetting its state.
private struct TouchGestures: ViewModifier {
    static let space = "stackPanel"
    let onTap: (() -> Void)?
    let onDrag: (TouchDragPhase, CGPoint, CGPoint) -> Void
    @GestureState private var dragging = false
    /// The last sample, in a box: read and cleared from the gesture's callbacks without waiting for a view update.
    @State private var box = TouchDragBox()

    func body(content: Content) -> some View {
        if #available(macOS 27, *) {
            tapped(content)
                .simultaneousGesture(
                    DragGesture(minimumDistance: TouchPill.dragDistance, coordinateSpace: .named(Self.space),
                                inputKinds: .directTouch)
                        .updating($dragging) { _, state, _ in state = true }
                        .onChanged { value in
                            box.last = TouchDragSample(start: value.startLocation, location: value.location)
                            onDrag(.changed, value.startLocation, value.location)
                        }
                        .onEnded { value in
                            box.last = nil
                            onDrag(.ended, value.startLocation, value.location)
                        })
                .onChange(of: dragging) { _, now in
                    // Reset without an end: the drag was cancelled. Looked at a turn later, after any end.
                    guard !now else { return }
                    let box = box
                    DispatchQueue.main.async {
                        guard let last = box.last else { return }
                        box.last = nil
                        onDrag(.cancelled, last.start, last.location)
                    }
                }
        } else {
            content
        }
    }

    @available(macOS 27, *)
    @ViewBuilder
    private func tapped(_ content: Content) -> some View {
        if let onTap {
            content.onTapGesture(count: 1, coordinateSpace: .named(Self.space), inputKinds: .directTouch) { _ in onTap() }
        } else {
            content
        }
    }
}

private struct TouchDragSample: Equatable {
    let start: CGPoint
    let location: CGPoint
}

@MainActor
private final class TouchDragBox {
    var last: TouchDragSample?
}

/// A finger held still on an app (macOS 27; direct touches only): its menu, as a right-click shows.
private struct TouchLongPress: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        if #available(macOS 27, *) {
            content.simultaneousGesture(
                LongPressGesture(minimumDuration: TouchPill.longPress, maximumDistance: 10, inputKinds: .directTouch)
                    .onEnded { _ in action() })
        } else {
            content
        }
    }
}

/// Whether a touch screen is connected. macOS 27 says so for each screen (with a Sidecar touch display,
/// every screen does). Without one, the pill's panel works as it always has.
@MainActor
enum TouchScreens {
    private(set) static var connected = read()

    /// Reads it again; true when it changed.
    @discardableResult
    static func refresh() -> Bool {
        let now = read()
        defer { connected = now }
        return now != connected
    }

    private static func read() -> Bool {
        #if DEBUG
        // The Debug runner checks both setups on any Mac.
        if UserDefaults.standard.object(forKey: "MultiswayDebugTouchScreens") != nil {
            return UserDefaults.standard.bool(forKey: "MultiswayDebugTouchScreens")
        }
        #endif
        if #available(macOS 27, *) {
            return NSScreen.screens.contains { $0.touchCapabilities.contains(.multiTouch) }
        }
        return false
    }
}

private struct CloseButton: View {
    let model: StackBarModel
    let id: WindowID
    let title: String
    /// The drawn disc, and the larger target around it: round for the pointer, square for a finger (`TouchPill.target`).
    let size: CGFloat
    let target: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: size * 0.52, weight: .bold))
                .modifier(LegibleTitle(tint: 1, dimming: hovering ? 0 : 0.1))
                .background { ButtonBackground(model: model, size: size, closesTab: true, hovering: hovering) }
                .frame(width: target, height: target)
                .contentShape(model.touchOpen ? AnyShape(Rectangle()) : AnyShape(Circle()))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hovering = inside
            if inside { model.hoveringClose = id } else if model.hoveringClose == id { model.hoveringClose = nil }
        }
        .help("Close Window")
        .accessibilityLabel("Close \(title)")
    }
}

/// A tab's ×, shown while `shown`. In On hover mode (`animated`) it fades in over 0.14 s and out over
/// 0.1 s, opacity only; with Always it is simply there. It is in place, and can be clicked, from the
/// moment it is shown: the fade only changes how it is drawn. Nothing runs once the fade is over.
private struct FadingClose<Content: View>: View {
    let shown: Bool
    let animated: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            if shown { content().transition(.opacity) }
        }
        .animation(animated ? .easeOut(duration: shown ? 0.14 : 0.1) : nil, value: shown)
    }
}

private struct SoundBadge: View {
    let size: CGFloat

    var body: some View {
        let halo = Color(nsColor: .windowBackgroundColor)
        Image(systemName: "speaker.wave.2.fill")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Color.primary)
            .shadow(color: halo, radius: 0.6)
            .shadow(color: halo, radius: 0.6)
            .shadow(color: halo, radius: 1.2)
            .accessibilityHidden(true)
    }
}

private struct TabTitle: View {
    let text: String
    let size: CGFloat
    let emphasis: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            Text(text).font(.system(size: size, weight: .regular)).opacity(Double(1 - emphasis))
            Text(text).font(.system(size: size, weight: .semibold)).opacity(Double(emphasis))
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// The outline of the tab strip: a bar with rounded top corners, plus, below it, the two small corner
/// pieces that lie outside the rounded top corners of the window underneath. Filling those makes the
/// strip and the window one continuous shape instead of a bar floating above a rounded window.
struct TabStripShape: Shape {
    /// macOS does not publish other apps' window corner radii. These match standard title-bar windows:
    /// larger from macOS 26. Windows with a different radius show a sliver of desktop (smaller radius
    /// than the window's) or a sliver of the strip over their corner (larger).
    static var windowCornerRadius: CGFloat {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 ? 16 : 10
    }

    let barHeight: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let bar = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: min(barHeight, rect.height))
        var path = UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius).path(in: bar)
        let r = min(radius, rect.height - bar.height, rect.width / 2)
        guard r > 0 else { return path }
        // Left fillet: the square below the bar's left end, minus the window's rounded corner.
        let top = bar.maxY
        path.move(to: CGPoint(x: rect.minX, y: top))
        path.addLine(to: CGPoint(x: rect.minX + r, y: top))
        path.addArc(center: CGPoint(x: rect.minX + r, y: top + r), radius: r,
                    startAngle: .degrees(-90), endAngle: .degrees(180), clockwise: true)
        path.closeSubpath()
        // Right fillet, mirrored.
        path.move(to: CGPoint(x: rect.maxX, y: top))
        path.addLine(to: CGPoint(x: rect.maxX, y: top + r))
        path.addArc(center: CGPoint(x: rect.maxX - r, y: top + r), radius: r,
                    startAngle: .degrees(0), endAngle: .degrees(-90), clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// What the pill and the tab bar are drawn on: Liquid Glass, a matte blur or nothing, always at full strength, with the
/// background colour (`tint`, from the Opacity setting). Fading the blur itself would let the sharp background show
/// through it.
///
/// Regular glass, because it follows the system-wide Liquid Glass setting, and towards 0 % Opacity macOS's clear glass
/// (`StackBackground.clarity`). It lies behind the
/// content, not around it: glass recolours what is inside it, app icons included. The panel's own appearance decides
/// whether it is light or dark, so the titles always match. The colour is a layer of its own, which leaves the edge of
/// the glass alone: macOS ignores the glass's own tint in a window that isn't active, as here.
///
/// Each colour or blur layer is cut to its own shape, never all of them together: the window server doesn't see a cut
/// around several, and the bar would take clicks meant for the window under it.
private struct StackBackdrop<Outline: Shape, Glass: View>: View {
    let shape: Outline
    let surface: StackBackground
    let tint: Double
    /// The glass with its colour.
    @ViewBuilder let glass: () -> Glass

    var body: some View {
        ZStack {
            switch surface {
            case .glass:
                glass()
            case .frosted:
                BehindWindowBlur(tint: tint).clipShape(shape)
            case .plain:
                BackgroundTint(tint: tint).clipShape(shape)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The system's Liquid Glass. It draws a fine line one pixel outside `shape`: a cut around it has to leave room for that.
private struct GlassLayer<S: Shape>: View {
    let shape: S
    /// How much of it is macOS's clear glass, which hides nothing. The rest is the regular one, over it. The clear one
    /// lights up what lies on it, so it goes as gradually as the other comes.
    var clarity = 0.0

    var body: some View {
        // Never asked for before macOS 26 (`StackBackground.available`).
        if #available(macOS 26, *) {
            ZStack {
                if clarity > 0 { Color.clear.glassEffect(.clear, in: shape).opacity(clarity / StackBackground.clearest) }
                if clarity < 1 { Color.clear.glassEffect(.regular, in: shape).opacity(1 - clarity) }
            }
        }
    }
}

/// A title or a symbol on the pill or the tab bar: white in dark, black in light, whatever is behind, with a soft shadow.
private struct LegibleTitle: ViewModifier {
    let tint: Double
    var clarity = 0.0
    var dimming = 0.0
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.foregroundStyle((scheme == .dark ? Color.white : .black).opacity(1 - dimming))
            .modifier(LegibilityShadow(tint: tint, clarity: clarity))
    }
}

/// A soft shadow of the opposite colour. It keeps titles readable on a clear background without more colour under the
/// whole bar, and goes as the background gets solid (`tint`). On clear glass (`clarity`) the text of the window behind is
/// nearly as sharp as the title: a second, wider shadow makes room for it. App icons have a shadow on Frosted and Plain only
/// (`StackBarModel.iconTint`): on clear glass it looked like dirt around them.
private struct LegibilityShadow: ViewModifier {
    let tint: Double
    var clarity = 0.0
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let strength = 0.8 * min(1, (1 - tint) * 3), color = scheme == .dark ? Color.black : .white
        if clarity > 0 {
            content.shadow(color: color.opacity(strength), radius: 2.5).shadow(color: color.opacity(0.8 * clarity), radius: 5)
        } else if strength > 0 {
            content.shadow(color: color.opacity(strength), radius: 2.5)
        } else {
            content
        }
    }
}

/// The symbol of the hide or style button: clean and at full strength on its glass (`ButtonBackground`), like the
/// system's own; without glass a little quieter than the titles.
private struct ButtonSymbol: ViewModifier {
    let model: StackBarModel

    func body(content: Content) -> some View {
        content.modifier(model.surface == .glass ? LegibleTitle(tint: 1) : model.legibleTitle(dimming: 0.25))
    }
}

/// The round background of a button on the pill or the tab bar. On Liquid Glass it is a piece of glass of its own, with
/// the system's edge, as on macOS's own controls. On the other backgrounds only a tab's × (`closesTab`) has one, a light
/// disc: on the pill it lies over the app's icon.
private struct ButtonBackground: View {
    let model: StackBarModel
    let size: CGFloat
    var closesTab = false
    var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            if model.surface == .glass {
                GlassLayer(shape: Circle())
            } else if closesTab {
                Circle().fill(.regularMaterial)
                Circle().fill(Color.white.opacity(scheme == .dark ? 0.24 : 0.5))
            }
            if hovering { Circle().fill(Color.primary.opacity(0.16)) }
            if model.highContrast, model.surface == .glass || closesTab { Circle().strokeBorder(Color.primary.opacity(0.6)) }
        }
        .frame(width: max(0, size), height: max(0, size))
        .allowsHitTesting(false)
    }
}

/// The background colour: a window's grey. An AppKit view, because clicks on the tab bar go by what its window draws, and
/// a colour filled by SwiftUI doesn't count, nor does glass (icons and titles do): a click between two titles would land
/// in the window behind.
private struct BackgroundTint: NSViewRepresentable {
    let tint: Double

    /// The alpha is in the colour: SwiftUI looks after the view's own `alphaValue`.
    final class Fill: NSView {
        var tint = 1.0 { didSet { if tint != oldValue { needsDisplay = true } } }
        override var wantsUpdateLayer: Bool { true }

        // Runs again when the appearance changes, so the colour follows light and dark.
        override func updateLayer() {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            layer?.backgroundColor = CGColor(gray: dark ? 0.2 : 0.93, alpha: tint)
        }
    }

    func makeNSView(context: Context) -> Fill {
        let view = Fill()
        view.wantsLayer = true
        view.tint = tint
        return view
    }

    func updateNSView(_ view: Fill, context: Context) { view.tint = tint }
}

/// A matte blur of whatever is behind the panel, with the background colour over it in the same view, so only one has to
/// be cut to the pill's shape for every frame while it opens.
private struct BehindWindowBlur: NSViewRepresentable {
    let tint: Double

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        let fill = BackgroundTint.Fill(frame: view.bounds)
        fill.wantsLayer = true
        fill.autoresizingMask = [.width, .height]
        fill.tint = tint
        view.addSubview(fill)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        (view.subviews.first as? BackgroundTint.Fill)?.tint = tint
    }
}

#if DEBUG
/// For the renderer (`-MultiswaySnapshotDir`): the stack overlay with sample tabs, without a real stack.
@MainActor
enum StackBarPreview {
    enum Kind: String, CaseIterable { case tabBar = "tab-bar", pill = "pill-expanded", docked = "pill-docked" }

    static func view(_ kind: Kind, width: CGFloat = 900) -> (view: AnyView, size: CGSize) {
        let model = StackBarModel()
        let pid = ProcessInfo.processInfo.processIdentifier
        let choices = ["Project Plan — Notes", "Inbox (3) — Mail", "multisway — README.md"].map {
            StackChoice(id: WindowID(), title: $0, appName: "App", pid: pid)
        }
        model.snapshot = StackSnapshot(zone: ZoneID(display: "a", key: "right"),
                                       frame: CGRect(x: 0, y: 0, width: width, height: 600), title: "Right",
                                       dockEdges: Set(ZoneSide.allCases), choices: choices,
                                       memberIDs: Set(choices.map(\.id)), snapRevision: nil, selected: choices[1].id)
        model.selectionPosition = 1
        model.badges = [pid]
        model.playing = [pid]
        model.icons = [pid: NSApplication.shared.applicationIconImage]
        let size: CGSize
        switch kind {
        case .tabBar:
            model.tabBar = true
            size = CGSize(width: width, height: StackFrames.tabBarHeight + TabStripShape.windowCornerRadius)
        case .pill, .docked:
            model.expansion = 1
            model.docking = kind == .docked ? 1 : 0
            model.horizontal = CGSize(width: 3 * model.tab + 2 * model.close + 8, height: model.row)
            model.vertical = CGSize(width: model.tab + 8, height: 3 * model.row + 2 * model.close + 8)
            size = kind == .docked ? model.vertical : model.horizontal
        }
        model.size = size
        model.canvas = size
        return (AnyView(StackBarContent(model: model, onSelect: { _ in }, onClose: { _ in }, onDismiss: {}, onToggleStyle: {})), size)
    }

    /// A tab bar with its labels aligned as `alignment`, close buttons always shown (the room kept for them).
    static func tabBar(aligned alignment: StackPillPlacement.Position, width: CGFloat = 900) -> (view: AnyView, size: CGSize) {
        let model = StackBarModel()
        let pid = ProcessInfo.processInfo.processIdentifier
        let choices = ["Notes", "Mail", "README.md"].map { StackChoice(id: WindowID(), title: $0, appName: "App", pid: pid) }
        model.snapshot = StackSnapshot(zone: ZoneID(display: "a", key: "right"),
                                       frame: CGRect(x: 0, y: 0, width: width, height: 600), title: "Right",
                                       dockEdges: Set(ZoneSide.allCases), choices: choices,
                                       memberIDs: Set(choices.map(\.id)), snapRevision: nil, selected: choices[1].id)
        model.selectionPosition = 1
        model.badges = [pid]
        model.playing = [pid]
        model.icons = [pid: NSApplication.shared.applicationIconImage]
        model.tabBar = true
        model.closeButtons = .always
        model.tabLabelAlignment = alignment.alignment
        let size = CGSize(width: width, height: StackFrames.tabBarHeight + TabStripShape.windowCornerRadius)
        model.size = size
        model.canvas = size
        return (AnyView(StackBarContent(model: model, onSelect: { _ in }, onClose: { _ in }, onDismiss: {}, onToggleStyle: {})
            .background(Color(nsColor: .windowBackgroundColor))), size)
    }

    /// A zone (grey) with its pill where the Position setting `position` puts it: 6 pt side insets and the
    /// 7 pt top gap, as `StackPill.panelBounds` and `StackPillPlacement` place it.
    static func pill(at position: StackPillPlacement.Position, zone: CGSize = CGSize(width: 700, height: 140)) -> (view: AnyView, size: CGSize) {
        let model = StackBarModel()
        let pid = ProcessInfo.processInfo.processIdentifier
        let choices = ["Notes", "Mail", "README.md"].map { StackChoice(id: WindowID(), title: $0, appName: "App", pid: pid) }
        model.snapshot = StackSnapshot(zone: ZoneID(display: "a", key: "right"),
                                       frame: CGRect(origin: .zero, size: zone), title: "Right",
                                       dockEdges: Set(ZoneSide.allCases), choices: choices,
                                       memberIDs: Set(choices.map(\.id)), snapRevision: nil, selected: choices[1].id)
        model.selectionPosition = 1
        model.icons = [pid: NSApplication.shared.applicationIconImage]
        model.horizontal = CGSize(width: 3 * model.tab + 8 * model.scale, height: model.row)
        model.size = model.horizontal
        model.canvas = model.horizontal
        // Bounds with y up, as AppKit: the pill's top at bounds.maxY.
        let side = StackPill.pillSideInset, top = StackPill.pillTopInset
        let bounds = CGRect(x: side, y: side, width: zone.width - 2 * side, height: zone.height - side - top)
        let placement = StackPillPlacement(position: position)
        let frame = StackPillPlacement.frame(size: model.horizontal, near: placement.center(in: bounds), in: bounds)
        let pill = StackBarContent(model: model, onSelect: { _ in }, onClose: { _ in }, onDismiss: {}, onToggleStyle: {})
        return (AnyView(ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.25))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.gray.opacity(0.5)) }
            pill.offset(x: frame.minX, y: zone.height - frame.maxY)
        }
        .frame(width: zone.width, height: zone.height)
        .background(Color(nsColor: .windowBackgroundColor))), zone)
    }
}
#endif

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
