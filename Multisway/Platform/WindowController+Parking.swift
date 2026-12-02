import AppKit
@preconcurrency import ApplicationServices
import os

// Parking hidden stack windows off-screen (Settings → Window Stacks → "Keep hidden stack windows
// off-screen"). Only a stack's selected window sits in its zone; the others wait just past a corner of
// their display (`StackParking`), so an app that brings all its windows forward (⌘-Tab, the Dock, its own
// activation) has nothing to show over another app's window. Switching tabs moves the chosen window in
// and the previous one out. Focus moving to a parked window from outside (⌘-Tab, the Dock, App Exposé)
// makes it the stack's selection, which brings it in the same way.
//
// `offscreen` holds where each parked window was put and the frame it came from. Multisway's own moves
// update it before they are made, so the move notifications they cause don't count as the user moving a
// window. Windows come back into their zone (or to where they were) when they leave their stack, when the
// setting is turned off, when their app is left alone, when the displays change, when the screen locks
// and when Multisway quits. Each pass is bounded: every window is moved at most once, nothing polls.
extension WindowController {
    struct ParkedWindow {
        /// Where the window was put.
        var frame: CGRect
        /// Where it was before: its place in the zone.
        var home: CGRect
        /// When its app last moved it from its parking place (uptime), to tell an app that insists.
        var movedByApp: [TimeInterval] = []
        /// When it was parked (uptime): the most recent is the one its app shows when it comes forward.
        var parkedAt = ProcessInfo.processInfo.systemUptime
    }

    var parkingAllowed: Bool {
        parkingEnabled && !screenLocked && !asleep && displaysAreReady
            && ProcessInfo.processInfo.systemUptime >= sessionSettlingUntil
    }

    func setParkingEnabled(_ enabled: Bool) {
        queue.async {
            guard enabled != self.parkingEnabled else { return }
            self.parkingEnabled = enabled
            self.log.notice("Parking hidden stack windows is now \(enabled ? "on" : "off", privacy: .public)")
            if enabled { self.scheduleParking() } else { self.unparkAll(reason: "setting turned off") }
            self.sweepStranded(pids: nil, reason: "setting changed")
        }
    }

