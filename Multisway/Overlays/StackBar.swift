import AppKit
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

    /// Reads each stack's selected window number (`WindowController.selectedWindowNumbers`), then
    /// calls back with them; set by the app.
    var readWindowNumbers: ((@escaping @MainActor @Sendable ([ZoneID: CGWindowID]) -> Void) -> Void)?
    private var mouseUpMonitor: Any?
    private var orderRequest: UUID?
    /// Sound: the Core Audio monitor (macOS 14.2 and later) while tabs are shown, the processes it last
    /// reported, and the apps among the tabs that are playing.
    private var audio: AnyObject?
    private var audioProcesses: [AudioOwners.Process] = []
    private var playing: Set<pid_t> = []

    init(readBadges: @escaping (Set<pid_t>, @escaping @MainActor @Sendable (Set<pid_t>) -> Void) -> Void) {
        self.readBadges = readBadges
    }

    /// Puts each panel directly above its stack's selected window.
    func order(_ numbers: [ZoneID: CGWindowID]) {
        for (zone, pill) in pills where visible[zone] != nil && zone != pickingZone {
            pill.order(above: numbers[zone])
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
        guard !visible.isEmpty, let readWindowNumbers else { return }
        let request = UUID()
        orderRequest = request
        for delay in delays {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self] in
                guard let self, self.orderRequest == request, !self.visible.isEmpty else { return }
                readWindowNumbers { [weak self] numbers in self?.order(numbers) }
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

    /// Shows a tab's right-click menu from its panel. While it is open the pills hold still and their
    /// pointer monitors return at once (`isShowingMenu`), so moving over the menu costs Multisway nothing.
    func presentMenu(_ menu: NSMenu, at point: NSPoint, in view: NSView) {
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
    }

    func restoreDismissed() {
        for pill in pills.values { pill.restoreDismissed() }
    }

    #if DEBUG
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
    /// Room around the pill for its shadow.
    private static let shadowMargin: CGFloat = 14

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
        model.tabBar = style == .tabBar
            && StackFrames.topInset(zone: snapshot.frame, style: .tabBar, members: snapshot.memberIDs.count) > 0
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
        if !picking && switchHold == nil { window.level = .normal }
        if showing {
            if !MotionPreference.reduce {
                fadeStarted = CACurrentMediaTime()
                if !covered { window.alphaValue = 0.70 }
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
            order(above: snapshot.windowNumber, showing: showing)
        }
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
        if panel.level != .floating {
            panel.level = .floating
            #if DEBUG
            StackPanelTrace.note("float through the switch")
            #endif
        }
    }

    /// Puts the panel directly above the stack's selected window (window server number `number`), so
    /// windows in front of that window cover it. Without a number (the window isn't on screen yet), a
    /// panel being shown goes to the front.
    func order(above number: CGWindowID?, showing: Bool = false) {
        guard let panel, panel.isVisible || showing, !picking else { return }
        if let hold = switchHold {
            let elapsed = ProcessInfo.processInfo.systemUptime - hold
            guard (number != nil && elapsed >= Self.switchSettle) || elapsed >= Self.switchLimit else { return }
            switchHold = nil
            panel.level = .normal
            #if DEBUG
            StackPanelTrace.note("back to normal level after \(Int(elapsed * 1000)) ms")
            #endif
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
    }

    func restoreDismissed() {
        dismissed = nil
    }

    func applyPreferences() {
        let defaults = UserDefaults.standard
        model.scale = CGFloat(StackAppearance.limit(defaults.object(forKey: StackAppearance.sizeKey) as? Double ?? 1,
                                                   to: StackAppearance.sizeRange))
        // The pill and the tab bar each have their own opacity.
        model.opacity = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1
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

    /// One drag of files over this pill or tab bar.
    private struct DropSession {
        let sequence: Int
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
        onClose?(id)
    }
    var menuOpen = false

    /// A right-click at `point` (panel coordinates, top-left origin). True when it was on a tab.
    func showTabMenu(at point: CGPoint, in view: NSView, location: NSPoint) -> Bool {
        guard drag == nil, !picking, let index = tabIndex(at: point),
              let id = model.snapshot?.choices[safe: index]?.id, let onTabMenu else { return false }
        onTabMenu(id, view, location)
        return true
    }

    /// The same path as clicking the tab: the highlight moves at once, then the window is raised.
    private func activate(_ id: WindowID) {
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
        guard var session = dropSession, let choice = model.snapshot?.choices[safe: index] else { return false }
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
            guard !urls.isEmpty else { dragEnded(); return [] }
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

    /// The × of pill tab `index`, in panel coordinates (top-left origin), when the pill can show it.
    private func pillCloseRect(_ index: Int) -> CGRect? {
        guard !tabBar, model.expansion >= 0.75, model.closeButtons != .off else { return nil }
        let vertical = model.docking >= 0.5
        let tabs = model.pillTabs(vertical: vertical)
        let rowHeight = vertical ? tabs.step : model.row
        let cell = vertical ? CGPoint(x: model.origin.x, y: model.origin.y + tabs.start + tabs.step * CGFloat(index))
            : CGPoint(x: model.origin.x + tabs.start + tabs.step * CGFloat(index), y: model.origin.y)
        let origin = StackBarModel.pillCloseOrigin(rowHeight: rowHeight, scale: model.scale, expansion: model.expansion)
        let size = StackBarModel.pillCloseSize * model.scale
        return CGRect(x: cell.x + origin.x, y: cell.y + origin.y, width: size, height: size).insetBy(dx: -1, dy: -1)
    }

    /// Starts classifying a press at `location` (panel coordinates, top-left origin); `pointer` on screen.
    /// An app entry (its whole cell) can be lifted; on the pill, anything else is the grip that moves it.
    /// The tab bar has no grip: its style button stays a plain button.
    private func beginPress(at location: CGPoint, pointer: CGPoint) {
        gesture = nil
        pressedChoice = nil
        pressOnEndGrip = false
        pressOnClose = model.hoveringClose != nil
            || (tabIndex(at: location).flatMap(pillCloseRect)?.contains(location) ?? false)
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
        let source = TabLiftGesture.pillSource(along: along, length: vertical ? model.size.height : model.size.width,
                                               onEntry: pressedChoice != nil && dragsOut)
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
            lift?.move(to: pointer, overHome: gesture.isHome(pointer))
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
        guard let choice = pressedChoice, let snapshot = model.snapshot, let lift, let press = gesture?.press else {
            gesture?.cancel()
            return
        }
        suppressClick = true
        model.lifted = choice.id
        lift.begin(.init(zone: snapshot.zone, window: choice.id, title: choice.title, icon: model.icons[choice.pid],
                         home: press), at: pointer) { [weak self] in
            guard let self else { return }
            self.gesture?.cancel()
            self.model.lifted = nil
        }
    }

    /// The button was released. Returns what the press was (nil when no press is tracked).
    private func pressEnded(at pointer: CGPoint) -> TabLiftGesture.Release? {
        guard let gesture else { return nil }
        self.gesture = nil
        let release = gesture.release
        let lifted = pressedChoice?.id
        pressedChoice = nil
        switch release {
        case .drop:
            let dropped = lift?.window == lifted && lift?.finish(at: pointer, overHome: gesture.isHome(pointer)) == true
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
        panel.level = .floating
        panel.allowsKey = true
        // A non-activating panel can take the keyboard without bringing Multisway forward.
        panel.makeKeyAndOrderFront(nil)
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
            panel.level = .normal
            if panel.isKeyWindow {
                // Give the keyboard back to the app the user was in, and keep the pill on screen.
                panel.orderOut(nil)
                panel.orderFrontRegardless()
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
        window.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
        window.isReleasedWhenClosed = false
        let host = StackBarHost(rootView: StackBarContent(model: model, onSelect: { [weak self] id in
            #if DEBUG
            StackPanelTrace.note("tab clicked: moving=\(self?.drag?.moving == true) suppressClick=\(self?.suppressClick == true)")
            #endif
            guard let self, self.drag?.moving != true, !self.suppressClick else { return }
            self.activate(id)
        }, onClose: { [weak self] id in
            self?.close(id)
        }, onDismiss: { [weak self] in
            self?.dismiss()
        }, onToggleStyle: { [weak self] in
            guard let self, self.drag?.moving != true, !self.suppressClick else { return }
            self.onToggleStyle?()
        }))
        // The panel owns geometry. Don't let SwiftUI's changing ideal size also resize it.
        host.sizingOptions = []
        // Files dragged from Finder or any app: spring-loading and drops on a tab.
        host.drops = self
        host.registerForDraggedTypes([.fileURL])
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
            let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
            drag = Drag(pointer: pointer, center: center, edgeGapAtCapture: placement.dock.map {
                StackPillPlacement.edgeGap(at: center.x, on: $0, in: bounds)
            })
            suppressClick = false
            beginPress(at: CGPoint(x: event.locationInWindow.x, y: panel.frame.height - event.locationInWindow.y),
                       pointer: pointer)
        case .leftMouseDragged where drag != nil && !pressOnClose:
            // Only the grip moves the pill; an app entry waits for its lift (no press is tracked while
            // the stack picker is open, and then the pill moves as before). A press on a × moves nothing.
            switch pressMoved(to: pointer) {
            case .movingPill?, nil: moveDrag(to: pointer)
            case .pending?, .lifted?, .docked?, .cancelled?: break
            }
        case .leftMouseUp:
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
            updateProximity(at: pointer)
        default:
            updateProximity(at: pointer)
        }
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

    /// The panel is larger than the pill. Clicks outside the pill go to the window below.
    private func updateMousePassThrough(at pointer: CGPoint = NSEvent.mouseLocation) {
        guard let panel else { return }
        let ignores = covered || (!tabBar && drag == nil && !picking && !pillFrame.contains(pointer))
        if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    private func updateProximity(at pointer: CGPoint) {
        guard !menuOpen else { return }
        updateMousePassThrough(at: pointer)
        guard let panel, panel.isVisible, drag == nil, !tabBar else { return }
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
            dockProgress = dockTarget
            model.docking = abs(dockProgress)
            layoutPanel()
            stopMotion()
            return
        }
        guard displayLink == nil, selectionSlide != nil || fadeStarted != nil || model.expansion != expansionTarget || dockProgress != dockTarget,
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
            if !covered { panel?.alphaValue = 0.70 + 0.30 * t * t * (3 - 2 * t) }
            if t == 1 { finishFade() }
        }
        if previousExpansion != model.expansion || previousDock != dockProgress { layoutPanel() }
        if fadeStarted == nil, selectionSlide == nil, model.expansion == expansionTarget, dockProgress == dockTarget { stopMotion() }
    }

    private func finishSelectionSlide() {
        if let selectionSlide { model.selectionPosition = selectionSlide.to }
        selectionSlide = nil
    }

    private func finishFade() {
        fadeStarted = nil
        if !covered { panel?.alphaValue = 1 }
    }

    private func stopMotion() {
        displayLink?.invalidate()
        displayLink = nil
        lastFrameTime = nil
    }

    private func sizes(expansion: CGFloat) -> (horizontal: CGSize, vertical: CGSize) {
        let count = CGFloat(model.snapshot?.choices.count ?? 0)
        let row = (30 + 4 * expansion) * model.scale
        let tab = (30 + 100 * expansion) * model.scale
        // The × and the style button.
        let controls = 2 * 24 * model.scale * expansion
        let inset = 8 * model.scale
        return (CGSize(width: min(bounds.width, count * tab + controls + inset), height: row),
                CGSize(width: min(bounds.width, tab + inset), height: min(bounds.height, count * row + controls + inset)))
    }

    private func frame(expansion: CGFloat, docking: CGFloat) -> CGRect {
        let sizes = sizes(expansion: expansion)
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
        var reach = CGRect.null
        for docking in docks {
            for expansion: CGFloat in [0, 1] { reach = reach.union(frame(expansion: expansion, docking: docking)) }
        }
        reach = reach.union(aligned).insetBy(dx: -Self.shadowMargin, dy: -Self.shadowMargin)
        let envelope = CGRect(x: (reach.minX * scale).rounded(.down) / scale, y: (reach.minY * scale).rounded(.down) / scale,
                              width: 0, height: 0)
        let top = (reach.maxY * scale).rounded(.up) / scale
        let right = (reach.maxX * scale).rounded(.up) / scale
        let canvas = CGRect(x: envelope.minX, y: envelope.minY, width: right - envelope.minX, height: top - envelope.minY)
        pillFrame = aligned
        model.size = aligned.size
        model.canvas = canvas.size
        model.origin = CGPoint(x: aligned.minX - canvas.minX, y: canvas.maxY - aligned.maxY)
        if canvas != panel.frame { panel.setFrame(canvas, display: false) }
        updateMousePassThrough()
    }
}

/// Takes the keyboard only while the stack picker is open.
private final class StackPanel: NSPanel {
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }

    /// AppKit keeps a window that is ordered in from reaching under the menu bar. The pill's panel is
    /// larger than the pill (room for its shadow, `StackPill.shadowMargin`), so near the top of a zone
    /// that pushed the whole panel, and the pill with it, down by up to 14 pt. The panel is placed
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
    // Map 25% background to 50% foreground and 100% to 100%.
    var foregroundOpacity: Double { expandedOpacity((1 + 2 * opacity) / 3) }
    var backgroundOpacity: Double { expandedOpacity(opacity) }

    private func expandedOpacity(_ base: Double) -> Double {
        min(1, base * (1 + 0.5 * Double(expansion)))
    }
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
    /// When each tab shows its ×, and the tab whose × is under the pointer.
    var closeButtons = CloseButtonsPreference.Mode.hover
    var hoveringClose: WindowID?
    /// Where the icon and title sit in each tab of the tab bar.
    var tabLabelAlignment = Alignment.center
    /// The pill's tab under the pointer, worked out from the pointer's position: the pill's panel lets the
    /// mouse through until the pointer is over the pill, so SwiftUI's own hover tracking misses it.
    var pointerTab: WindowID?

    static let pillCloseSize: CGFloat = 11
    /// Where a pill tab's × sits in its tab (top-left, tab coordinates): at the icon's top-right corner.
    static func pillCloseOrigin(rowHeight: CGFloat, scale: CGFloat, expansion: CGFloat) -> CGPoint {
        let iconMinX = 2 * scale + (5 + 2 * expansion) * scale
        return CGPoint(x: iconMinX + 16 * scale + 4 * scale - pillCloseSize * scale,
                       y: rowHeight / 2 - 8 * scale - 4 * scale)
    }

    func showsClose(_ id: WindowID, hovered: WindowID?) -> Bool {
        switch closeButtons {
        case .off: false
        case .hover: hovered == id || hoveringClose == id
        case .always: true
        }
    }

    struct DropTarget: Equatable {
        let index: Int
        let accepts: Bool
    }

    static let tabBarControlWidth: CGFloat = 30

    /// The pill's tabs, in the pill's own coordinates (top-left): where the first starts along the
    /// strip, the step from one to the next, and their size across. Tabs shrink to fit rather than scroll.
    func pillTabs(vertical: Bool) -> (start: CGFloat, step: CGFloat, across: CGFloat) {
        let size = vertical ? self.vertical : horizontal
        let count = CGFloat(max(1, snapshot?.choices.count ?? 1))
        let inset = 4 * scale
        let controls = expansion > 0 ? 2 * close : 0
        let along = max(0, (vertical ? size.height : size.width) - controls - 2 * inset)
        let step = min(vertical ? row : tab, along / count)
        return (inset, step, vertical ? size.width - 8 * scale : row)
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

    var row: CGFloat { (30 + 4 * expansion) * scale }
    var tab: CGFloat { (30 + 100 * expansion) * scale }
    var close: CGFloat { 24 * scale * expansion }
    var titleOpacity: Double { Double(min(max((expansion - 0.25) / 0.55, 0), 1)) }
    /// The pill's own shadow. A see-through pill gets a fainter one, so it never outlines a ghost.
    var shadowOpacity: Double { 0.22 * min(1, max(0, (backgroundOpacity - 0.45) / 0.45)) }
}

private struct StackBarContent: View {
    let model: StackBarModel
    let onSelect: (WindowID) -> Void
    let onClose: (WindowID) -> Void
    let onDismiss: () -> Void
    let onToggleStyle: () -> Void
    @State private var hovered: WindowID?
    private static let shadowReach: CGFloat = 14

    var body: some View {
        if model.tabBar {
            TabBarContent(model: model, onSelect: onSelect, onClose: onClose, onToggleStyle: onToggleStyle)
        } else {
            pill
                .offset(x: model.origin.x, y: model.origin.y)
                .frame(width: model.canvas.width, height: model.canvas.height, alignment: .topLeading)
        }
    }

    private var pill: some View {
        let shape = RoundedRectangle(cornerRadius: 9 * model.scale)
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
        .opacity(model.foregroundOpacity)
        .background {
            shape.fill(.regularMaterial).opacity(model.backgroundOpacity)
        }
        .overlay {
            // The outline belongs to the pill's surface, so it fades with the background, not the icons.
            shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.44))
                .opacity(model.backgroundOpacity)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .background {
            // Only the shadow: the shape itself is cut out, so the translucent pill shows what is behind it.
            shape.fill(Color.black)
                .shadow(color: .black.opacity(model.shadowOpacity), radius: 7, y: 2)
                .mask {
                    Rectangle().padding(-Self.shadowReach)
                        .overlay { shape.blendMode(.destinationOut) }
                        .compositingGroup()
                }
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Window Stack")
    }

    private func strip(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let size = vertical ? model.vertical : model.horizontal
        // Tabs shrink to fit rather than scroll: a scroll view here started scrolling (and flashed its
        // scroller) whenever the animated size made the tabs a fraction larger than the pill, which
        // showed as a flicker on every hover. `pillTabs` is shared with the drop hit test.
        let (inset, step, across) = model.pillTabs(vertical: vertical)
        let count = CGFloat(max(1, model.snapshot?.choices.count ?? 1))
        let along = step * count
        return layout {
            layout {
                ForEach(model.snapshot?.choices ?? []) { choice in
                    tab(choice, width: vertical ? across : step, height: vertical ? step : model.row)
                }
            }
            .background(alignment: .topLeading) { selectionHighlight(vertical: vertical, step: step, across: across) }
            .overlay(alignment: .topLeading) { selectionIndicator(vertical: vertical, step: step, across: across) }
            .padding(vertical ? .vertical : .horizontal, inset)
            .frame(width: vertical ? size.width : along + 2 * inset, height: vertical ? along + 2 * inset : size.height,
                   alignment: .topLeading)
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
                .foregroundStyle(.secondary)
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
                .foregroundStyle(.secondary)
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
            RoundedRectangle(cornerRadius: 6 * scale)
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
        // Only on the expanded pill: collapsed, the icons are too small to share with a button.
        let closeShown = model.expansion >= 0.75 && model.showsClose(choice.id, hovered: model.pointerTab ?? hovered)
        let closeOrigin = StackBarModel.pillCloseOrigin(rowHeight: rowHeight, scale: scale, expansion: model.expansion)
        return Button {
            onSelect(choice.id)
        } label: {
            ZStack(alignment: .leading) {
                TabTitle(text: choice.title, size: 12 * scale, emphasis: emphasis)
                    .padding(.leading, 28 * scale)
                    .padding(.trailing, 6 * scale)
                    .opacity(model.titleOpacity)

                Group {
                    if let icon = model.icons[choice.pid] {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: "macwindow")
                    }
                }
                .frame(width: 16 * scale, height: 16 * scale)
                .overlay(alignment: .topTrailing) {
                    if !closeShown, model.badges.contains(choice.pid) {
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
                .padding(.leading, (5 + 2 * model.expansion) * scale)
            }
            .frame(width: max(0, width - 4 * scale), height: max(0, rowHeight - 6 * scale), alignment: .leading)
            .clipped()
            .background {
                if (hovered == choice.id || model.dropTarget?.index == Int(index)), !selected {
                    RoundedRectangle(cornerRadius: 6 * scale).fill(Color.primary.opacity(0.1))
                }
            }
            .overlay {
                // The stack picker's keyboard highlight, or a file drop that this tab's app would open.
                if model.pickerIndex == Int(index) || model.dropTarget == .init(index: Int(index), accepts: true) {
                    RoundedRectangle(cornerRadius: 6 * scale).strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .overlay(alignment: .topTrailing) {
                if model.pickerIndex != nil, Int(index) < 9, model.filter.isEmpty {
                    Text("\(Int(index) + 1)")
                        .font(.system(size: 9 * scale, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4 * scale)
                        .padding(.top, 2 * scale)
                        .opacity(model.titleOpacity)
                }
            }
            .opacity((matchesFilter(choice) ? 1 : 0.35) * (model.lifted == choice.id ? 0.35 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: width, height: rowHeight)
        .overlay(alignment: .topLeading) {
            // Beside the tab's button, not inside it, at the icon's top-right corner. It shows from three
            // quarters of the pill's expansion and fades in over the rest of it, rather than popping.
            FadingClose(shown: closeShown, animated: model.closeButtons == .hover) {
                CloseButton(model: model, id: choice.id, title: choice.title, size: StackBarModel.pillCloseSize * scale) {
                    onClose(choice.id)
                }
                .opacity(min(1, max(0, (model.expansion - 0.75) / 0.25)))
                .offset(x: closeOrigin.x, y: closeOrigin.y)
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
/// it. The strip blurs what is behind it like a title bar, has rounded top corners, and fills the small
/// gaps beside the rounded top corners of the window under it, so strip and window read as one shape.
/// Tabs share the width evenly (as in Safari); the selected one is filled and marked. A small button at
/// the end switches back to pills.
private struct TabBarContent: View {
    let model: StackBarModel
    let onSelect: (WindowID) -> Void
    let onClose: (WindowID) -> Void
    let onToggleStyle: () -> Void
    @State private var hovered: WindowID?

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
                        .foregroundStyle(.secondary)
                        .frame(width: Self.controlWidth, height: barHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .accessibilityLabel("Use Pills for Window Stacks")
                .help(StackStyle.pill.switchHelp)
            }
            .frame(height: barHeight)
            .opacity(model.foregroundOpacity)
            // The fillet area stays empty and lets clicks through to the window's corners.
            Color.clear.frame(height: radius).allowsHitTesting(false)
        }
        .frame(width: model.size.width, height: model.size.height)
        .background {
            Group {
                if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
                    Color(nsColor: .windowBackgroundColor)
                } else {
                    BehindWindowBlur()
                }
            }
            .opacity(model.backgroundOpacity)
            .clipShape(TabStripShape(barHeight: barHeight, radius: radius))
            .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Window Stack Tabs")
    }

    /// The selected tab's fill and accent mark: one shape that slides with `selectionPosition`, so
    /// switching windows moves it across instead of turning one tab off and another on.
    @ViewBuilder
    private func selectionHighlight(tabWidth: CGFloat, barHeight: CGFloat) -> some View {
        if let position = model.selectionPosition, tabWidth > 4 {
            RoundedRectangle(cornerRadius: 7)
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
        let shape = RoundedRectangle(cornerRadius: 7)
        let hasNext = model.snapshot?.choices.indices.contains(index + 1) == true
        let weight = emphasis(index, selected: selected)
        // A divider between neighbours fades out where the highlight is.
        let dividerOpacity = hasNext ? 1 - max(weight, emphasis(index + 1, selected: false)) : 0
        let closeShown = width >= 70 && model.showsClose(choice.id, hovered: hovered)
        return Button {
            onSelect(choice.id)
        } label: {
            HStack(spacing: 6) {
                Group {
                    if let icon = model.icons[choice.pid] {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: "macwindow")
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
                TabTitle(text: choice.title, size: 12, emphasis: weight)
                    .foregroundStyle(Color.primary.opacity(0.6 + 0.4 * weight))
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
                        .foregroundStyle(.secondary)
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
        .overlay(alignment: .trailing) {
            // Beside the tab's button, not inside it, at the tab's right end.
            FadingClose(shown: closeShown, animated: model.closeButtons == .hover) {
                CloseButton(model: model, id: choice.id, title: choice.title, size: 16) { onClose(choice.id) }
                    .padding(.trailing, 8)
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
private struct CloseButton: View {
    let model: StackBarModel
    let id: WindowID
    let title: String
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: size * 0.5, weight: .bold))
                .foregroundStyle(hovering ? Color.primary : Color.secondary)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.16 : 0.08)))
                .background(Circle().fill(.regularMaterial))
                .contentShape(Circle())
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

/// A title-bar-like blur of whatever is behind the panel.
private struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .titlebar
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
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
