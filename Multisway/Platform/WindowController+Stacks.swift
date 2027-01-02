import AppKit
@preconcurrency import ApplicationServices
import os

// Stack lookup, pill snapshots, cycling and confirmed focus of the exact window.
extension WindowController {
    func stackZone(for focused: Window?, displays: [WindowDisplay]) -> (ZoneID, WindowID?)? {
        let focusedID = focused.flatMap(id(for:))
        if let focusedID { _ = reconcile(focusedID) }
        let displayID: String?
        if let focused, case .frame(let frame) = frame(of: focused) {
            displayID = display(for: frame, in: displays)?.id
        } else {
            displayID = nil
        }
        guard let zone = stacks.cycleZone(focused: focusedID, display: displayID),
              displays.contains(where: { $0.id == zone.display }) else { return nil }
        return (zone, focusedID.flatMap { stacks.zone(of: $0) == zone ? $0 : nil })
    }

    func stackSnapshot(in zone: ZoneID, focusedID: WindowID?, layout: DisplayLayouts,
                               displays: [WindowDisplay]) -> StackSnapshot? {
        let members = stacks.members(in: zone)
        guard members.count >= 2, let display = displays.first(where: { $0.id == zone.display }),
              let region = layout.layout(for: display.id).region(zone, in: display.usableBounds)
        else { return nil }
        // A member stays a tab while its window is open and not minimized or hidden: also when it sits
        // somewhere else for now (out of rotation; choosing it brings it back) or when its app is slow to
        // answer. Dropping those made a stack of two vanish on a switch. But the tabs, and the room the windows leave
        // for them (`stackFrame`), need two members that are really here (`shownMembers`).
        for member in members { _ = reconcile(member.id) }
        guard shownMembers(in: zone).count >= 2 else { return nil }
        let hidden = pendingRecovery.intersection(unshown)
        let choices = stacks.members(in: zone).filter { !hidden.contains($0.id) && windows[$0.id] != nil }.enumerated().compactMap { index, member -> StackChoice? in
            guard let window = windows[member.id] else { return nil }
            let known = appWork.has(key(window)) ? titles[member.id] : nil
            let title = known ?? attribute(window.element, kAXTitleAttribute, as: String.self)?.trimmingCharacters(in: .whitespacesAndNewlines)
            titles[member.id] = title
            let app = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? "Application"
            return StackChoice(id: member.id, title: (title?.isEmpty == false ? title : nil) ?? "Window \(index + 1)",
                               appName: app, pid: window.pid)
        }
        guard choices.count >= 2 else { return nil }
        let selected = focusedID.flatMap { id in choices.contains { $0.id == id } ? id : nil }
            ?? stacks.selectedWindow(in: zone)
        let dockEdges = Set(ZoneSide.allCases)
        return StackSnapshot(zone: zone, frame: region.frame, title: region.title, dockEdges: dockEdges,
                             choices: choices, memberIDs: Set(stacks.members(in: zone).map(\.id)),
                             snapRevision: stacks.snapRevision(in: zone), selected: selected)
    }