    /// The Mac or its displays are going to sleep, or woke: parked windows come back before the sleep
    /// (nothing is left off-screen if the Mac doesn't wake the way it went to sleep) and go out again once
    /// it has woken and settled.
    /// Debug runner only: `-MultiswayDebugParkingFixOff YES` turns off `setAsleep` and `bringBackOnActivation`,
    /// to show what happened without them.
    var parkingFixOff: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "MultiswayDebugParkingFixOff")
        #else
        false
        #endif
    }

    func setAsleep(_ asleep: Bool) {
        guard !parkingFixOff else { return }
        queue.async {
            guard self.asleep != asleep else { return }
            self.asleep = asleep
            if asleep { self.unparkAll(reason: "going to sleep") } else { self.scheduleParking(after: 1_700) }
        }
    }

    /// An app came forward and its focused window isn't one of its stacked windows (`followFocus` found
    /// nothing to select). When its stacked windows are all parked and it has no window of its own in focus,
    /// the most recently parked one comes in as its stack's selection, with the focus.
    func bringBackOnActivation(pid: pid_t) {
        guard parkingEnabled, !parkingFixOff, !offscreen.isEmpty,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
        let members = stacks.occupiedZones.flatMap { stacks.members(in: $0) }.filter { windows[$0.id]?.pid == pid }
        guard !members.isEmpty else { return }
        let focus = activatedFocus(pid: pid)
        guard let id = StackParking.windowToBringBack(focus: focus, members: members.map { ($0.id, offscreen[$0.id]?.parkedAt) }),
              let zone = stacks.zone(of: id), let window = windows[id] else { return }
        let focuses = StackParking.focusesBroughtBack(focus)
        log.notice("Outside focus: pid \(pid, privacy: .public) came forward with no stacked window in focus (\(String(describing: focus), privacy: .public)) and all of them parked; its last one comes in\(focuses ? " with the focus" : ", the dialog keeps the focus", privacy: .public)")
        selectParked(id, in: zone)
        guard focuses else { return }
        _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(window.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    /// What the app in front has focused, read from its focused window itself (not only standard ones).
    func activatedFocus(pid: pid_t) -> StackParking.ActivatedFocus {
        let app = application(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.15)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value)
        if result == .noValue || (result == .success && value == nil) { return .none }
        guard result == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return .unknown }
        let element = value as! AXUIElement
        if let window = standardWindow(element, pid: pid) {
            return id(for: window).flatMap { stacks.zone(of: $0) } != nil ? .member : .otherWindow
        }
        guard attribute(element, kAXRoleAttribute, as: String.self) == kAXWindowRole else { return .unknown }
        let subrole = attribute(element, kAXSubroleAttribute, as: String.self)
        if subrole == kAXStandardWindowSubrole { return .otherWindow }   // full screen or minimized
        if subrole == kAXDialogSubrole || subrole == kAXSystemDialogSubrole { return .dialog }
        return .panel
    }

    /// How long focus on a parked window must last before the window comes in.
    static let parkedFocusSettle = 140

    /// Focus moved to a parked window from outside Multisway: ⌘-Tab or the Dock to an app whose last
    /// window it was, App Exposé, the app's Window menu, or the app itself. It becomes its stack's
    /// selection (and comes in) only when, `parkedFocusSettle` ms later, the app is still in front, that
    /// window still has its focus, nothing newer was asked of Multisway, and the user didn't just click
    /// another window of that app. Apps often focus their last or main window for a moment when they are
    /// activated by a click on another of their windows; without this, that moment would pull the parked
    /// window into its zone, on another display as like as not. Every decision is logged.
    func considerParkedFocus(_ window: Window, id: WindowID, source: String) {
        guard pendingParkedFocus?.id != id else { return }
        let token = UUID()
        pendingParkedFocus = (id, token)
        let generation = focusGeneration
        let requested = ProcessInfo.processInfo.systemUptime
        // Only a click on another window of the same app can be followed by a brief, unwanted focus here;
        // anything else (Mission Control, App Exposé, ⌘-Tab, the Dock, the Window menu) is the user choosing
        // this window, and it comes in at once: Mission Control has just zoomed it to its parking place.
        let clickedSameApp = recentClickWindow(since: requested - 1.0).map {
            $0.pid == window.pid && !StackParking.isParked($0.frame, displays: settledDisplays.map(\.bounds))
        } ?? false
        queue.asyncAfter(deadline: .now() + .milliseconds(clickedSameApp ? Self.parkedFocusSettle : 0)) {
            guard self.pendingParkedFocus?.token == token else { return }
            self.pendingParkedFocus = nil
            let pid = window.pid
            let zone = self.stacks.zone(of: id)
            let place = zone.map { String($0.keys.joined(separator: "+").prefix(8)) } ?? "no stack"
            @Sendable func decide(_ outcome: String) {
                self.log.notice("Outside focus: pid \(pid, privacy: .public)'s parked window in \(place, privacy: .public) (\(source, privacy: .public)): \(outcome, privacy: .public)")
            }
            guard generation == self.focusGeneration else { decide("left parked, newer input"); return }
            guard let zone, self.offscreen[id] != nil else { decide("no longer parked"); return }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                decide("left parked, the app is no longer in front"); return
            }
            guard let focused = self.focusedWindow(pid: pid), self.id(for: focused) == id else {
                decide("left parked, focus moved on to another window"); return
            }
            // The user clicked another window of this app just now, and the app focused this parked one
            // anyway: the click wins, so the clicked window gets the focus back. If the app still keeps
            // its focus here a moment later, it is the window in use and comes in: the focused window is
            // never left off-screen.
            if let click = self.recentClickWindow(since: requested - 1.0), click.pid == pid,
               !StackParking.isParked(click.frame, displays: self.settledDisplays.map(\.bounds)),
               let (clicked, _) = self.windowForDrag(server: (pid, click.frame), deadline: .now() + .milliseconds(120)),
               self.id(for: clicked) != id {
                _ = AXUIElementSetAttributeValue(clicked.element, kAXMainAttribute as CFString, kCFBooleanTrue)
                _ = AXUIElementSetAttributeValue(clicked.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                _ = AXUIElementPerformAction(clicked.element, kAXRaiseAction as CFString)
                decide("left parked, a click on another window of the app wins; focus given back to that window")
                self.queue.asyncAfter(deadline: .now() + .milliseconds(250)) {
                    guard generation == self.focusGeneration, self.offscreen[id] != nil,
                          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                          let now = self.focusedWindow(pid: pid), self.id(for: now) == id,
                          let zone = self.stacks.zone(of: id) else { return }
                    decide("the app kept its focus on it; brought in")
                    self.selectParked(id, in: zone)
                }
                return
            }
            decide(clickedSameApp ? "brought in after \(Self.parkedFocusSettle) ms" : "brought in at once (not after a click on another of its windows)")
            self.selectParked(id, in: zone, holdOthers: Self.exitAnimation)
        }
    }

    /// How long Mission Control's and App Exposé's closing animation lasts (measured: about 0.45 s).
    static let exitAnimation = 600

    /// Makes a parked window its stack's selection and brings it in at once. The window shown there
    /// before is parked only after `holdOthers` ms: when the user picked this window in Mission Control or
    /// App Exposé, the windows are still flying back to their places, and one flying to the corner would
    /// show; a moment later it is behind the chosen window and goes unseen.
    func selectParked(_ id: WindowID, in zone: ZoneID, holdOthers: Int = 0) {
        if holdOthers > 0 {
            parkingHolds[zone] = ProcessInfo.processInfo.systemUptime + Double(holdOthers) / 1000
            scheduleParkingAfterHold(zone, after: holdOthers)
        }
        stacks.select(id, in: zone)
        // Until it has moved in, the window on screen in the zone is still the previous one; the
        // visibility check mustn't take that as the selection.
        settle(zone)
        arrangeParking(zones: [zone])
        notifyStackChanged()
    }

    /// When the left button went down at or after `since` (uptime), the window that was under the pointer
    /// there (its app and frame; Multisway's own panels and the Dock don't count); nil otherwise.
    /// Only a click on an app's own window counts (normal level); one in Mission Control, App Exposé, the
    /// Dock or the menu bar doesn't.
    func recentClickWindow(since: TimeInterval) -> (pid: pid_t, frame: CGRect)? {
        guard let click = ClickRecorder.last, click.time >= since, click.layer == 0, let pid = click.pid,
              pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        return (pid, click.frame)
    }

    /// True when `window` is the focused window of the app in front: the window the user is using.
    func isFocusedInFront(_ window: Window) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid,
              let focused = focusedWindow(pid: window.pid) else { return false }
        return focused.matches(window)
    }

    /// A parked window turned up away from its parking place: its app moved it (Finder does during file
    /// drags and clicks; Electron apps move a focused window back on screen). It stays in its stack
    /// (`StackParking.externalMove`): kept parked where it is, parked again once, or brought in as the
    /// selection when it is the window in use or the app insists. Returns the frame its stack gives it.
    func parkedWindowMoved(_ id: WindowID, window: Window, observed: CGRect, parked: ParkedWindow) -> CGRect? {
        let now = ProcessInfo.processInfo.systemUptime
        let recent = parked.movedByApp.filter { now - $0 < 5 }
        let displays = settledDisplays.map(\.bounds)
        let focusedInFront = isFocusedInFront(window)
        let decision = StackParking.externalMove(observed: observed, parkedAt: parked.frame, displays: displays,
                                                 focusedInFront: focusedInFront, recentMoves: recent.count)
        let zone = stacks.zone(of: id)
        let place = zone.map { String($0.keys.joined(separator: "+").prefix(8)) } ?? "no stack"
        switch decision {
        case .stillParked:
            if !observed.origin.equalTo(parked.frame.origin) { offscreen[id]?.frame = observed }
        case .repark:
            log.notice("Parking: pid \(window.pid, privacy: .public)'s parked window in \(place, privacy: .public) was moved by its app to \(Int(observed.minX), privacy: .public),\(Int(observed.minY), privacy: .public); parking it again")
            offscreen[id]?.movedByApp = recent + [now]
            if let zone { repark(id, window: window, from: observed, in: zone) }
        case .bringIn:
            log.notice("Parking: pid \(window.pid, privacy: .public)'s parked window in \(place, privacy: .public) was moved by its app (\(focusedInFront ? "it is the window in use" : "again", privacy: .public)); it comes in as the selection")
            // The app moves a focused window back on screen by itself, in a visible trip across the screen
            // that starts before Multisway hears of it. Parking its windows would repeat that on every
            // switch: they stay in their zones instead while the app runs.
            if focusedInFront, !parkingFixOff, appsShowingParkedWindows.insert(window.pid).inserted {
                log.notice("Parking: pid \(window.pid, privacy: .public) brings its focused window back on screen itself; its windows aren't parked while it runs")
            }
            offscreen[id]?.frame = observed
            offscreen[id]?.movedByApp = recent + [now]
            if let zone {
                queue.async { if self.offscreen[id] != nil, self.stacks.zone(of: id) == zone { self.selectParked(id, in: zone) } }
            }
        }
        return stacks.member(id)?.frame
    }

    private func scheduleParkingAfterHold(_ zone: ZoneID, after delay: Int) {
        queue.asyncAfter(deadline: .now() + .milliseconds(delay + 20)) {
            guard let until = self.parkingHolds[zone], ProcessInfo.processInfo.systemUptime >= until else { return }
            self.parkingHolds[zone] = nil
            self.arrangeParking(zones: [zone])
        }
    }

    /// Puts a window that its app moved away from its parking place back at one (position only).
    private func repark(_ id: WindowID, window: Window, from current: CGRect, in zone: ZoneID) {
        guard let display = settledDisplays.first(where: { $0.id == zone.display }) else { return }
        commandDisplayRevision = displayState.withLock { $0.revision }
        let all = settledDisplays.map(\.bounds)
        let others = settledDisplays.filter { $0.id != display.id }.map(\.bounds)
        guard let spot = StackParking.spots(size: current.size, display: display.bounds, others: others).first else { return }
        offscreen[id]?.frame = spot
        guard setPosition(spot.origin, of: window) else { return }
        if let landed = settledFrame(of: window, interactive: true, matching: { StackParking.isParked($0, displays: all) }),
           StackParking.isParked(landed, displays: all) {
            offscreen[id]?.frame = landed
        }
    }

    /// Windows at a parking place that Multisway doesn't hold as parked (left by a crash, an earlier build,
    /// or anything else) come back on screen: into their stack's zone when they are in one, else centred
    /// on their display. Runs at launch, when an app comes forward (that app only) and when the setting
    /// changes; never on a timer.
    func sweepStranded(pids: Set<pid_t>?, reason: String) {
        guard permissionAvailable(), displaysAreReady, !settledDisplays.isEmpty else { return }
        let own = ProcessInfo.processInfo.processIdentifier
        let bounds = settledDisplays.map(\.bounds)
        let trackedFrames = offscreen.compactMap { id, parked in windows[id].map { (pid: $0.pid, frame: parked.frame) } }
        // All windows, not only those on screen: a window pushed entirely off a display reads as off screen.
        let stranded = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { window in
                window.layer == 0 && window.pid != own && (pids?.contains(window.pid) ?? true)
                    && StackParking.isStranded(window.frame, displays: bounds, tracked: trackedFrames.contains {
                        $0.pid == window.pid && $0.frame.matchesWindowFrame(window.frame, tolerance: 4)
                    })
            }
        guard !stranded.isEmpty else { return }
        commandDisplayRevision = displayState.withLock { $0.revision }
        let deadline = DispatchTime.now() + .seconds(1)
        for server in stranded.prefix(20) {
            guard DispatchTime.now() < deadline else { break }
            let app = application(server.pid)
            _ = AXUIElementSetMessagingTimeout(app, 0.15)
            guard let element = (attribute(app, kAXWindowsAttribute, as: [AXUIElement].self) ?? []).prefix(40).first(where: { element in
                      readFrame(of: Window(pid: server.pid, element: element), timeout: 0.15)?
                          .matchesWindowFrame(server.frame, tolerance: 4) == true
                  }), let window = standardWindow(element, pid: server.pid) else { continue }
            var target: CGRect
            if let id = id(for: window), let zone = stacks.zone(of: id), let layout = settledLayouts,
               let display = settledDisplays.first(where: { $0.id == zone.display }),
               let region = layout.layout(for: display.id).region(zone, in: display.usableBounds) {
                target = fittedFrame(for: id, zone: stackFrame(zone, zoneFrame: region.frame, for: id), within: region.frame, on: display)
                offscreen[id] = nil
            } else {
                let display = self.display(for: server.frame, in: settledDisplays) ?? settledDisplays[0]
                target = StackParking.rescueFrame(size: server.frame.size, display: display.usableBounds)
            }
            if place(window, from: server.frame, at: target, knownMovable: true, rollback: false) == nil {
                _ = setPosition(target.origin, of: window)
            }
            if let id = id(for: window), let zone = stacks.zone(of: id), let landed = readFrame(of: window) {
                stacks.updateFrame(of: id, in: zone, to: landed)
            }
            log.notice("Parking: brought back a stranded window of pid \(server.pid, privacy: .public) from \(Int(server.frame.minX), privacy: .public),\(Int(server.frame.minY), privacy: .public) to \(Int(target.minX), privacy: .public),\(Int(target.minY), privacy: .public) \(Int(target.width), privacy: .public)×\(Int(target.height), privacy: .public) (\(reason, privacy: .public))")
        }
        scheduleParking()
    }

    /// From outside the window queue: `sweepStranded` for these apps (nil: every app).
    func requestStrandedSweep(pids: Set<pid_t>?, reason: String) {
        queue.async { self.sweepStranded(pids: pids, reason: reason) }
    }

    /// From outside the window queue: parks and brings back windows as the stacks and settings say now.
    func requestParking() {
        queue.async { self.scheduleParking() }
    }

    /// Runs `arrangeParking` once the current work on the queue is done. Repeated requests coalesce.
    func scheduleParking(after delay: Int = 0, waits: Int = 0) {
        guard parkingEnabled, !parkingScheduled else { return }
        parkingScheduled = true
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            self.parkingScheduled = false
            // Leave windows alone while the user drags or resizes one; look again shortly after.
            if self.dragTarget != nil || self.nativeDrag != nil || self.edgeResize != nil || self.pointerResize != nil {
                if waits < 40 { self.scheduleParking(after: 150, waits: waits + 1) }
                return
            }
            self.arrangeParking()
        }
    }

    /// For each stack (or only `zones`): its selected window in its zone, the others parked.
    func arrangeParking(zones: [ZoneID]? = nil) {
        guard parkingAllowed, permissionAvailable(), let layout = settledLayouts else { return }
        commandDisplayRevision = displayState.withLock { $0.revision }
        let started = DispatchTime.now()
        var moved = 0
        var selectionMoved = false
        var excluded: [pid_t: Bool] = [:]
        // Parked windows that are no longer in any stack go back where they were.
        for id in offscreen.keys where stacks.zone(of: id) == nil { unpark(id, to: nil) }
        for zone in zones ?? stacks.occupiedZones {
            guard displaysAreCurrent, let display = settledDisplays.first(where: { $0.id == zone.display }),
                  let region = layout.layout(for: display.id).region(zone, in: display.usableBounds) else { continue }
            let members = stacks.members(in: zone)
            let eligible = Set(members.filter { member in
                guard !member.isResized, !pendingRecovery.contains(member.id), let pid = windows[member.id]?.pid else { return false }
                if excluded[pid] == nil {
                    excluded[pid] = AppExclusions.excludes(pid: pid, .snapping) || appsShowingParkedWindows.contains(pid)
                }
                return excluded[pid] == false
            }.map(\.id))
            let selected = stacks.selectedWindow(in: zone)
            // The window that took the place of a selected window that left the stack.
            let fallback = selected == nil
                ? stacks.candidate(in: zone, from: nil, direction: .next, skipping: Set(members.map(\.id)).subtracting(eligible))
                : nil
            let plan = StackParking.plan(members: members.map(\.id), selected: selected, fallback: fallback,
                                         eligible: eligible, parked: Set(offscreen.keys))
            if let select = plan.select {
                stacks.select(select, in: zone)
                selectionMoved = true
            }
            if let id = plan.bringIn, bringIn(id, in: zone, zoneFrame: region.frame, on: display) { moved += 1 }
            for id in plan.release where offscreen[id] != nil {
                unpark(id, to: nil)
                moved += 1
            }
            // Held after a pick in Mission Control or App Exposé (`selectParked`): the others wait.
            if let until = parkingHolds[zone], ProcessInfo.processInfo.systemUptime < until { continue }
            for id in plan.park where park(id, in: zone, zoneFrame: region.frame, on: display) { moved += 1 }
        }
        if moved > 0 {
            let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000
            log.notice("Parking: moved \(moved, privacy: .public) window(s) in \(milliseconds, privacy: .public) ms; \(self.offscreen.count, privacy: .public) parked")
        }
        if selectionMoved { notifyStackChanged() }
    }

    /// Moves a parked window into its zone (at the frame a stacked window takes there now). Returns
    /// whether it moved.
    @discardableResult
    func bringIn(_ id: WindowID, in zone: ZoneID, zoneFrame: CGRect, on display: WindowDisplay) -> Bool {
        guard let parked = offscreen[id], let window = windows[id] else { return false }
        let target = fittedFrame(for: id, zone: stackFrame(zone, zoneFrame: zoneFrame, for: id), within: zoneFrame, on: display)
        _ = AXUIElementSetMessagingTimeout(window.element, 0.25)
        let current = readFrame(of: window, timeout: 0.25) ?? parked.frame
        // From here on its moves are its way into the zone, not the user's.
        offscreen[id] = nil
        // Its zone is as it was: one position write puts it back where it was, at the size it kept. Asking
        // again for a size (a terminal's rows, an app's minimum, an app that refuses) cost two settle waits
        // before the switch could go on.
        if !parkingFixOff, StackParking.returnsByPosition(home: parked.home, size: current.size, goal: target, zone: zoneFrame,
                                                             usable: display.usableBounds),
           setPosition(parked.home.origin, of: window) {
            let landed = readFrame(of: window, timeout: 0.1) ?? CGRect(origin: parked.home.origin, size: current.size)
            if StackFrames.isInZone(landed, zone: zoneFrame) { stacks.updateFrame(of: id, in: zone, to: landed) }
            verifiedFrames[id] = nil
            return true
        }
        let placed = place(window, from: current, at: target, knownMovable: true, rollback: false)
            ?? readFrame(of: window, timeout: 0.25)
        guard let placed else { return false }
        if StackFrames.isPlaced(placed, zone: zoneFrame) || placed.matchesWindowFrame(target) {
            stacks.updateFrame(of: id, in: zone, to: placed)
        } else {
            log.error("Parking: a window of pid \(window.pid, privacy: .public) didn’t come back into its zone")
        }
        verifiedFrames[id] = nil
        return true
    }

    /// Parks a window that is in its zone. Returns whether it was parked. A window that isn't where
    /// Multisway put it is left alone (the usual checks decide what happened to it).
    @discardableResult
    func park(_ id: WindowID, in zone: ZoneID, zoneFrame: CGRect, on display: WindowDisplay) -> Bool {
        guard offscreen[id] == nil, let window = windows[id], let member = stacks.member(id) else { return false }
        _ = AXUIElementSetMessagingTimeout(window.element, 0.25)
        // Never the window the user is using. During a switch the previous window can still hold focus for
        // a moment; look once more shortly after.
        if isFocusedInFront(window) {
            let retries = parkRetries[id, default: 0]
            if retries < 2 {
                parkRetries[id] = retries + 1
                scheduleParking(after: 350)
            }
            log.info("Parking: left pid \(window.pid, privacy: .public)'s window in its zone, it is the focused window in front")
            return false
        }
        parkRetries[id] = nil
        guard let current = readFrame(of: window, timeout: 0.25),
              current.matchesWindowFrame(member.frame) || StackFrames.isPlaced(current, zone: zoneFrame) else { return false }
        let all = settledDisplays.map(\.bounds)
        let others = settledDisplays.filter { $0.id != display.id }.map(\.bounds)
        for spot in StackParking.spots(size: current.size, display: display.bounds, others: others).prefix(2) {
            // Recorded first: the move notification this causes is Multisway's own.
            offscreen[id] = ParkedWindow(frame: spot, home: current)
            guard setPosition(spot.origin, of: window) else { break }
            let landed = settledFrame(of: window, interactive: true) { StackParking.isParked($0, displays: all) }
            if let landed, StackParking.isParked(landed, displays: all) {
                offscreen[id] = ParkedWindow(frame: landed, home: current)
                return true
            }
        }
        // macOS kept it on screen: put it back in its zone.
        offscreen[id] = nil
        _ = setPosition(current.origin, of: window)
        log.error("Parking: macOS kept a window of pid \(window.pid, privacy: .public) on screen; left in its zone")
        return false
    }

    /// Moves a parked window back: into its stack's zone when it still has one, else to where it was
    /// before it was parked (`to` overrides both).
    func unpark(_ id: WindowID, to target: CGRect?) {
        guard let parked = offscreen.removeValue(forKey: id), let window = windows[id] else { return }
        var goal = target ?? parked.home
        if target == nil, let zone = stacks.zone(of: id), let layout = settledLayouts,
           let display = settledDisplays.first(where: { $0.id == zone.display }),
           let region = layout.layout(for: display.id).region(zone, in: display.usableBounds) {
            goal = fittedFrame(for: id, zone: stackFrame(zone, zoneFrame: region.frame, for: id), within: region.frame, on: display)
        }
        _ = AXUIElementSetMessagingTimeout(window.element, 0.2)
        let current = readFrame(of: window, timeout: 0.2) ?? parked.frame
        let placed = place(window, from: current, at: goal, knownMovable: true, rollback: false)
        // An app that refuses the size still gets its position, so the window is reachable.
        if placed == nil { _ = setPosition(goal.origin, of: window) }
        if let placed, let zone = stacks.zone(of: id) { stacks.updateFrame(of: id, in: zone, to: placed) }
    }

    /// Brings every parked window back into its zone.
    func unparkAll(reason: String) {
        guard !offscreen.isEmpty else { return }
        commandDisplayRevision = displayState.withLock { $0.revision }
        let count = offscreen.count
        let deadline = DispatchTime.now() + .seconds(2)
        for id in Array(offscreen.keys) {
            guard DispatchTime.now() < deadline else { break }
            unpark(id, to: nil)
        }
        log.notice("Parking: brought back \(count, privacy: .public) window(s) (\(reason, privacy: .public))")
        offscreen.removeAll()
    }

    /// When Multisway quits: every parked window comes back. Waits for the window queue, so call it only
    /// at the end.
    func unparkAllNow() {
        queue.sync { self.unparkAll(reason: "Multisway quit") }
    }

    /// True when `id` is parked and `observed` is still its parking place.
    func isStillParked(_ id: WindowID, at observed: CGRect) -> Bool {
        guard let parked = offscreen[id] else { return false }
        return abs(observed.minX - parked.frame.minX) <= 3 && abs(observed.minY - parked.frame.minY) <= 3
    }

    /// At launch, after a crash or a forced quit: saved stack windows still waiting at a parking place
    /// come back to their saved frame. Runs whether or not stacks are restored.
    func rescueParkedWindows(_ saved: SavedStacks?, displays: [WindowDisplay]) {
        guard let saved, !saved.stacks.isEmpty, permissionAvailable() else { return }
        let bounds = displays.map(\.bounds)
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap { info -> (pid: pid_t, frame: CGRect, number: UInt32)? in
                guard let window = Self.serverWindow(info), window.layer == 0,
                      let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return nil }
                return (window.pid, window.frame, number)
            }
        let parked = onScreen.filter { StackParking.isParked($0.frame, displays: bounds) }
        guard !parked.isEmpty else { return }
        commandDisplayRevision = displayState.withLock { $0.revision }
        let deadline = DispatchTime.now() + .milliseconds(1500)
        var rescued = 0
        let savedWindows = saved.stacks.flatMap(\.windows)
        for pid in Set(parked.map(\.pid)) where savedWindows.contains(where: { $0.pid == pid }) {
            guard DispatchTime.now() < deadline else { break }
            let app = application(pid)
            _ = AXUIElementSetMessagingTimeout(app, 0.1)
            // The app's windows that sit at a parking place. Windows parked at the same place can't be told
            // apart here; each goes back to one of the saved frames, and restoring the stacks sorts them out.
            var waiting = (attribute(app, kAXWindowsAttribute, as: [AXUIElement].self) ?? []).prefix(40).compactMap { element -> (Window, CGRect)? in
                let window = Window(pid: pid, element: element)
                guard let frame = readFrame(of: window, timeout: 0.1), StackParking.isParked(frame, displays: bounds) else { return nil }
                return (window, frame)
            }
            // Saved windows whose window is parked now, the surest (same window number) first.
            let numbers = Set(parked.filter { $0.pid == pid }.map(\.number))
            let mine = savedWindows.filter { $0.pid == pid }
                .sorted { ($0.windowNumber.map(numbers.contains) ?? false) && !($1.windowNumber.map(numbers.contains) ?? false) }
            for savedWindow in mine {
                guard DispatchTime.now() < deadline, !waiting.isEmpty else { break }
                let numbered = savedWindow.windowNumber.flatMap { number in parked.first { $0.number == number && $0.pid == pid } }
                let index = numbered.flatMap { server in waiting.firstIndex { $0.1.matchesWindowFrame(server.frame) } } ?? 0
                let (window, frame) = waiting.remove(at: index)
                if place(window, from: frame, at: savedWindow.frame, knownMovable: true, rollback: false) == nil {
                    _ = setPosition(savedWindow.frame.origin, of: window)
                }
                rescued += 1
            }
        }
        if rescued > 0 { log.notice("Parking: brought back \(rescued, privacy: .public) window(s) left parked by an earlier run") }
    }
}

