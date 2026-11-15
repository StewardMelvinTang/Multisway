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
            let belowStrip = StackFrames.windowFrame(zone: zoneFrame, style: .tabBar, members: 2)
            for member in stacks.members(in: zone) {
                guard displaysAreCurrent else { return }
                guard !member.isResized, !pendingRecovery.contains(member.id), let window = windows[member.id],
                      !member.frame.matchesWindowFrame(target),
                      // Only windows still where Multisway put them. One that keeps its own size stays.
                      member.frame.matchesWindowFrame(zoneFrame) || member.frame.matchesWindowFrame(belowStrip),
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