    /// The stack the stack picker should show: the focused window's, or the last one used.
    func pickerSnapshot(pid: pid_t?, layout: DisplayLayouts, displays: [WindowDisplay],
                        completion: @escaping @MainActor @Sendable (StackSnapshot?) -> Void) {
        queue.async {
            var snapshot: StackSnapshot?
            if self.displaysAreReady, self.permissionAvailable(),
               let (zone, focusedID) = self.stackZone(for: self.focusedWindow(pid: pid), displays: displays) {
                let marked = focusedID.map { self.markedInsteadOf($0, in: zone) ?? $0 }
                snapshot = self.stackSnapshot(in: zone, focusedID: marked, layout: layout, displays: displays)
            }
            let result = snapshot
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Tells VoiceOver users which window is now in front, e.g. "Notes, 2 of 3".
    func announceSwitch(to window: Window, id: WindowID, in zone: ZoneID) {
        let members = stacks.members(in: zone)
        guard members.count >= 2, let index = members.firstIndex(where: { $0.id == id }) else { return }
        let title = attribute(window.element, kAXTitleAttribute, as: String.self) ?? ""
        let app = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? ""
        let text = "\(title.isEmpty ? app : title), \(index + 1) of \(members.count)"
        DispatchQueue.main.async {
            guard NSWorkspace.shared.isVoiceOverEnabled else { return }
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    func cycle(_ focused: Window?, direction: StackDirection,
                       displays: [WindowDisplay], started: DispatchTime) {
        guard let (zone, focusedID) = stackZone(for: focused, displays: displays) else {
            report("Snap windows into a zone before switching.")
            return
        }

        var unavailable: Set<WindowID> = []
        for member in stacks.members(in: zone) {
            guard reconcile(member.id) != nil, let window = windows[member.id],
                  attribute(window.element, kAXMinimizedAttribute, as: Bool.self) != true else {
                unavailable.insert(member.id)
                continue
            }
        }
        // From the window the tabs mark, also when another one has the focus.
        let marked = focusedID.map { markedInsteadOf($0, in: zone) ?? $0 }
        guard let candidate = stacks.candidate(in: zone, from: marked, direction: direction,
                                               skipping: unavailable),
              let window = windows[candidate] else {
            report("There’s no available window in this stack.")
            return
        }
        if candidate == focusedID && candidate == marked && NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid {
            stacks.select(candidate, in: zone)
            return
        }
        focus(window, id: candidate, in: zone, generation: focusGeneration, started: started)
    }

    /// Brings a stacked window forward with the focus, and confirms it: three looks, 90 ms apart.
    ///
    /// The order of the calls matters when the window's app is in the background. As it comes forward, an
    /// app keys the window it used last, and that window comes forward with it: over another stack's
    /// selection, on another display as like as not. Not when the chosen window is its main window by then,
    /// which an app in the background takes in only a moment after it answers. So the window is raised and
    /// made main first, the app is asked once more (`awaitMain`), and only then activated. Measured with test
    /// windows on two displays: activating first showed the other window every time, this order never.
    ///
    /// Whatever the app focuses on the way is set aside (`switchIntent`); only how the switch ends counts.
    func focus(_ window: Window, id: WindowID, in zone: ZoneID, generation: Int, started: DispatchTime? = nil,
               origin: pid_t? = nil, attempt: Int = 0) {
        guard generation == focusGeneration, displaysAreCurrent,
              stacks.zone(of: id) == zone else {
            if attempt > 0 { endSwitch(to: id, generation: generation) }
            return
        }
        guard permissionAvailable() else {
            endSwitch(to: id, generation: generation)
            return
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // After the first request, a different foreground app means the user moved on.
        if attempt > 0, frontPID != window.pid, switchIntent?.isAbandoned(front: frontPID, origin: origin) ?? (frontPID != origin) {
            endSwitch(to: id, generation: generation)
            return
        }

        let app = application(window.pid)
        // The window with the focus can lie behind another one of its stack: a switch that couldn't move the focus
        // brought that one forward, or one still under way does. It is raised then, not taken as confirmed.
        let overtaken = attempt == 0 ? switchIntent.flatMap { $0.pendingSwitch != nil && $0.pendingSwitch != id ? $0 : nil } : nil
        let mayBeCovered = overtaken != nil || (attempt == 0 && unconfirmedSwitches[zone] != nil)
        if frontPID == window.pid, !mayBeCovered,
           let actual = attribute(app, kAXFocusedWindowAttribute, as: AXUIElement.self),
           CFEqual(actual, window.element) {
            let now = ProcessInfo.processInfo.systemUptime
            if stacks.selectedWindow(in: zone) != id { settle(zone) }
            stacks.select(id, in: zone)
            // The app's focus is there; the window order follows in a moment (`settling` waits for it).
            if switchIntent?.window == id { switchIntent?.confirm(at: now) }
            if let started {
                let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000
                log.notice("Switch to confirmed focus: \(milliseconds, privacy: .public) ms (pid \(window.pid, privacy: .public) in \(zone.keys.joined(separator: "+").prefix(8), privacy: .public))")
            }
            announceSwitch(to: window, id: id, in: zone)
            notifyStackChanged()
            return
        }
        // A window the user has clicked since the first request keeps the focus, whichever app it belongs to.
        if attempt > 0, wasClickedAway {
            endSwitch(to: id, generation: generation)
            return
        }
        guard attempt < 3 else {
            report("The app didn’t focus the selected window.")
            log.notice("Switch: pid \(window.pid, privacy: .public) didn't focus the chosen window in \(zone.keys.joined(separator: "+").prefix(8), privacy: .public)")
            endSwitch(to: id, generation: generation)
            let focused = frontPID.flatMap { focusedWindow(pid: $0) }
            let focusedID = frontPID.flatMap { focusedMember(pid: $0) }
            // The chosen window did come to the front: the mark says what the screen shows, so it stays.
            if UnconfirmedSwitch.keepsMark(on: id, front: frontMembers(in: zone), focused: focusedID) {
                unconfirmedSwitches[zone] = UnconfirmedSwitch(chosen: id, focused: focusedID)
                log.notice("Switch: pid \(window.pid, privacy: .public)'s window is in front on screen, so it keeps the mark")
                if stacks.selectedWindow(in: zone) != id { stacks.select(id, in: zone) }
                // The focus may have gone to a window in another stack: that one's mark follows it.
                if let focused, let focusedID, stacks.zone(of: focusedID) != zone, !isMarkedElsewhere(focusedID) {
                    selectFocusedWindow(focused, source: "switch not confirmed", settled: true)
                }
                publishSelections()
                return
            }
            if let focusedID, isMarkedElsewhere(focusedID) {
                // The focus never moved, and its own stack keeps its mark: what is on screen decides here in a moment.
                settle(zone)
                return
            }
            // Put the mark back on whichever window is focused.
            settling[zone] = nil
            if let focused, selectFocusedWindow(focused, source: "switch not confirmed", settled: true) {
                publishSelections()
            }
            return
        }

        if attempt == 0 { fitChosenWindow(window, id: id, in: zone) }
        if attempt == 0 {
            unconfirmedSwitches[zone] = nil
            let now = ProcessInfo.processInfo.systemUptime
            switchIntent = FocusIntent(pid: window.pid, window: id, source: .switching, at: now, generation: generation)
            pendingSiblingFocus = nil
            // Until the screen shows it in front, the window order still has the previous window there.
            settle(zone)
            if stacks.selectedWindow(in: zone) != id {
                // Mark the new tab now; the app takes a moment to bring the window forward.
                stacks.select(id, in: zone)
                publishSelections()
            }
        }
        if frontPID != window.pid, attempt == 0 {
            if Self.activatesFirst {
                _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
            } else {
                // In front and main before its app is: the app then comes forward with this window, not with
                // the one it used last. (Focus can't be given to a window of an app in the background; asking
                // changes nothing.) A busy app, Finder with many windows say, can take longer than a tenth of
                // a second to answer: a timeout still delivers the request, so it counts as sent, as in
                // `coverPass`; but that app isn't waited for any further before it is activated.
                _ = AXUIElementSetMessagingTimeout(window.element, 0.25)
                let raised = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
                if raised == .success || raised == .cannotComplete {
                    _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
                }
                if raised == .success {
                    awaitMain(window)
                } else {
                    log.notice("Switch: pid \(window.pid, privacy: .public) was slow to take the raise before it comes forward (AX result \(raised.rawValue, privacy: .public)); it may show the window it used last for a moment")
                }
            }
            AppActivation.bringForward(window.pid)
        } else if frontPID != window.pid, attempt == 1 {
            AppActivation.bringForward(window.pid, insisting: true)
        } else if let overtaken, overtaken.pid != window.pid {
            // Still in front, but another app has just been asked to come forward: this request has to be the last one.
            AppActivation.bringForward(window.pid)
        }
        _ = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementSetAttributeValue(window.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        queue.asyncAfter(deadline: .now() + .milliseconds(90)) {
            self.focus(window, id: id, in: zone, generation: generation, started: started,
                       origin: attempt == 0 ? frontPID : origin, attempt: attempt + 1)
        }
    }
}

extension WindowController {
    /// Debug runner only (`-MultiswayDebugActivateFirst YES`): a window's app is activated first, as before, so
    /// it focuses the window it used last on the way. Shows what the rest does with an app that still does.
    static var activatesFirst: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "MultiswayDebugActivateFirst")
        #else
        false
        #endif
    }

    /// Whether the user has clicked a window since the switch under way began: then they work in that one. A look at the focus can come
    /// seconds after the switch, when the window queue waits for a window that is too large for its zone.
    var wasClickedAway: Bool {
        // `focusIntent` has ended the switch for such a click already.
        guard let switchIntent else { return true }
        return ClickRecorder.last.map { $0.window != nil && switchIntent.isSuperseded(byClickAt: $0.time) } ?? false
    }

    /// The switch to `id` is over without a confirmed focus (the user moved on, or its app wouldn't focus it):
    /// what the app focuses from here on is taken at its word again.
    func endSwitch(to id: WindowID, generation: Int) {
        if switchIntent?.isPending(id, generation: generation) == true { switchIntent = nil }
    }

    /// The window that has `zone`'s mark although `focused` has the focus: the one a switch is under way to, or the one a
    /// switch brought to the front without being able to move the focus (`UnconfirmedSwitch`), while that is still so.
    func markedInsteadOf(_ focused: WindowID, in zone: ZoneID) -> WindowID? {
        let selected = stacks.selectedWindow(in: zone)
        if let selected, selected != focused, switchIntent?.pendingSwitch == selected { return selected }
        guard let kept = unconfirmedSwitches[zone] else { return nil }
        guard kept.holds(selected: selected, front: frontMembers(in: zone), focused: focused) else {
            unconfirmedSwitches[zone] = nil
            return nil
        }
        return kept.chosen
    }

    /// Whether the stack of `focused` has its mark on another window all the same (`markedInsteadOf`).
    func isMarkedElsewhere(_ focused: WindowID) -> Bool {
        stacks.zone(of: focused).flatMap { markedInsteadOf(focused, in: $0) } != nil
    }

    /// The stacked window app `pid` has the focus on. While the focus is in a popup of its own (an address bar's
    /// suggestions), its focused window isn't a standard window; its main window still is the stacked one.
    func focusedMember(pid: pid_t) -> WindowID? {
        [focusedWindow(pid: pid), mainWindow(pid: pid)].lazy.compactMap { $0 }.compactMap { self.id(for: $0) }
            .first { self.stacks.zone(of: $0) != nil }
    }

    /// The stack member in front on screen: several when windows of one app share its frame, which the window list
    /// can't tell apart. Reads only the window list.
    func frontMembers(in zone: ZoneID) -> [WindowID] {
        let members = stacks.members(in: zone).filter { !$0.isResized && !pendingRecovery.contains($0.id) }
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { $0.layer == 0 }
        for shown in onScreen {
            let matching = members.filter {
                windows[$0.id]?.pid == shown.pid && $0.frame.matchesWindowFrame(shown.frame, tolerance: 4)
            }
            if !matching.isEmpty { return matching.map(\.id) }
        }
        return []
    }

    /// Waits, for a few hundredths of a second at most, until `window`'s app reports it as its main window.
    /// The question itself is what matters: an app in the background takes a raise and a new main window in
    /// only once it has answered and turned to its next event, and one more answer from it means it has.
    func awaitMain(_ window: Window) {
        let app = application(window.pid)
        for look in 0..<4 {
            var value: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &value)
            // Not answering (busy or hung): nothing to wait for.
            guard result == .success || result == .noValue else { break }
            if let value, CFGetTypeID(value) == AXUIElementGetTypeID(), CFEqual(value, window.element) { return }
            if look < 3 { usleep(8_000) }
        }
        log.info("Switch: pid \(window.pid, privacy: .public) doesn't report the chosen window as its main window yet; activated all the same")
    }

    /// A member about to become its stack's selection takes its zone frame first, when it isn't there:
    /// a window that drifted (a size applied late, under the Dock, a few points off) or one out of rotation
    /// somewhere else. One attempt, without waiting; what the window does then is checked as usual.
    func fitChosenWindow(_ window: Window, id: WindowID, in zone: ZoneID) {
        guard let member = stacks.member(id), let place = zonePlace(zone) else { return }
        let target = stackFrame(zone, zoneFrame: place.frame, for: id)
        let goal = fittedFrame(for: id, zone: target, within: place.frame, on: place.display)
        // Its app may still be busy with what a divider drag wanted. This window is in front now, so it is the next one there.
        if dragCatchUp.contains(id) { return resize(window, to: goal, in: place.display.usableBounds, mayGoUp: true) }
        // The same with what a layout wanted.
        if isOnItsWay(id, to: goal), following[key(window)]?.isUnderWay == true { return send(window) }
        guard case .frame(let observed) = frame(of: window, timeout: 0.1),
              member.isResized || StackFrames.isInZone(observed, zone: place.frame),
              StackFrames.needsRefit(observed, goal: goal, usable: place.display.usableBounds),
              !hasRefused(id, target: target, observed: observed), !isOnItsWay(id, to: goal) else { return }
        let fitted = fitFromInside(window, from: observed, at: goal, usable: place.display.usableBounds)
        let placed = fitted.flatMap { $0.approximates(goal) ? $0 : nil }
            ?? self.place(window, from: fitted ?? observed, at: goal) ?? readFrame(of: window, timeout: 0.1)
        guard let placed else { return }
        if !placed.approximates(goal) {
            log.notice("Fit (chosen): pid \(window.pid, privacy: .public) asked for \(Self.text(goal), privacy: .public), has \(Self.text(placed), privacy: .public)")
        }
        if StackFrames.isInZone(placed, zone: place.frame) { stacks.updateFrame(of: id, in: zone, to: placed) }
    }
}

// Stack style: where a stacked window sits in its zone, and re-placing windows when that changes.
//
// In Tab bar style a zone holding two or more windows keeps a strip along its top, and its windows
// sit directly below it (`StackFrames.windowFrame`). When the zone goes from one window to two, the
// windows already there move down to make room; when it goes back to one, the strip goes and the
// window returns to the full zone. Switching style re-places every stacked window once.
//
// Re-placing is one bounded pass (`refitStacks`): each window is placed at most once, only when it is
// still exactly where Multisway put it (the full zone or the space below the strip), and a window
// that refuses the size keeps the size it has. Nothing here retries or polls.
extension WindowController {
    /// The frame a member of `zone` takes, for the current style and the number of members that show as
    /// tabs (`shownMembers`), counting `id`, the member being placed, whatever its state.
    func stackFrame(_ zone: ZoneID, zoneFrame: CGRect, members: Int? = nil, for id: WindowID? = nil) -> CGRect {
        StackFrames.windowFrame(zone: zoneFrame, style: stackStyle,
                                members: members ?? shownMembers(in: zone, including: id).count)
    }

    /// The members of `zone` that count for its tabs: all but those really somewhere else (`Member.isAway`: maximized,
    /// or on another display) and those waiting to be placed again (`pendingRecovery`) because they are minimized,
    /// their app is hidden or they closed (`unshown`). A window that is only
    /// slow, or reads as closed while the screen is locked, keeps its tab, so members coming back together
    /// (an app shown again, an unlock) are each placed below the strip at once.
    func shownMembers(in zone: ZoneID, including id: WindowID? = nil) -> [WindowStacks.Member] {
        stacks.shownMembers(in: zone, hidden: pendingRecovery.intersection(unshown), including: id).filter { windows[$0.id] != nil }
    }

    /// The user hid an app (⌘H) or showed it again. A hidden app's stacked windows don't show as tabs, so the
    /// stack's other window takes its whole zone; shown again, they are checked and placed as tabs once more.
    func appVisibilityChanged(_ pid: pid_t, hidden: Bool) {
        queue.async {
            let ids = self.windows.filter { $0.value.pid == pid && self.stacks.zone(of: $0.key) != nil }.map(\.key)
            guard !ids.isEmpty else { return }
            if hidden {
                self.pendingRecovery.formUnion(ids)
                self.unshown.formUnion(ids)
                self.notifyStackChanged()
            } else {
                // All of them at once, so each is placed again as one of the stack's tabs.
                self.unshown.subtract(ids)
                self.dirtyWindows.formUnion(ids)
                if !self.reconcileScheduled {
                    self.reconcileScheduled = true
                    self.queue.asyncAfter(deadline: .now() + .milliseconds(120)) { self.flushDirtyWindows() }
                }
            }
        }
    }

    func setStackStyle(_ style: StackStyle) {
        queue.async {
            guard style != self.stackStyle else { return }
            self.stackStyle = style
            self.log.info("Stack style is now \(style.rawValue, privacy: .public)")
            self.scheduleRefit(Set(self.stacks.occupiedZones))
            self.notifyStackChanged()
        }
    }

    /// Called from `notifyStackChanged`: a zone whose member count changed may need its windows moved
    /// (in Tab bar style, 1 → 2 windows makes room for the strip and 2 → 1 gives the room back).
    func scheduleRefitForCountChanges() {
        var counts: [ZoneID: Int] = [:]
        for zone in stacks.occupiedZones { counts[zone] = shownMembers(in: zone).count }
        let changed = counts.filter { stackCounts[$0.key] != $0.value }.map(\.key)
        stackCounts = counts
        guard stackStyle == .tabBar, !changed.isEmpty else { return }
        scheduleRefit(Set(changed))
    }

    /// Fits the windows of these zones to them in `delay` ms (`refitStacks`). A zone that can wait doesn't hold up another one.
    func scheduleRefit(_ zones: Set<ZoneID>, delay: Int = 40, waits: Int = 0) {
        let due = DispatchTime.now() + .milliseconds(delay), revision = displayState.withLock { $0.revision }
        // Display recovery re-places every window for the new geometry anyway. Only what was asked for since then counts.
        let sooner = zones.filter { zone in refits[zone].map { due < $0.due || $0.revision != revision } ?? true }
        guard !sooner.isEmpty else { return }
        for zone in sooner { refits[zone] = (due, revision) }
        queue.asyncAfter(deadline: due) {
            let now = DispatchTime.now() + .milliseconds(1), revision = self.displayState.withLock { $0.revision }
            let zones = Set(self.refits.filter { $0.value.due <= now && $0.value.revision == revision }.keys)
            self.refits = self.refits.filter { $0.value.due > now && $0.value.revision == revision }
            guard !zones.isEmpty else { return }
            // Leave windows alone while the user is dragging or resizing one; try again shortly after.
            if self.dragTarget != nil || self.nativeDrag != nil || self.edgeResize != nil || self.pointerResize != nil {
                if waits < 240 { self.scheduleRefit(zones, delay: waits < 40 ? 150 : 1_000, waits: waits + 1) }
                return
            }
            self.commandDisplayRevision = revision
            self.refitStacks(zones)
        }
    }

    #if DEBUG
    /// For the Debug command runner: snaps the app's window with this title into a zone.
    func debugSnap(pid: pid_t, title: String, slot: Int, layout: DisplayLayouts, display: String) {
        let revision = displayState.withLock {
            $0.inputRevision += 1
            return $0.revision
        }
        queue.async {
            self.commandDisplayRevision = revision
            guard let elements = self.attribute(self.application(pid), kAXWindowsAttribute, as: [AXUIElement].self),
                  let element = elements.first(where: { element in
                      // "E-1*": a title that starts with E-1 (a browser adds its own name and profile).
                      let actual = self.attribute(element, kAXTitleAttribute, as: String.self)
                      return title.hasSuffix("*") ? actual?.hasPrefix(String(title.dropLast())) == true : actual == title
                  }),
                  let window = self.standardWindow(element, pid: pid), case .frame(let original) = self.frame(of: window),
                  let screen = self.settledDisplays.first(where: { $0.id == display }) else { return }
            let zones = layout.layout(for: display).zones
            guard zones.indices.contains(slot),
                  let region = layout.layout(for: display).region(ZoneID(display: display, key: zones[slot].id), in: screen.usableBounds)
            else { return }
            self.snap(window, from: original, to: region, display: screen, restoreSize: original.size, motionRevision: nil)
        }
    }

    /// For the Debug command runner: the tab click on the app's window with this title.
    nonisolated func debugChooseTab(pid: pid_t, title: String) {
        queue.async {
            // "E-1*": a title that starts with E-1 (a browser adds its own name and profile).
            guard let (id, window) = self.windows.first(where: {
                      guard $0.value.pid == pid, let actual = self.attribute($0.value.element, kAXTitleAttribute, as: String.self) else { return false }
                      return title.hasSuffix("*") ? actual.hasPrefix(String(title.dropLast())) : actual == title
                  }),
                  let zone = self.stacks.zone(of: id) else { return }
            _ = window
            DispatchQueue.main.async { self.selectStackWindow(id, in: zone) }
        }
    }

    /// For the Debug command runner: each stack's selected window, as pid@x of its frame.
    func debugSelections(completion: @escaping @MainActor @Sendable ([String]) -> Void) {
        queue.async {
            let lines = self.stacks.occupiedZones.compactMap { zone -> String? in
                guard let id = self.stacks.selectedWindow(in: zone), let member = self.stacks.member(id),
                      let window = self.windows[id] else { return nil }
                return "\(zone.keys.joined(separator: "+").prefix(6))=\(window.pid)@\(Int(member.frame.minX))"
            }
            DispatchQueue.main.async { completion(lines) }
        }
    }

    /// For the Debug command runner: moves an app's focused window to `frame` (puts a window back after a test).
    func debugSetFrame(pid: pid_t, frame target: CGRect, from: CGRect? = nil,
                       completion: @escaping @MainActor @Sendable (CGRect?) -> Void) {
        queue.async {
            var result: CGRect?
            let window = from.flatMap { self.windowForDrag(server: (pid, $0), deadline: .now() + .milliseconds(400))?.0 }
                ?? self.focusedWindow(pid: pid) ?? self.mainWindow(pid: pid)
            if let window, let current = self.readFrame(of: window) {
                self.commandDisplayRevision = self.displayState.withLock { $0.revision }
                result = self.place(window, from: current, at: target) ?? self.readFrame(of: window)
            }
            let placed = result
            DispatchQueue.main.async { completion(placed) }
        }
    }

    /// For the Debug command runner: readiness, each stack's members and whether it counts as uncovered.
    func debugMembership(completion: @escaping @MainActor @Sendable ([String]) -> Void) {
        queue.async {
            var lines = ["ready=\(self.displaysAreReady ? "y" : "n") pending=\(self.pendingRecovery.count)"]
            let exposed = self.settledLayouts.map { self.onScreenStackZones(layout: $0, displays: self.settledDisplays) } ?? []
            for zone in self.stacks.occupiedZones {
                let members = self.stacks.members(in: zone).map { member -> String in
                    let pid = self.windows[member.id]?.pid ?? 0
                    let flags = (self.pendingRecovery.contains(member.id) ? "p" : "") + (member.isResized ? "r" : "")
                    return "\(pid)\(flags.isEmpty ? "" : ":" + flags)"
                }
                lines.append("[\(zone.keys.joined(separator: "+").prefix(8)) \(exposed.contains(zone) ? "UP" : "covered") \(members.joined(separator: ","))]")
            }
            let result = lines
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// For the Debug command runner: the stack and window id of an app's focused window.
    func debugStackTarget(pid: pid_t, completion: @escaping @MainActor @Sendable ((ZoneID, WindowID)?) -> Void) {
        queue.async {
            let target = self.focusedWindow(pid: pid).flatMap { self.id(for: $0) }
                .flatMap { id in self.stacks.zone(of: id).map { ($0, id) } }
            DispatchQueue.main.async { completion(target) }
        }
    }

    /// For the Debug command runner: every boundary a snapped window can be resized along.
    func debugSeams(completion: @escaping @MainActor @Sendable ([String]) -> Void) {
        queue.async {
            var lines = self.resizeSeams().map { seam in
                String(format: "SEAM %@ %@|%@ at %.0f span %.0f…%.0f", seam.divider.id, seam.first.id, seam.second.id,
                       seam.divider.coordinate, seam.span.lowerBound, seam.span.upperBound)
            }
            if lines.isEmpty { lines = ["SEAM none"] }
            let result = lines
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// For the Debug command runner: every stacked window's stored and actual frame.
    func debugFrames(completion: @escaping @MainActor @Sendable ([String]) -> Void) {
        queue.async {
            func text(_ rect: CGRect?) -> String {
                rect.map { String(format: "(%.0f,%.0f,%.0f,%.0f)", $0.minX, $0.minY, $0.width, $0.height) } ?? "nil"
            }
            var lines: [String] = []
            for zone in self.stacks.occupiedZones {
                let members = self.stacks.members(in: zone)
                let selected = self.stacks.selectedWindow(in: zone)
                for member in members {
                    let window = self.windows[member.id]
                    let actual = window.flatMap { self.readFrame(of: $0) }
                    let title = window.flatMap { self.attribute($0.element, kAXTitleAttribute, as: String.self) } ?? "?"
                    lines.append("FRAME zone=\(zone.keys.joined(separator: "+")) n=\(members.count) pid=\(window?.pid ?? 0)"
                                 + " title=\(title) style=\(self.stackStyle.rawValue) stored=\(text(member.frame)) actual=\(text(actual))"
                                 + (selected == member.id ? " selected" : ""))
                }
            }
            if lines.isEmpty { lines = ["FRAME none"] }
            let result = lines
            DispatchQueue.main.async { completion(result) }
        }
    }
    #endif

    /// Closes one stack window as its own close button would (an Accessibility press on that button), from
    /// the × on its tab or the tab's menu. Not Quit: only that window. The window leaves its stack through
    /// the usual window-destroyed path.
    func closeStackWindow(_ id: WindowID, in zone: ZoneID) {
        queue.async {
            guard self.permissionAvailable() else { self.notifyStackChanged(); return }
            guard let window = self.windows[id], self.stacks.zone(of: id) == zone else { return }
            guard let button = self.attribute(window.element, kAXCloseButtonAttribute, as: AXUIElement.self),
                  AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
                self.report("This window can’t be closed from Multisway.")
                return
            }
            self.log.notice("Close: pressed the close button of a window in \(zone.keys.joined(separator: "+"), privacy: .public)")
        }
    }

    /// How long a window that wouldn't take its zone frame in a refit is left alone before it is asked
    /// again (an app whose minimum is larger than the zone; a window under the Dock is asked again after
    /// this, not on every event).
    static let refitCooldown: TimeInterval = 10
    /// How long after a divider drag's last step the windows it resized are still only checked by the drag's own
    /// fitting (`refitStacks`), not by membership checks; well past the few seconds that fitting takes.
    static let dragCatchUpLimit: TimeInterval = 5
    static let overflowRetries = 2
    /// After a drag, a window in front still larger than asked is looked at again until it has held long enough
    /// (`DragSizeWatch.decision`): every `catchUpLook` while it is still changing, at most `decisionLooks` times
    /// and until `decisionLimit` after the last drag step (well inside `dragCatchUpLimit`); then the usual
    /// fitting decides.
    static let decisionLooks = 8
    static let catchUpLook: TimeInterval = 0.3
    static let decisionLimit: TimeInterval = 3

    /// Fits each member of these zones to its zone, once: every window in its zone that isn't
    /// at its frame or reaches past the usable area (under the Dock) is asked for it, hidden members
    /// included. A window that is somewhere else, out of rotation, parked or waiting for recovery is left
    /// alone. One that doesn't take its frame at once (`placeConfirmed`), or whose app doesn't answer, is followed
    /// until it is there or has come to rest at a size of its own (`follow`).
    func refitStacks(_ zones: Set<ZoneID>) {
        guard displaysAreReady, displaysAreCurrent, permissionAvailable(), let layout = settledLayouts else { return }
        var changed = false
        var atMinimum: Set<WindowID> = []
        // A divider drag going on, or asked for since the last one ended (`fitDragCatchUp`), also one that begins
        // while this runs: what the last one left is checked when that one ends.
        let released = releasedSteps
        let dragResumed = { [dragStepRequests] in dragStepRequests.withLock { $0 } != released }
        defer { if !atMinimum.isEmpty, !dragResumed() { settleDraggedDivider(including: atMinimum) } }
        let now = ProcessInfo.processInfo.systemUptime
        // The windows in front during a drag go first: one found at its minimum moves the divider back, and the
        // other members the drag left are then fitted once, to the zones they end up with.
        var work: [(zone: ZoneID, display: WindowDisplay, zoneFrame: CGRect, id: WindowID)] = []
        for zone in zones {
            guard let display = settledDisplays.first(where: { $0.id == zone.display }),
                  let zoneFrame = layout.layout(for: display.id).region(zone, in: display.usableBounds)?.frame else { continue }
            for member in stacks.members(in: zone) { work.append((zone, display, zoneFrame, member.id)) }
        }
        let fronts = work.filter { dragFront.contains($0.id) }
        // Still at work on what the drag wanted of their windows. Asking one now would only mean waiting for it.
        let busyApps = Set(dragCatchUp.compactMap { windows[$0] }.filter { appWork.isAtWork(on: key($0)) }.map(\.pid))
        let leftZones = Set(dragCatchUp.compactMap { stacks.zone(of: $0) })
        for (zone, display, zoneFrame, id) in fronts + work.filter({ !dragFront.contains($0.id) }) {
            guard displaysAreCurrent else { return }
            guard let member = stacks.member(id), stacks.zone(of: id) == zone else { continue }
            let target = stackFrame(zone, zoneFrame: zoneFrame)
            // A member a divider drag left behind is fitted wherever it is (its zone may have halved). Taken off
            // the drag's list first, so the checks below (and `reconcile`) treat it as usual.
            let leftByDrag = dragCatchUp.remove(member.id) != nil
            if leftByDrag, dragResumed() {
                dragCatchUp.insert(member.id)
                continue
            }
            // The user has sized it since the drag, and this is for the windows behind it.
            if let sized = sizedSinceDrag[id] {
                if !leftByDrag, leftZones.contains(zone), sized.step == lastLinkedResize, sized.room.matchesWindowFrame(target) { continue }
                sizedSinceDrag[id] = nil
            }
            // Looked at when its app is done, or takes too long. One that was in front as soon as it has its own size.
            if let window = windows[id], dragFront.contains(id) ? appWork.isAtWork(on: key(window)) : busyApps.contains(window.pid) {
                if now - lastLinkedResize < Self.decisionLimit {
                    if leftByDrag { dragCatchUp.insert(id) }
                    scheduleRefit([zone], delay: 100)
                    continue
                }
                // It never got its last size, so the one it still has says nothing.
                releaseWatches[id] = nil
            }
            // The divider is about to move back for a window in front at its minimum: fitted after that.
            if leftByDrag, !atMinimum.isEmpty, zone.display == lastDividerDrag?.display {
                dragCatchUp.insert(member.id)
                scheduleRefit([zone], delay: 150)
                continue
            }
            guard !member.isResized, !pendingRecovery.contains(member.id), let window = windows[member.id] else { continue }
            let goal = fittedFrame(for: member.id, zone: target, within: zoneFrame, on: display)
            if isOnItsWay(member.id, to: goal) { continue }
            // Maximized since: it stays so, and a slow app gets the time to do it.
            let maximized = leftByDrag ? nil : maximizedAt(window, zone: zoneFrame, on: display)
            if let maximized, now - maximized < Self.ownWriteGrace {
                scheduleRefit([zone], delay: 1_000)
                continue
            }
            let asked = ProcessInfo.processInfo.systemUptime, reading = frame(of: window)
            guard case .frame(let observed) = reading else {
                // Its app is too busy to say where it is, and may have missed what it was asked last. Its zone waits for it.
                if case .unavailable = reading, displaysAreCurrent, maximized == nil {
                    follow(member.id, to: goal, from: nil, in: zone, zoneFrame: zoneFrame, on: display, minimumOnly: true)
                }
                continue
            }
            if maximized != nil, MaximizedStacks.fillsScreen(observed, usable: display.usableBounds) { continue }
            // Its app was busy until now, so the size it still has says nothing.
            let answered = ProcessInfo.processInfo.systemUptime
            if answered - asked > 0.1 { releaseWatches[id]?.restart(size: observed.size, at: answered) }
            // Something else made it clearly smaller than its zone since it was placed (another tiler, macOS
            // tiling): it leaves its stack where it is, rather than being fitted back. (Not one that is still on its way, and not one
            // behind the front one that a drag has just made smaller.)
            if !leftByDrag || dragFront.contains(id), following[key(window)] == nil, StackFrames.isInZone(observed, zone: zoneFrame),
               StackFrames.leavesByShrinking(observed, placed: member.placed, zone: zoneFrame,
                                             maximum: limit(for: member.id)?.maximum ?? CGSize(width: CGFloat.infinity, height: CGFloat.infinity)),
               !answersOwnWrite(member.id, observed: observed, zone: zoneFrame) {
                _ = reconcile(member.id)
                changed = true
                continue
            }
            // After a drag every window gets its exact frame once. One behind the front one wasn't asked while its zone became
            // larger, one whose app was busy may have missed the last steps, and what it was to get may have been called off (`AppWork.stop`).
            // One that has it may still get another size it was asked for before. What its app makes of that is judged as usual, with room
            // for sizes in steps.
            let wasAsked = dragFitRetries[member.id] != nil && ownWrite(window)?.size == goal.size
            let isInexact = leftByDrag && !wasAsked && (!observed.matchesWindowFrame(goal) || mayStillLeave(goal.size, window))
            // One that stands where it was put belongs here, however much larger than its zone it is.
            let isOff = leftByDrag || observed.matchesWindowFrame(member.frame)
                ? StackFrames.needsRefit(observed, goal: goal, usable: display.usableBounds)
                : StackFrames.shouldRefit(observed, goal: goal, zone: zoneFrame, usable: display.usableBounds)
            func hasAnswered() -> Bool {
                // A drag has resized it since then.
                if !leftByDrag, let failed = lastRefit[member.id], failed.room.matchesWindowFrame(target), now - failed.time < Self.refitCooldown { return true }
                return hasRefused(member.id, target: target, observed: observed)
            }
            guard isOff || isInexact && !hasAnswered() else {
                // At its frame: nothing left to check for this drag.
                dragFitRetries[member.id] = nil
                if dragFront.remove(member.id) != nil {
                    logReleaseLook(window, observed: observed, goal: goal, watch: releaseWatches[member.id], now: now,
                                   outcome: "in its zone")
                }
                releaseWatches[member.id] = nil
                // One that is much larger than its zone is where it belongs too.
                if !observed.matchesWindowFrame(member.frame), leftByDrag || StackFrames.isInZone(observed, zone: zoneFrame) {
                    stacks.updateFrame(of: member.id, in: zone, to: observed)
                    changed = true
                }
                continue
            }
            if isOff, hasAnswered() { continue }
            // The window in front during the drag, still larger than asked: the drag's watch goes on. Unchanged
            // under smaller asks for as long as it takes to answer, counted from the drag (not from the release),
            // it is at its minimum now, and the divider goes back to where it fits. Not that long yet: asked again,
            // and looked at again the moment it will have been. One that hadn't answered yet when the drag ended is watched from now on.
            if leftByDrag, dragFront.contains(member.id),
               var watch = releaseWatches[member.id] ?? (dragFitRetries[member.id] == nil ? DragSizeWatch(size: observed.size, at: now) : nil) {
                let before = watch
                if let minimum = watch.observe(observed.size, asked: goal.size, at: now, rest: .infinity) {
                    logReleaseLook(window, observed: observed, goal: goal, watch: before, now: now,
                                   outcome: "at its minimum (unchanged under smaller asks since the drag)")
                    releaseWatches[member.id] = nil
                    dragFront.remove(member.id)
                    dragFitRetries[member.id] = nil
                    learnMinimum(member.id, minimum)
                    atMinimum.insert(member.id)
                    changed = true
                    continue
                }
                if let decision = watch.decision(at: now), (dragFitRetries[member.id] ?? 0) < Self.decisionLooks,
                   now - lastLinkedResize < Self.decisionLimit {
                    // Asked once more, in case the drag's last ask didn't reach it, and when its zone has changed since.
                    if !wasAsked { resize(window, to: goal, in: display.usableBounds) }
                    dragFitRetries[member.id, default: 0] += 1
                    releaseWatches[member.id] = watch
                    dragCatchUp.insert(member.id)
                    // Still catching up (it changed since the last look): looked at again soon, to see when it stops.
                    let next = watch.changed >= now ? min(decision, now + Self.catchUpLook) : decision
                    let delay = min(1_300, max(40, Int(((next - now) * 1000).rounded(.up)) + 15))
                    logReleaseLook(window, observed: observed, goal: goal, watch: before, now: now,
                                   outcome: "larger than asked\(watch.changed >= now ? ", still changing" : ""); looked at again in \(delay) ms")
                    scheduleRefit([zone], delay: delay)
                    continue
                }
                // Not asked for less (it is still growing into its zone), or undecided for too long: fitted below.
                releaseWatches[member.id] = nil
                dragFitRetries[member.id] = nil
            }
            /// It has its frame. If not quite, its app is slow, or keeps a size of its own (one in steps, a smallest one, or one it won't
            /// change). Seen when it has come to rest. Then it keeps what its app allows, at the zone's corner, and isn't asked again
            /// until its frame or the zone changes (`follow`).
            func conclude(_ result: (placed: CGRect?, obtained: CGRect?)) {
                if result.placed != nil {
                    lastRefit[member.id] = nil
                    refusals[member.id] = nil
                }
                if let placed = result.placed, placed.matchesWindowFrame(goal) {
                    stacks.updateFrame(of: member.id, in: zone, to: placed)
                } else {
                    if let obtained = result.obtained { stacks.updateFrame(of: member.id, in: zone, to: obtained, keepingPlaced: true) }
                    follow(member.id, to: goal, from: observed.size, wasInside: true, in: zone, zoneFrame: zoneFrame, on: display, minimumOnly: true)
                }
                changed = true
            }
            // How long the window in front takes to answer, when the drag timed it (`DragSizeWatch`).
            let answerWait = dragWatches[member.id].map { $0.wait(at: now) } ?? DragSizeWatch.confirm
            let quick = answerWait < DragSizeWatch.confirm
            if leftByDrag, isOff, dragFront.contains(member.id), quick || (dragFitRetries[member.id] ?? 0) >= 2 {
                // The window in front during the drag: at once for one that answers quickly, given as long as
                // its answers take; for a slow one (or one not timed), after two quick looks 0.6 s apart, given
                // 0.6 s more. One that still keeps a larger size is at its minimum: that is learned, and the
                // divider goes back to where it fits (a quick drag can pass a minimum before the drag can tell).
                dragFront.remove(member.id)
                dragFitRetries[member.id] = nil
                let result = placeConfirmed(window, from: observed, at: goal, usable: display.usableBounds,
                                            context: "after drag", patience: quick ? answerWait : 0.6,
                                            interrupted: dragResumed)
                if result.placed == nil, dragResumed() {
                    // A new drag began: this window is checked again when that one ends.
                    dragCatchUp.insert(member.id)
                    dragFront.insert(member.id)
                    continue
                }
                if result.placed == nil, let obtained = result.obtained,
                   obtained.width > goal.width + Self.stepTolerance || obtained.height > goal.height + Self.stepTolerance {
                    learnMinimum(member.id, CGSize(width: obtained.width > goal.width + Self.stepTolerance ? obtained.width : 0,
                                                   height: obtained.height > goal.height + Self.stepTolerance ? obtained.height : 0))
                    atMinimum.insert(member.id)
                    changed = true
                } else {
                    conclude(result)
                }
                continue
            }
            if leftByDrag, (dragFitRetries[member.id] ?? 0) < 2 {
                // After a drag: nobody waits for a slow app, neither the other windows nor the next drag. One that hasn't landed is
                // looked at again a second later; only the third look waits for it and concludes anything about its size.
                resize(window, to: goal, in: display.usableBounds, behind: stacks.selectedWindow(in: zone) != member.id)
                dragFitRetries[member.id, default: 0] += 1
                dragCatchUp.insert(member.id)
                let delay = dragFront.contains(member.id) ? 600 : 1_000
                scheduleRefit([zone], delay: delay)
                continue
            }
            dragFitRetries[member.id] = nil
            let result = placeConfirmed(window, from: observed, at: goal, usable: display.usableBounds, context: "refit",
                                        interrupted: leftByDrag ? dragResumed : nil)
            if leftByDrag, result.placed == nil, dragResumed() {
                dragCatchUp.insert(member.id)
                continue
            }
            conclude(result)
        }
        if changed { notifyStackChanged() }
    }

    /// True when the window already refused this zone frame and still has the frame it kept then.
    func hasRefused(_ id: WindowID, target: CGRect, observed: CGRect) -> Bool {
        guard let refusal = refusals[id] else { return false }
        if refusal.target.matchesWindowFrame(target), refusal.kept.matchesWindowFrame(observed) { return true }
        refusals[id] = nil
        return false
    }

    /// Every stack is fitted to its zone again (a divider drag ended, the displays settled).
    func refitAllStacks(delay: Int = 40) {
        queue.async { self.scheduleRefit(Set(self.stacks.occupiedZones), delay: delay) }
    }

    /// After a drag, a window in front turned out to be at its minimum in the zone it was left with: the dragged
    /// divider goes back as far as needed for every window with a known limit to fit, and the app saves that.
    func settleDraggedDivider(including atMinimum: Set<WindowID>) {
        guard let drag = lastDividerDrag, let layouts = settledLayouts, displaysAreReady,
              let current = dividerFraction(display: drag.display, divider: drag.divider, in: layouts, displays: settledDisplays)
        else { return }
        let fits = feasibleFraction(current, display: drag.display, divider: drag.divider, from: layouts,
                                    displays: settledDisplays, including: atMinimum)
        guard abs(fits - current) > 0.0005,
              let (proposed, changedLayout) = layouts.resizing(display: drag.display, divider: drag.divider, fraction: fits)
        else {
            log.notice("Divider: a window in front is at its minimum after the drag, but no position of the divider at \(String(format: "%.3f", current), privacy: .public) lets it fit")
            // Then it goes where a window of its size belongs.
            dragCatchUp.formUnion(atMinimum)
            scheduleRefit(Set(atMinimum.compactMap { stacks.zone(of: $0) }))
            return
        }
        let revision = displayState.withLock { $0.revision }
        guard applyLinkedResize(from: layouts, to: proposed, displays: settledDisplays, revision: revision, isOver: true) == .applied else { return }
        log.notice("Divider: moved back from \(String(format: "%.3f", current), privacy: .public) to \(String(format: "%.3f", fits), privacy: .public) after the drag, so the window in front fits at its minimum size")
        dragFront.removeAll()
        releaseWatches.removeAll()
        let display = drag.display, settled = dividerSettled
        DispatchQueue.main.async { settled?(layouts, proposed, display, changedLayout) }
        scheduleRefit(Set(stacks.occupiedZones.filter { $0.display == display }), delay: 120)
    }

    /// One line per look after a drag at a window that was in front during it: what it has against what it was
    /// asked, how its answers were timed, and what that look concluded.
    func logReleaseLook(_ window: Window, observed: CGRect, goal: CGRect, watch: DragSizeWatch?, now: TimeInterval,
                        outcome: String) {
        var timed = "not watched"
        if let watch {
            let timing = watch.timing(at: now)
            let slowest = timing.slowest.map { String(format: ", slowest %.0f ms", $0 * 1000) } ?? ""
            timed = "\(timing.count) answers timed\(slowest), waits \(String(format: "%.1f", watch.wait(at: now))) s"
        }
        let since = Int((now - releasedAt) * 1000)
        log.notice("Divider: \(since, privacy: .public) ms after the release, pid \(window.pid, privacy: .public)'s window is \(Int(observed.width), privacy: .public)x\(Int(observed.height), privacy: .public), asked \(Int(goal.width), privacy: .public)x\(Int(goal.height), privacy: .public) (\(timed, privacy: .public)): \(outcome, privacy: .public)")
    }

    /// Something else places the window now: what a drag left to check about it is over. Returns whether there was anything left.
    @discardableResult
    func endDragChecks(of id: WindowID) -> Bool {
        dragFront.remove(id)
        dragFitRetries[id] = nil
        releaseWatches[id] = nil
        sizedSinceDrag[id] = nil
        return dragCatchUp.remove(id) != nil
    }

    /// The user is about to send this window somewhere else. It comes back to the frame its zone has for it now, also when it is
    /// still on its way there. One that is larger than that may be at its smallest size, and comes back to where a window of its
    /// size belongs.
    func rememberPlace(of id: WindowID) {
        let isLeft = endDragChecks(of: id)
        guard let window = windows[id], let member = stacks.member(id), !member.isResized,
              let zone = stacks.zone(of: id), let place = zonePlace(zone),
              isLeft || following[key(window)] != nil || mayStillLeave(member.frame.size, window)
        else { return }
        var back = fittedFrame(for: id, zone: stackFrame(zone, zoneFrame: place.frame, for: id), within: place.frame, on: place.display)
        if !isLeft, following[key(window)]?.isUnderWay != true {
            // There already, give or take its app's size steps.
            if following[key(window)] == nil, member.frame.approximates(back) { return }
            if member.frame.width > back.width + 2 || member.frame.height > back.height + 2 {
                back = StackFrames.keptSizeFrame(size: member.frame.size, target: back, zone: place.frame, on: place.display)
            }
        }
        stacks.updateFrame(of: id, in: zone, to: back)
    }

    /// A divider drag ended: every member it touched is fitted and checked (`refitStacks`), and the size watch
    /// starts over for the next drag.
    func fitDragCatchUp(delay: Int = 120) {
        let steps = dragStepRequests.withLock { $0 }
        queue.async {
            // The check of the windows in front goes on from what the drag saw; the next drag starts its watch
            // over. What each window's answers took is kept. Once per drag: called again with no step since (the
            // overlay settling twice), the watches taken at the release stay.
            let now = ProcessInfo.processInfo.systemUptime
            if steps != self.releasedSteps {
                self.logDragPace()
                self.releasedSteps = steps
                self.releasedAt = now
                self.releaseWatches = self.dragWatches.filter { self.dragFront.contains($0.key) }
                for (id, var watch) in self.dragWatches {
                    watch.restart(size: watch.size, at: now)
                    self.dragWatches[id] = watch
                }
                self.dragMinimums.removeAll()
                // The windows behind go to their exact place next, not first to where the drag wanted them last.
                for id in self.dragCatchUp.subtracting(self.dragFront) {
                    guard let window = self.windows[id], self.appWork.has(self.key(window)),
                          let zone = self.stacks.zone(of: id), let place = self.zonePlace(zone) else { continue }
                    let goal = self.fittedFrame(for: id, zone: self.stackFrame(zone, zoneFrame: place.frame), within: place.frame, on: place.display)
                    self.resize(window, to: goal, in: place.display.usableBounds, behind: true)
                }
            }
            let zones = Set(self.dragCatchUp.compactMap { self.stacks.zone(of: $0) })
            if !zones.isEmpty { self.scheduleRefit(zones, delay: delay) }
        }
    }
}

/// What a tab's right-click menu can offer for one window: each split side, with the reason when it
/// can't be done, and merging the window's zone with the zone beside it.
struct SplitAvailability: Sendable {
    /// Why a side can't be split at all (the zone is too small, the app is left alone): the item is disabled.
    var problems: [ZoneSplitSide: String] = [:]
    /// A window known (from the last 30 s) not to go as small as its half: the split still happens, and that
    /// window keeps its own size, as on a first split before its limit was known. The menu says so.
    var notes: [ZoneSplitSide: String] = [:]
    var canMerge = false
}

// Splitting a window out of its stack (right-click on a tab, Split Right / Split Below). The layout
// change itself is the app's (`MultiswayApp.splitStackWindow`); this checks what is possible and moves
// the windows once the new layout is in effect.
extension WindowController {
    func splitAvailability(_ id: WindowID, in zone: ZoneID, layout: DisplayLayouts, displays: [WindowDisplay],
                           completion: @escaping @MainActor @Sendable (SplitAvailability) -> Void) {
        queue.async {
            var result = SplitAvailability()
            defer {
                let answer = result
                DispatchQueue.main.async { completion(answer) }
            }
            func refuse(_ reason: String) {
                for side in ZoneSplitSide.allCases where result.problems[side] == nil { result.problems[side] = reason }
            }
            guard let display = displays.first(where: { $0.id == zone.display }), let window = self.windows[id],
                  self.stacks.zone(of: id) == zone else {
                refuse("That window is no longer in this stack.")
                return
            }
            let current = layout.layout(for: zone.display)
            guard !zone.isScreen else {
                refuse("Not available for a maximized window.")
                return
            }
            guard zone.keys.count == 1, let key = zone.keys.first else {
                refuse("Not available for a window across several zones.")
                return
            }
            result.canMerge = current.root.pairSplit(of: key) != nil
            let name = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? "This app"
            if AppExceptions.excludes(pid: window.pid, .snapping) {
                refuse("\(name) is set to be left alone.")
                return
            }
            let members = self.stacks.members(in: zone)
            // Learned minimum sizes can be out of date (the window has been made smaller since): check
            // them against the windows as they are now, each time the menu opens.
            for member in members { self.refreshLimit(member.id) }
            for side in ZoneSplitSide.allCases {
                switch current.splitting(key, side: side, newKey: "new", splitID: "split", in: display.usableBounds) {
                case .failure(let problem):
                    result.problems[side] = problem.reason
                case .success(let split):
                    guard let kept = split.frame(for: key, in: display.usableBounds),
                          let added = split.frame(for: "new", in: display.usableBounds) else { continue }
                    // Learned minimum sizes: the window that moves, and the windows that stay.
                    let keptFrame = StackFrames.windowFrame(zone: kept, style: self.stackStyle, members: members.count - 1)
                    if let limit = self.limit(for: id)?.minimum, side.blocks(minimum: limit, in: added) {
                        result.notes[side] = "\(name) may keep a larger size than its half."
                    } else if let other = members.first(where: { member in
                        guard member.id != id, let minimum = self.limit(for: member.id)?.minimum else { return false }
                        return side.blocks(minimum: minimum, in: keptFrame)
                    }), let pid = self.windows[other.id]?.pid {
                        let other = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "Another window"
                        result.notes[side] = "\(other) may keep a larger size than half the zone."
                    }
                }
            }
        }
    }

    /// After the app has split `zone` (the window's zone keeps its key, `newZone` is the new half):
    /// moves the window into the new half, then re-places everything for the new layout (the windows
    /// that stay shrink into their half). One pass.
    func splitOut(_ id: WindowID, from zone: ZoneID, into newZone: ZoneID, layout: DisplayLayouts,
                  displays: [WindowDisplay]) {
        let revision = displayState.withLock {
            $0.inputRevision += 1
            return $0.revision
        }
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            self.report(nil)
            guard self.displaysAreCurrent, self.displaysAreReady, self.permissionAvailable() else { return }
            if let window = self.windows[id], self.stacks.zone(of: id) == zone,
               let display = displays.first(where: { $0.id == newZone.display }),
               let region = layout.layout(for: display.id).region(newZone, in: display.usableBounds),
               case .frame(let original) = self.frame(of: window) {
                self.snap(window, from: original, to: region, display: display,
                          restoreSize: self.stacks.member(id)?.restoreSize ?? original.size, motionRevision: nil)
            }
            guard self.displaysAreCurrent else { return }
            self.reflow(layout, displays: displays)
            self.retryRecovery(layout, displays: displays, revision: revision)
            // Bring the window that was split off forward in its new half.
            if let window = self.windows[id], self.stacks.zone(of: id) == newZone {
                self.focusGeneration += 1
                self.focus(window, id: id, in: newZone, generation: self.focusGeneration)
            }
            self.verifyPlacement(in: [zone, newZone], revision: revision, report: "Split")
        }
    }

    /// When a window is dropped on a zone, other windows already filling that zone (or the space below its
    /// strip, give or take an app's size steps) that Multisway doesn't know of join the stack, behind the
    /// dropped window. A window left there by an earlier split, or one that lost its stack, so forms a stack
    /// again at once. A window that only sits in the zone's corner is left alone.
    func adoptLooseWindows(in region: SnapRegion, keeping selected: WindowID) {
        let own = ProcessInfo.processInfo.processIdentifier
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { $0.layer == 0 && $0.pid != own }
        let deadline = DispatchTime.now() + .milliseconds(250)
        var adopted: [WindowID] = []
        #if DEBUG
        // The Debug command runner adopts only windows of the apps it was given, never the user's own.
        let testApps = Set(["MultiswayDebugPID", "MultiswayDebugPID2", "MultiswayDebugPID3"]
            .map { pid_t(LaunchArguments.current.integer(forKey: $0)) }.filter { $0 > 0 })
        #endif
        for server in onScreen.prefix(40) where StackFrames.fills(server.frame, zone: region.frame) {
            guard DispatchTime.now() < deadline, adopted.count < 6 else { break }
            #if DEBUG
            if !testApps.isEmpty, !testApps.contains(server.pid) { continue }
            #endif
            // Already known: a managed window of that app at that frame.
            if windows.contains(where: { id, window in
                window.pid == server.pid && stacks.member(id)?.frame.matchesWindowFrame(server.frame, tolerance: 4) == true
            }) { continue }
            guard !AppExceptions.excludes(pid: server.pid, .autoJoin),
                  let (found, frame) = windowForDrag(server: (server.pid, server.frame), deadline: deadline),
                  id(for: found) == nil, let window = standardWindow(found.element, pid: server.pid) else { continue }
            let id = WindowID()
            windows[id] = window
            observe(window)
            stacks.place(id, in: region.id, frame: frame, restoreSize: frame.size)
            adopted.append(id)
            trace("drop: adopted pid \(server.pid) at \(frame) into the stack")
        }
        guard !adopted.isEmpty else { return }
        stacks.arrange(region.id, order: adopted, selected: selected)
    }

    /// After a split or merge, looks at the windows of `zones` again a moment later and once more after
    /// that: slow apps finish resizing late, and some apps size their windows in steps. A window that
    /// isn't where it should be is placed once more; one that settled at its zone's corner at a size of
    /// its own is recorded there, so it stays in its stack instead of counting as moved away.
    func verifyPlacement(in zones: [ZoneID], revision: Int, delays: [Int] = [300, 1000], report: String? = nil) {
        guard let delay = delays.first else { return }
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            // In the layout of now: another one may have been chosen since.
            guard self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }), let layout = self.settledLayouts,
                  self.permissionAvailable(), self.dragTarget == nil, self.nativeDrag == nil else { return }
            self.commandDisplayRevision = revision
            var changed = false
            for zone in zones {
                guard let display = self.settledDisplays.first(where: { $0.id == zone.display }),
                      let region = layout.layout(for: zone.display).region(zone, in: display.usableBounds) else { continue }
                let target = self.stackFrame(zone, zoneFrame: region.frame)
                for member in self.stacks.members(in: zone) {
                    guard let window = self.windows[member.id], !self.pendingRecovery.contains(member.id) else { continue }
                    let goal = self.fittedFrame(for: member.id, zone: target, within: region.frame, on: display)
                    guard !self.isOnItsWay(member.id, to: goal), let actual = self.readFrame(of: window, timeout: 0.5) else { continue }
                    var settled = actual
                    let tolerance = Self.stepTolerance
                    if !actual.matchesWindowFrame(goal), !StackFrames.isPlaced(actual, zone: region.frame)
                        || abs(actual.minX - goal.minX) > 2 || abs(actual.minY - goal.minY) > 2
                        || abs(actual.width - goal.width) > tolerance || abs(actual.height - goal.height) > tolerance {
                        self.trace("verify: pid \(window.pid) at \(actual) instead of \(goal), placing again")
                        let fitted = self.fitFromInside(window, from: actual, at: goal, usable: display.usableBounds)
                        settled = fitted.flatMap { $0.approximates(goal) ? $0 : nil }
                            ?? self.place(window, from: fitted ?? actual, at: goal)
                            ?? self.readFrame(of: window, timeout: 0.5) ?? actual
                    }
                    if !settled.matchesWindowFrame(member.frame), StackFrames.isPlaced(settled, zone: region.frame) {
                        self.stacks.updateFrame(of: member.id, in: zone, to: settled)
                        self.stacks.reconcile(member.id, observedFrame: settled)
                        changed = true
                    }
                    // The last look: a window that still isn't at its frame is reported once, with what it has.
                    if let report, delays.count == 1, !settled.approximates(goal) {
                        self.log.notice("\(report, privacy: .public): pid \(window.pid, privacy: .public)'s window in \(zone.keys.joined(separator: "+"), privacy: .public) is at \(Self.text(settled), privacy: .public), asked \(Self.text(goal), privacy: .public)")
                    }
                }
            }
            if changed { self.notifyStackChanged() }
            self.verifyPlacement(in: zones, revision: revision, delays: Array(delays.dropFirst()), report: report)
        }
    }
}

// Combining zones (right-click on a divider, or Merge on a tab): the app changes the layout, then this
// joins the stacks of the combined zones into the zone that keeps its key and places every window there.
extension WindowController {
    /// - Parameters:
    ///   - keys: the combined zones in layout order; the first is the zone that remains.
    func combineZones(_ keys: [String], on display: String, layout: DisplayLayouts, displays: [WindowDisplay]) {
        let revision = displayState.withLock {
            $0.inputRevision += 1
            return $0.revision
        }
        queue.async { self.combineStacks(keys, on: display, layout: layout, displays: displays, revision: revision, waited: 0) }
    }

    /// How long the windows of a merge wait for a drag or resize under way to end (checked every 60 ms).
    static let combineWait = 3.0

    /// The window side of `combineZones`, once no drag or resize is under way: the layout has already
    /// changed, so the windows always follow it unless the displays change meanwhile. Every reason they
    /// don't is logged.
    private func combineStacks(_ keys: [String], on display: String, layout: DisplayLayouts, displays: [WindowDisplay],
                               revision: Int, waited: Double) {
        guard let kept = keys.first else { return }
        let refused = [!displaysAreReady ? "the displays are settling" : nil,
                       !displayState.withLock({ $0.revision == revision }) ? "the displays changed" : nil,
                       !permissionAvailable() ? "no permission" : nil].compactMap { $0 }
        guard refused.isEmpty else {
            log.notice("Combine: windows of \(keys.joined(separator: "+"), privacy: .public) not placed: \(refused.joined(separator: ", "), privacy: .public)")
            return
        }
        let busy = [dragTarget != nil ? "a title-bar drag" : nil,
                    nativeDrag != nil ? "a window moved by its title bar" : nil,
                    edgeResize != nil ? "a window edge dragged" : nil,
                    pointerResize != nil ? "a resize from anywhere" : nil].compactMap { $0 }
        if !busy.isEmpty {
            guard waited < Self.combineWait else {
                log.notice("Combine: windows of \(keys.joined(separator: "+"), privacy: .public) not placed: \(busy.joined(separator: ", "), privacy: .public) still under way after \(Int(waited), privacy: .public) s")
                return
            }
            queue.asyncAfter(deadline: .now() + .milliseconds(60)) {
                self.combineStacks(keys, on: display, layout: layout, displays: displays, revision: revision, waited: waited + 0.06)
            }
            return
        }
        if waited > 0 {
            log.notice("Combine: waited \(Int(waited * 1000), privacy: .public) ms for a drag or resize to end before placing the windows")
        }
        commandDisplayRevision = revision
        focusGeneration += 1
        let target = ZoneID(display: display, key: kept)
        let rank = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1, $0) })
        // Every stack inside the combined area, by the first zone it covers (single zones before spans).
        let sources = stacks.occupiedZones.filter { zone in
            zone.display == display && zone.keys.allSatisfy { rank[$0] != nil }
        }.sorted { lhs, rhs in
            let left = lhs.keys.compactMap { rank[$0] }.min() ?? 0, right = rhs.keys.compactMap { rank[$0] }.min() ?? 0
            return left != right ? left < right : lhs.keys.count < rhs.keys.count
        }
        // The window in front on screen stays the selected one.
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { $0.layer == 0 }
        let members = sources.flatMap { stacks.members(in: $0) }, marked = sources.compactMap(stacks.selectedWindow)
        let front = onScreen.lazy.compactMap { server -> WindowID? in
            // Two windows of one app at the same place look alike here. Then it is the marked one.
            let alike = members.filter { self.windows[$0.id]?.pid == server.pid && $0.frame.matchesWindowFrame(server.frame, tolerance: 4) }.map(\.id)
            return alike.first(where: marked.contains) ?? alike.first
        }.first
        stacks.combine(sources, into: target, selecting: front)
        let rejoined = rejoinDraggedOut(into: target, keys: keys, layout: layout, displays: displays)
        log.notice("Combine: \(sources.count, privacy: .public) stack(s), \(members.count, privacy: .public) window(s) into \(kept, privacy: .public)\(rejoined > 0 ? "; \(rejoined) window(s) dragged out of these zones rejoined" : "", privacy: .public)")
        reflow(layout, displays: displays)
        notifyStackChanged()
        retryRecovery(layout, displays: displays, revision: revision)
        verifyPlacement(in: [target], revision: revision, report: "Combine")
    }

    /// Remembers a window the user dragged out of `zone`, for a merge of that zone (`rejoinDraggedOut`).
    func rememberDraggedOut(_ window: Window, from zone: ZoneID) {
        let now = ProcessInfo.processInfo.systemUptime
        draggedOut.removeAll { $0.window.matches(window) || now - $0.at > StackFrames.rejoinLimit }
        draggedOut.append((window, zone, now))
        if draggedOut.count > 16 { draggedOut.removeFirst() }
    }

    /// Windows dragged out of one of the zones `keys` (now combined into `target`) that still lie mostly inside
    /// the merged zone join its stack behind its selection, so the reflow that follows gives them its frame:
    /// a window dragged from a split-off half back into the other half is in that zone once the halves merge.
    /// Returns how many joined.
    func rejoinDraggedOut(into target: ZoneID, keys: [String], layout: DisplayLayouts, displays: [WindowDisplay]) -> Int {
        guard let display = displays.first(where: { $0.id == target.display }),
              let merged = layout.layout(for: display.id).region(target, in: display.usableBounds)?.frame else { return 0 }
        let now = ProcessInfo.processInfo.systemUptime
        let selected = stacks.selectedWindow(in: target)
        var joined = 0
        for entry in draggedOut where entry.zone.display == target.display && id(for: entry.window) == nil {
            let frame = readFrame(of: entry.window, timeout: 0.25)
            trace("rejoin: pid \(entry.window.pid) left \(entry.zone.keys) \(Int(now - entry.at)) s ago, now at \(String(describing: frame))")
            guard let frame,
                  StackFrames.rejoinsMerge(left: entry.zone.keys, merged: keys, frame: frame, mergedFrame: merged,
                                           age: now - entry.at),
                  !AppExceptions.excludes(pid: entry.window.pid, .snapping) else { continue }
            let id = WindowID()
            windows[id] = entry.window
            observe(entry.window)
            restoreFrames[id] = frame
            stacks.place(id, in: target, frame: frame, restoreSize: frame.size)
            log.notice("Combine: pid \(entry.window.pid, privacy: .public)'s window, dragged out of \(entry.zone.keys.joined(separator: "+"), privacy: .public) \(Int(now - entry.at), privacy: .public) s ago and still in the merged zone, rejoined it")
            joined += 1
        }
        draggedOut.removeAll { entry in windows.values.contains { $0.matches(entry.window) } }
        if let selected { stacks.select(selected, in: target) }
        return joined
    }
}

