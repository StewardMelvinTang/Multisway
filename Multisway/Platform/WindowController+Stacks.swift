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
        let choices = members.enumerated().compactMap { index, member -> StackChoice? in
            guard reconcile(member.id) != nil, let window = windows[member.id] else { return nil }
            let title = attribute(window.element, kAXTitleAttribute, as: String.self)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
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
    func pickerSnapshot(pid: pid_t?, menuToken: UUID?, layout: DisplayLayouts, displays: [WindowDisplay],
                        completion: @escaping @MainActor @Sendable (StackSnapshot?) -> Void) {
        queue.async {
            var snapshot: StackSnapshot?
            if self.displaysAreReady, self.permissionAvailable() {
                let focused: Window?
                if let menuToken {
                    focused = self.menuTarget?.token == menuToken ? self.menuTarget?.window : nil
                } else {
                    focused = self.focusedWindow(pid: pid)
                }
                if let (zone, focusedID) = self.stackZone(for: focused, displays: displays) {
                    snapshot = self.stackSnapshot(in: zone, focusedID: focusedID, layout: layout, displays: displays)
                }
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
                       displays: [WindowDisplay], origin: pid_t?, started: DispatchTime) {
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
        guard let candidate = stacks.candidate(in: zone, from: focusedID, direction: direction,
                                               skipping: unavailable),
              let window = windows[candidate] else {
            report("There’s no available window in this stack.")
            return
        }
        if candidate == focusedID && NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid {
            stacks.select(candidate, in: zone)
            return
        }
        focus(window, id: candidate, in: zone, generation: focusGeneration, origin: origin, attempt: 0,
              started: started)
    }

    func focus(_ window: Window, id: WindowID, in zone: ZoneID, generation: Int,
                       origin: pid_t?, attempt: Int, started: DispatchTime? = nil) {
        guard generation == focusGeneration, displaysAreCurrent,
              stacks.zone(of: id) == zone else { return }
        guard permissionAvailable() else {
            report("Enable Accessibility in Settings to control windows.")
            return
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // After the first request, a different foreground app means the user moved on.
        if attempt > 0 && frontPID != window.pid && frontPID != origin { return }

        let app = application(window.pid)
        if frontPID == window.pid,
           let actual = attribute(app, kAXFocusedWindowAttribute, as: AXUIElement.self),
           CFEqual(actual, window.element) {
            stacks.select(id, in: zone)
            pendingFocus = nil
            if let started {
                let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000
                log.info("Cycle command to confirmed focus: \(milliseconds, privacy: .public) ms")
            }
            announceSwitch(to: window, id: id, in: zone)
            notifyStackChanged()
            return
        }
        guard attempt < 3 else {
            report("The app didn’t focus the selected window.")
            // Put the mark back on whichever window is focused.
            pendingFocus = nil
            if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
               let focused = focusedWindow(pid: pid), selectFocusedWindow(focused) {
                publishSelections()
            }
            return
        }

        if attempt == 0, stacks.selectedWindow(in: zone) != id {
            // Mark the new tab now; the app takes a moment to bring the window forward.
            stacks.select(id, in: zone)
            pendingFocus = (zone, ProcessInfo.processInfo.systemUptime + 0.6)
            publishSelections()
        }
        if frontPID != window.pid, attempt == 0 {
            // Set the intended main window before activation to avoid briefly raising a sibling.
            _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
            _ = NSRunningApplication(processIdentifier: window.pid)?.activate(options: [])
        }
        _ = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementSetAttributeValue(window.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        queue.asyncAfter(deadline: .now() + .milliseconds(90)) {
            self.focus(window, id: id, in: zone, generation: generation, origin: origin, attempt: attempt + 1,
                       started: started)
        }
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
    /// The frame a member of `zone` takes, for the current style and the zone's member count.
    func stackFrame(_ zone: ZoneID, zoneFrame: CGRect, members: Int? = nil) -> CGRect {
        StackFrames.windowFrame(zone: zoneFrame, style: stackStyle,
                                members: members ?? stacks.members(in: zone).count)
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
        for zone in stacks.occupiedZones { counts[zone] = stacks.members(in: zone).count }
        let changed = counts.filter { stackCounts[$0.key] != $0.value }.map(\.key)
        stackCounts = counts
        guard stackStyle == .tabBar, !changed.isEmpty else { return }
        scheduleRefit(Set(changed))
    }

    func scheduleRefit(_ zones: Set<ZoneID>, delay: Int = 40, waits: Int = 0) {
        refitZones.formUnion(zones)
        guard !refitScheduled, !refitZones.isEmpty else { return }
        refitScheduled = true
        let revision = displayState.withLock { $0.revision }
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            self.refitScheduled = false
            guard self.displayState.withLock({ $0.revision == revision }) else {
                // Display recovery re-places every window for the new geometry anyway.
                self.refitZones.removeAll()
                return
            }
            // Leave windows alone while the user is dragging or resizing one; try again shortly after.
            if self.dragTarget != nil || self.nativeDrag != nil || self.edgeResize != nil || self.pointerResize != nil {
                if waits < 40 { self.scheduleRefit([], delay: 150, waits: waits + 1) } else { self.refitZones.removeAll() }
                return
            }
            self.commandDisplayRevision = revision
            self.refitStacks()
        }
    }

    #if DEBUG
    /// For the Debug command runner: moves an app's focused window to `frame` (puts a window back after a test).
    func debugSetFrame(pid: pid_t, frame target: CGRect, from: CGRect? = nil,
                       completion: @escaping @MainActor @Sendable (CGRect?) -> Void) {
        queue.async {
            var result: CGRect?
            let window = from.flatMap { self.windowForDrag(server: (pid, $0), deadline: .now() + .milliseconds(400))?.0 }
                ?? self.focusedWindow(pid: pid) ?? self.mainWindow(pid: pid)
            if let window, let current = self.readFrame(of: window) {
                self.commandDisplayRevision = self.displayState.withLock { $0.revision }
                result = self.place(window, from: current, at: target, rollback: false) ?? self.readFrame(of: window)
            }
            let placed = result
            DispatchQueue.main.async { completion(placed) }
        }
    }

    /// For the Debug command runner: readiness, each stack's members and whether it counts as uncovered.
    func debugMembership(completion: @escaping @MainActor @Sendable ([String]) -> Void) {
        queue.async {
            var lines = ["ready=\(self.displaysAreReady ? "y" : "n") pending=\(self.pendingRecovery.count)"]
            let exposed = self.settledLayouts.map { self.exposedStackZones(layout: $0, displays: self.settledDisplays) } ?? []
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
                    lines.append("FRAME zone=\(zone.keys.joined(separator: "+")) n=\(members.count) pid=\(window?.pid ?? 0)"
                                 + " style=\(self.stackStyle.rawValue) stored=\(text(member.frame)) actual=\(text(actual))"
                                 + (selected == member.id ? " selected" : ""))
                }
            }
            if lines.isEmpty { lines = ["FRAME none"] }
            let result = lines
            DispatchQueue.main.async { completion(result) }
        }
    }
    #endif

    func refitStacks() {
        let zones = refitZones
        refitZones.removeAll()
        guard displaysAreReady, displaysAreCurrent, permissionAvailable(), let layout = settledLayouts else { return }
        var changed = false
        for zone in zones {
            guard let display = settledDisplays.first(where: { $0.id == zone.display }),
                  let zoneFrame = layout.layout(for: display.id).region(zone, in: display.usableBounds)?.frame else { continue }
            let target = stackFrame(zone, zoneFrame: zoneFrame)
            for member in stacks.members(in: zone) {
                guard displaysAreCurrent else { return }
                let atCorner = abs(member.frame.minX - target.minX) <= 2 && abs(member.frame.minY - target.minY) <= 2
                guard !member.isResized, !pendingRecovery.contains(member.id), let window = windows[member.id],
                      !atCorner,
                      // Only windows still where Multisway put them: filling the zone, or at its corner at a
                      // size of their own (an app with a minimum size, or one that sizes in steps).
                      StackFrames.isPlaced(member.frame, zone: zoneFrame),
                      case .frame(let observed) = frame(of: window), observed.matchesWindowFrame(member.frame)
                else { continue }
                let goal = fittedFrame(for: member.id, zone: target, within: zoneFrame, on: display)
                if let placed = place(window, from: observed, at: goal, rollback: false) {
                    stacks.updateFrame(of: member.id, in: zone, to: placed)
                } else if let current = readFrame(of: window) {
                    // The app would not take that height. Keep what it allows, and do not ask again.
                    learnLimit(member.id, requested: goal.size, actual: current.size)
                    stacks.updateFrame(of: member.id, in: zone, to: current)
                }
                changed = true
            }
        }
        if changed { notifyStackChanged() }
    }
}

/// What a tab's right-click menu can offer for one window: each split side, with the reason when it
/// can't be done, and merging the window's zone with the zone beside it.
struct SplitAvailability: Sendable {
    var problems: [ZoneSplitSide: String] = [:]
    var merge: String?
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
            guard zone.keys.count == 1, let key = zone.keys.first else {
                refuse("Not available for a window across several zones.")
                return
            }
            result.merge = current.mergePartner(of: key)?.direction
            let name = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? "This app"
            if AppExclusions.excludes(pid: window.pid, .snapping) {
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
                    if let limit = self.limit(for: id)?.minimum,
                       limit.width > added.width + 2 || limit.height > added.height + 2 {
                        result.problems[side] = "\(name)’s window can’t be that small."
                    } else if let other = members.first(where: { member in
                        guard member.id != id, let minimum = self.limit(for: member.id)?.minimum else { return false }
                        return minimum.width > keptFrame.width + 2 || minimum.height > keptFrame.height + 2
                    }), let pid = self.windows[other.id]?.pid {
                        let other = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "Another window"
                        result.problems[side] = "\(other) needs more room than half the zone."
                    }
                }
            }
        }
    }

    /// After the app has split `zone` (the window's zone keeps its key, `newZone` is the new half):
    /// moves the window into the new half, then re-places everything for the new layout (the windows
    /// that stay shrink into their half; other displays using the same layout follow). One pass.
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
                self.focus(window, id: id, in: newZone, generation: self.focusGeneration, origin: nil, attempt: 0)
            }
            self.verifyPlacement(in: [zone, newZone], layout: layout, revision: revision)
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
        for server in onScreen.prefix(40) where StackFrames.fills(server.frame, zone: region.frame) {
            guard DispatchTime.now() < deadline, adopted.count < 6 else { break }
            // Already known: a managed window of that app at that frame.
            if windows.contains(where: { id, window in
                window.pid == server.pid && stacks.member(id)?.frame.matchesWindowFrame(server.frame, tolerance: 4) == true
            }) { continue }
            guard !AppExclusions.excludes(pid: server.pid, .autoJoin),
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
    func verifyPlacement(in zones: [ZoneID], layout: DisplayLayouts, revision: Int, delays: [Int] = [300, 1000]) {
        guard let delay = delays.first else { return }
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            guard self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
                  self.permissionAvailable(), self.dragTarget == nil, self.nativeDrag == nil else { return }
            self.commandDisplayRevision = revision
            var changed = false
            for zone in zones {
                guard let display = self.settledDisplays.first(where: { $0.id == zone.display }),
                      let region = layout.layout(for: zone.display).region(zone, in: display.usableBounds) else { continue }
                let target = self.stackFrame(zone, zoneFrame: region.frame)
                for member in self.stacks.members(in: zone) {
                    guard let window = self.windows[member.id], !self.pendingRecovery.contains(member.id),
                          let actual = self.readFrame(of: window, timeout: 0.5) else { continue }
                    let goal = self.fittedFrame(for: member.id, zone: target, within: region.frame, on: display)
                    var settled = actual
                    let tolerance = Self.stepTolerance
                    if !actual.matchesWindowFrame(goal), !StackFrames.isPlaced(actual, zone: region.frame)
                        || abs(actual.minX - goal.minX) > 2 || abs(actual.minY - goal.minY) > 2
                        || abs(actual.width - goal.width) > tolerance || abs(actual.height - goal.height) > tolerance {
                        self.trace("verify: pid \(window.pid) at \(actual) instead of \(goal), placing again")
                        settled = self.place(window, from: actual, at: goal, rollback: false)
                            ?? self.readFrame(of: window, timeout: 0.5) ?? actual
                    }
                    if !settled.matchesWindowFrame(member.frame), StackFrames.isPlaced(settled, zone: region.frame) {
                        self.stacks.updateFrame(of: member.id, in: zone, to: settled)
                        self.stacks.reconcile(member.id, observedFrame: settled)
                        changed = true
                    }
                }
            }
            if changed { self.notifyStackChanged() }
            self.verifyPlacement(in: zones, layout: layout, revision: revision, delays: Array(delays.dropFirst()))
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
        queue.async {
            guard let kept = keys.first, self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
                  self.permissionAvailable(), self.dragTarget == nil, self.nativeDrag == nil, self.edgeResize == nil,
                  self.pointerResize == nil else { return }
            self.commandDisplayRevision = revision
            self.focusGeneration += 1
            let target = ZoneID(display: display, key: kept)
            let rank = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1, $0) })
            // Every stack inside the combined area, by the first zone it covers (single zones before spans).
            let sources = self.stacks.occupiedZones.filter { zone in
                zone.display == display && zone.keys.allSatisfy { rank[$0] != nil }
            }.sorted { lhs, rhs in
                let left = lhs.keys.compactMap { rank[$0] }.min() ?? 0, right = rhs.keys.compactMap { rank[$0] }.min() ?? 0
                return left != right ? left < right : lhs.keys.count < rhs.keys.count
            }
            // The window in front on screen stays the selected one.
            let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { $0.layer == 0 }
            let members = sources.flatMap { self.stacks.members(in: $0) }
            let front = onScreen.lazy.compactMap { server in
                members.first { self.windows[$0.id]?.pid == server.pid && $0.frame.matchesWindowFrame(server.frame, tolerance: 4) }
            }.first?.id
            self.stacks.combine(sources, into: target, selecting: front)
            self.trace("combine: \(sources.count) stack(s), \(members.count) window(s) into \(kept)")
            self.reflow(layout, displays: displays)
            self.notifyStackChanged()
            self.retryRecovery(layout, displays: displays, revision: revision)
            self.verifyPlacement(in: [target], layout: layout, revision: revision)
        }
    }
}
