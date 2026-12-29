import AppKit
@preconcurrency import ApplicationServices
import os

// Auto-join: a standard window whose frame already matches a zone (within the usual 2 pt
// tolerance) joins that zone's stack without being moved. This rebuilds stacks after
// Multisway relaunches and picks up windows that apps reopen at their last position.
//
// Triggers (all bounded and cheap): display recovery / launch (every regular app),
// app activation and launch (that app), and window creation or focus changes in apps
// Multisway already observes. Turn it off with `AutoStackPreference`.
extension WindowController {
    /// Scan `pids` (or every regular app when nil) and add matching windows to their zones' stacks.
    func adoptMatchingWindows(pids: [pid_t]? = nil, layout: DisplayLayouts, displays: [WindowDisplay],
                              after delay: Int = 0) {
        guard AutoStackPreference.enabled || MaximizedWindowsPreference.stacksMaximized else { return }
        let own = ProcessInfo.processInfo.processIdentifier
        let targets = (pids ?? NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isHidden && $0.processIdentifier != own }
            .map(\.processIdentifier))
            .filter { !AppExceptions.excludes(pid: $0, .autoJoin) }
        guard !targets.isEmpty else { return }
        let revision = displayState.withLock { $0.revision }
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            guard self.displayState.withLock({ $0.revision == revision }) else { return }
            // In the layout of now: another one may have been chosen since.
            self.adoptMatchingWindows(pids: targets, layout: self.settledLayouts ?? layout, displays: displays, scanAll: pids == nil)
        }
    }

    /// Queue-confined check of a single window, used by AX focus and window-created notifications.
    /// Looks only at that window, so stack switching (which changes focus) stays cheap.
    func adoptWindowOnQueue(_ element: AXUIElement) {
        guard AutoStackPreference.enabled || stacksMaximized, let layout = settledLayouts, !settledDisplays.isEmpty,
              displaysAreReady, ProcessInfo.processInfo.systemUptime >= sessionSettlingUntil,
              dragTarget == nil, nativeDrag == nil, edgeResize == nil, pointerResize == nil else { return }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, !AppExceptions.excludes(pid: pid, .autoJoin),
              !windows.values.contains(where: { CFEqual($0.element, element) }),
              permissionAvailable(),
              let window = standardWindow(element, pid: pid),
              let frame = readFrame(of: window),
              let display = display(for: frame, in: settledDisplays),
              let zone = matchingZone(for: frame, of: window, on: display, layout: layout) else { return }
        let id = WindowID()
        windows[id] = window
        observe(window)
        // A newly focused or created window is in front, so it becomes the stack's selection.
        stacks.place(id, in: zone, frame: frame, restoreSize: frame.size)
        log.notice("Auto-joined a window of pid \(pid, privacy: .public) into \(zone.keys.joined(separator: "+"), privacy: .public); it is now the selection")
        notifyStackChanged()
    }

    private func adoptMatchingWindows(pids: [pid_t], layout: DisplayLayouts, displays: [WindowDisplay],
                                      scanAll: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard displaysAreReady, now >= sessionSettlingUntil,
              dragTarget == nil, nativeDrag == nil, edgeResize == nil, pointerResize == nil, permissionAvailable() else { return }
        // Coalesce bursts of activation and focus events for the same app.
        let pids = scanAll ? pids : pids.filter { now - (adoptionScans[$0] ?? -.infinity) >= 0.25 }
        guard !pids.isEmpty else { return }
        for pid in pids { adoptionScans[pid] = now }
        if settledLayouts == nil {
            settledLayouts = layout
            settledDisplays = displays
        }

        // Window Server order is front to back; only visible, normal-layer windows qualify.
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { $0.layer == 0 }
        func rank(pid: pid_t, frame: CGRect) -> Int? {
            onScreen.firstIndex { $0.pid == pid && $0.frame.matchesWindowFrame(frame) }
        }

        let deadline = DispatchTime.now() + .milliseconds(scanAll ? 600 : 200)
        var found: [(window: Window, frame: CGRect, zone: ZoneID, rank: Int)] = []
        for pid in pids {
            guard DispatchTime.now() < deadline else { break }
            let app = application(pid)
            _ = AXUIElementSetMessagingTimeout(app, 0.1)
            guard let elements = attribute(app, kAXWindowsAttribute, as: [AXUIElement].self) else { continue }
            for element in elements.prefix(24) {
                guard DispatchTime.now() < deadline else { break }
                guard let window = standardWindow(element, pid: pid), id(for: window) == nil,
                      let frame = readFrame(of: window),
                      let display = display(for: frame, in: displays),
                      let zone = matchingZone(for: frame, of: window, on: display, layout: layout),
                      let order = rank(pid: pid, frame: frame) else { continue }
                found.append((window, frame, zone, order))
            }
        }
        guard !found.isEmpty, displaysAreReady else { return }

        // Add back to front so the front-most window ends up selected in each stack,
        // then keep any existing member that is in front of the newcomers selected.
        var touched: Set<ZoneID> = []
        for entry in found.sorted(by: { $0.rank > $1.rank }) {
            let id = WindowID()
            windows[id] = entry.window
            observe(entry.window)
            stacks.place(id, in: entry.zone, frame: entry.frame, restoreSize: entry.frame.size)
            touched.insert(entry.zone)
        }
        for zone in touched {
            let front = stacks.members(in: zone).compactMap { member -> (WindowID, Int)? in
                guard let window = windows[member.id], !member.isResized,
                      let order = rank(pid: window.pid, frame: member.frame) else { return nil }
                return (member.id, order)
            }.min { $0.1 < $1.1 }
            if let front { stacks.select(front.0, in: zone) }
        }
        log.info("Auto-joined \(found.count, privacy: .public) window(s) into \(touched.count, privacy: .public) zone(s)")
        notifyStackChanged()
    }

    /// The zone a window belongs to when it fills it exactly. In Tab bar style the space below the
    /// strip counts too, so a window Multisway placed below a tab bar rejoins after a relaunch.
    /// A newcomer at the full zone of a stack is moved below the strip by the refit that follows.
    /// With Stack maximized windows on, a window that fills the screen joins its display's whole-screen stack
    /// (`screenStack`), also when "Stack windows that already fill a zone" is off.
    private func matchingZone(for frame: CGRect, of window: Window, on display: WindowDisplay, layout: DisplayLayouts) -> ZoneID? {
        if let screen = screenStack(for: window, frame: frame, on: display, layout: layout) { return screen }
        guard AutoStackPreference.enabled else { return nil }
        let selected = layout.layout(for: display.id)
        if let zone = selected.geometry(in: display.usableBounds).zones.first(where: {
            StackFrames.matchesZone(frame, zone: $0.frame, style: stackStyle)
        }) {
            return ZoneID(display: display.id, key: zone.id)
        }
        // Multi-zone spans only exist once someone created one; join those too.
        return stacks.occupiedZones.first { zone in
            zone.display == display.id && zone.keys.count > 1 && !zone.isScreen
                && selected.region(zone, in: display.usableBounds).map {
                    StackFrames.matchesZone(frame, zone: $0.frame, style: self.stackStyle)
                } == true
        }
    }
}