// Keeping stacks covered. Activating an app (a click, ⌘-Tab, the Dock, or Multisway's own switching,
// which activates the app too) can bring all of its windows forward, including one hidden in a stack
// behind another app's selected window. This raises the selected window back over it with AXRaise, which
// doesn't activate its app, then raises the activated app's focused window again so it stays in front
// with focus.
//
// A few passes per activation (`coverPasses`): an app brings its other windows forward a few hundredths of a
// second after it comes forward, later when it is busy or launching. A pass that finds the stack busy (a
// drag, a resize, the screen lock) is skipped, not retried, with one exception: a press on a title bar, which
// is how most clicks on a window begin. The passes skipped for it are made up for the moment the button goes
// up (`coverAfterPress`), so the repair never depends on how long the press lasted. Newer focus input cancels
// the rest. When nothing of the app's could cover another app's window (`StackCover.atRisk`), a pass reads
// nothing and asks nothing. A pass that changed something is logged; the others only at debug level.
extension WindowController {
    /// When each pass runs, in milliseconds after the activation: close together at first, when an app's
    /// other windows usually come forward, then further apart for one that is slow.
    static let coverPasses = [0, 40, 90, 150, 250, 450, 900]

    /// The stacks as `StackCover` reads them.
    func coverStacks() -> [StackCover.Stack] {
        stacks.occupiedZones.map { zone in
            StackCover.Stack(selected: stacks.selectedWindow(in: zone), members: stacks.members(in: zone).compactMap { member in
                windows[member.id].map { StackCover.Member(id: member.id, pid: $0.pid, frame: member.frame, isResized: member.isResized) }
            })
        }
    }