/// Where and when the left mouse button last went down anywhere (global coordinates, origin at the top
/// left of the main display), from a global event monitor the app starts at launch.
enum ClickRecorder {
    /// A left mouse-down: where (global coordinates, origin at the top left of the main display), when
    /// (uptime), and the front-most visible window under it at that moment (any level: Mission Control,
    /// App Exposé, the Dock and the menu bar are windows of their own, above the apps').
    struct Click: Sendable {
        let point: CGPoint
        let time: TimeInterval
        let pid: pid_t?
        let layer: Int
        let frame: CGRect
        /// The app window the click was on (its app and frame): the front-most window at the normal level
        /// under it, when nothing lies over that window there, or only the Dock's own window. While the Dock
        /// shows, its window spans its whole display, clear everywhere but the Dock itself, so the front-most
        /// window of any level reads as the Dock's for every click on that display. Nil for a click on the
        /// Dock, the menu bar or anything else above the apps' windows.
        var window: (pid: pid_t, frame: CGRect)? = nil
    }

    private static let lock = OSAllocatedUnfairLock<Click?>(initialState: nil)
    @MainActor private static var monitor: Any?

    static var last: Click? { lock.withLock { $0 } }

    /// The app window under `point` for `Click.window`: `top` is the front-most window of any level there.
    @MainActor
    private static func appWindow(at point: CGPoint, top: Click, in list: [[String: Any]], screenTop: CGFloat)
        -> (pid: pid_t, frame: CGRect)? {
        if top.layer != 0 {
            // Only the Dock's display-wide window may lie over it, and only away from the Dock and the menu bar.
            guard let pid = top.pid, NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock",
                  let screen = NSScreen.screens.first(where: { screen in
                      CGRect(x: screen.frame.minX, y: screenTop - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
                          .matchesWindowFrame(top.frame, tolerance: 1)
                  }), screen.visibleFrame.contains(CGPoint(x: point.x, y: screenTop - point.y)) else { return nil }
        }
        let window = list.first { info in
            (info[kCGWindowLayer as String] as? Int) == 0 && (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05
                && (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?
                    .contains(point) == true
        }
        guard let pid = window?[kCGWindowOwnerPID as String] as? pid_t, pid != ProcessInfo.processInfo.processIdentifier,
              let frame = (window?[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
        else { return nil }
        return (pid, frame)
    }

    @MainActor
    static func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { event in
            // A global event's location is in screen coordinates (it has no window).
            let location = event.locationInWindow
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            let point = CGPoint(x: location.x, y: top - location.y)
            let time = ProcessInfo.processInfo.systemUptime
            // Read now: Mission Control is gone by the time focus arrives. Fully transparent windows don't count.
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] ?? []
            let under = list.first { info in
                    (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05
                        && (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?
                            .contains(point) == true
                }
            var click = Click(point: point, time: time, pid: under?[kCGWindowOwnerPID as String] as? pid_t,
                              layer: under?[kCGWindowLayer as String] as? Int ?? 0,
                              frame: (under?[kCGWindowBounds as String] as? NSDictionary)
                                  .flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero)
            click.window = appWindow(at: point, top: click, in: list, screenTop: top)
            let recorded = click
            lock.withLock { $0 = recorded }
        }
    }
}