    /// Whether a window of app `pid` coming forward could cover another app's selected window, or the
    /// visibility check has just moved a selection to one of its windows (which a pass may have to undo).
    func coverAtRisk(_ pid: pid_t) -> Bool {
        exposureAdoptions.values.contains { $0.pid == pid } || StackCover.atRisk(coverStacks(), activated: pid)
    }

    /// A title-bar press or drag on a window of app `pid` ended. That app came forward when the press began,
    /// maybe with another of its windows over another stack's selection, and the passes for that were
    /// skipped while the button was down (or ran out, during a long drag): they start over now.
    func coverAfterPress(_ pid: pid_t) {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, coverAtRisk(pid) else { return }
        keepStacksCoveredOnQueue(activated: pid)
    }

    func keepStacksCovered(activated pid: pid_t) {
        let revision = displayState.withLock { $0.revision }
        queue.async { self.keepStacksCoveredOnQueue(activated: pid, revision: revision) }
    }

    func keepStacksCoveredOnQueue(activated pid: pid_t, revision: Int? = nil) {
        coverGeneration += 1
        // From now on the visibility check mustn't adopt a window of this app that came forward with it.
        let now = ProcessInfo.processInfo.systemUptime
        coverGuard = (pid, coverGuard?.pid == pid ? coverGuard?.focused : nil, now + 1.2)
        let revision = revision ?? displayState.withLock { $0.revision }
        coverPass(pid, revision: revision, generation: coverGeneration, focus: focusGeneration, pass: 0)
    }

    private func coverPass(_ pid: pid_t, revision: Int, generation: Int, focus: Int, pass: Int) {
        let now = ProcessInfo.processInfo.systemUptime
        guard generation == coverGeneration, focus == focusGeneration else {
            log.debug("Cover pass \(pass + 1, privacy: .public) for pid \(pid, privacy: .public): stopped, newer input")
            return
        }
        defer {
            if pass + 1 < Self.coverPasses.count {
                let delay = Self.coverPasses[pass + 1] - Self.coverPasses[pass]
                queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
                    self.coverPass(pid, revision: revision, generation: generation, focus: focus, pass: pass + 1)
                }
            }
        }
        // Nothing of this app's is behind another app's selected window: nothing to look for (yet: a window
        // that joins a stack meanwhile is seen by the next pass).
        guard coverAtRisk(pid) else {
            if pass == 0 { log.debug("Cover: no window of pid \(pid, privacy: .public) is behind another app's selected window; nothing to keep covered") }
            return
        }
        let busy: String? = if screenLocked { "screen locked" }
            else if !displaysAreReady || !displayState.withLock({ $0.revision == revision }) { "displays changing" }
            else if dragTarget != nil { "window drag" }
            else if let press = nativeDrag, press.token != nativeDragReleased { "title bar press or drag (made up for when the button goes up)" }
            else if edgeResize != nil || pointerResize != nil { "resize" }
            else if now - lastLinkedResize <= 0.3 { "linked resize" }
            else if pid == ProcessInfo.processInfo.processIdentifier { "Multisway itself" }
            else if AppExceptions.excludes(pid: pid, .snapping) { "app left alone" }
            else if !permissionAvailable() { "no permission" }
            else { nil }
        if let busy {
            log.debug("Cover pass \(pass + 1, privacy: .public) for pid \(pid, privacy: .public): skipped, \(busy, privacy: .public)")
            return
        }
        // The app's focused window, or, while its focus is only passing over another of its windows on the
        // way to the one switched to or clicked, that one (`FocusIntent`): the stack the passing focus is in
        // is not left alone as "holding the focused window".
        let reported = focusedWindow(pid: pid).flatMap { id(for: $0) }
        let intent = focusIntent(for: pid, at: now)
        let focused = FocusIntent.coverFocus(intent, pid: pid, reported: reported,
                                             frame: reported.flatMap { self.stacks.member($0)?.frame }, at: now)
        coverGuard = (pid, focused, max(coverGuard?.until ?? 0, now + 0.6))

        // A selection the visibility check moved to one of this app's windows just before the activation
        // was handled followed the window coming forward; put the one before it back.
        var restored: [String] = []
        for (zone, adoption) in exposureAdoptions {
            if let previous = StackCover.selectionToRestore(adoption, current: stacks.selectedWindow(in: zone), activated: pid,
                                                            focused: focused, now: now),
               stacks.zone(of: previous) == zone {
                stacks.mark(previous, in: zone)
                restored.append(zone.keys.joined(separator: "+"))
                exposureAdoptions[zone] = nil
            } else if now - adoption.at > 2 {
                exposureAdoptions[zone] = nil
            }
        }

        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { $0.layer == 0 }.map { (pid: $0.pid, frame: $0.frame) }
        let stacks = coverStacks()
        let raise = StackCover.selectionsToRaise(stacks, onScreen: onScreen, activated: pid, focused: focused)
        var results: [String] = []
        var sent = 0
        for id in raise {
            guard let window = windows[id], !AppExceptions.excludes(pid: window.pid, .snapping) else { continue }
            // A busy app (Finder with many windows) can take longer than a tenth of a second to answer;
            // a timeout still delivers the raise, so it counts.
            _ = AXUIElementSetMessagingTimeout(window.element, 0.25)
            let result = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
            results.append("pid \(window.pid) " + (result == .success ? "ok" : "error \(result.rawValue)"))
            if result == .success || result == .cannotComplete { sent += 1 }
        }
        if sent > 0 {
            // The window the user chose stays on top, and keeps the focus: the one being switched to, or else
            // the app's focused window as it is now (the raises above took time). Never a stacked window that
            // isn't its stack's selection: the focus is only passing over it, and raising it would cover its
            // stack again.
            let top = intent?.switchTarget(pid: pid, at: now).flatMap { windows[$0] } ?? focusedWindow(pid: pid).flatMap { window -> Window? in
                guard let id = id(for: window), let zone = self.stacks.zone(of: id) else { return window }
                return self.stacks.selectedWindow(in: zone) == id ? window : nil
            }
            if let top { _ = AXUIElementPerformAction(top.element, kAXRaiseAction as CFString) }
        }
        if sent > 0 || !restored.isEmpty { publishSelections() }
        let order = onScreen.prefix(12).map { "\($0.pid)@\(Int($0.frame.minX)),\(Int($0.frame.minY))" }.joined(separator: " ")
        let reasons = stacks.map { StackCover.reason($0, onScreen: onScreen, activated: pid, focused: focused) }.joined(separator: "; ")
        let focus = (focused == nil ? "untracked" : "in a stack")
            + (focused != reported ? " (the one \(intent?.source == .click ? "clicked" : "switched to"); the app's focus is passing over another)" : "")
        // A pass that changed something is kept in the log; one that found nothing to do is not.
        log.log(level: sent > 0 || !restored.isEmpty ? .default : .debug, "Cover pass \(pass + 1, privacy: .public) for pid \(pid, privacy: .public), focused window \(focus, privacy: .public)\(restored.isEmpty ? "" : ", put back the selection in " + restored.joined(separator: ", "), privacy: .public): \(reasons, privacy: .public) | raised \(results.isEmpty ? "none" : results.joined(separator: ", "), privacy: .public) | front to back \(order, privacy: .public)")
    }
}
