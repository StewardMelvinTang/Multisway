import AppKit
@preconcurrency import ApplicationServices
import os

// Keyboard window commands that work by position rather than zone number: move to the neighbouring
// zone (joining its stack, or crossing to the next display at an edge), maximize and return, restore
// the size a window had before it was snapped, and send a window into a chosen stack.
extension WindowController {
    func move(_ focused: Window?, toward direction: MoveDirection, layout: DisplayLayouts,
              displays: [WindowDisplay], motionRevision: Int) {
        guard let focused, case .frame(let original) = frame(of: focused),
              let display = display(for: original, in: displays) else {
            report("Focus a standard window on the desktop before moving it.")
            return
        }
        guard allowsSnapping(focused.pid) else { return }
        let existing = id(for: focused)
        // A window in a whole-screen stack moves like a loose one: to the farthest zone that way.
        let currentZone = existing.flatMap { stacks.zone(of: $0) }.flatMap { zone -> ZoneID? in
            displays.contains { $0.id == zone.display } && !zone.isScreen ? zone : nil
        }
        let target: (zone: ZoneID, display: WindowDisplay)?
        if let currentZone, let here = displays.first(where: { $0.id == currentZone.display }) {
            let selected = layout.layout(for: here.id)
            if let key = selected.neighbor(of: currentZone, toward: direction, in: here.usableBounds) {
                target = (ZoneID(display: here.id, key: key), here)
            } else if let next = WindowDisplay.neighbor(of: here, toward: direction, among: displays) {
                let along = Self.fraction(of: original, along: direction, in: here.usableBounds)
                let key = layout.layout(for: next.id).entryZone(movingToward: direction, along: along, in: next.usableBounds)
                target = (ZoneID(display: next.id, key: key), next)
            } else {
                target = nil
            }
        } else {
            // A loose window goes to the zone furthest in that direction, level with its centre.
            let selected = layout.layout(for: display.id)
            let centre = CGPoint(x: original.midX, y: original.midY)
            target = selected.farthestZone(toward: direction, through: centre, in: display.usableBounds)
                .map { (ZoneID(display: display.id, key: $0), display) }
        }
        guard let target, let region = layout.layout(for: target.display.id).region(target.zone, in: target.display.usableBounds)
        else {
            report("There’s no zone \(Self.phrase(direction)) this one.")
            return
        }
        snap(focused, from: original, to: region, display: target.display,
             restoreSize: existing.flatMap { stacks.member($0)?.restoreSize } ?? original.size, motionRevision: motionRevision)
    }

    func send(_ focused: Window?, to zone: ZoneID, layout: DisplayLayouts, displays: [WindowDisplay], motionRevision: Int) {
        guard let focused, case .frame(let original) = frame(of: focused),
              let display = displays.first(where: { $0.id == zone.display }),
              let region = layout.layout(for: display.id).region(zone, in: display.usableBounds) else {
            report("Focus a standard window before sending it to a stack.")
            return
        }
        guard allowsSnapping(focused.pid) else { return }
        snap(focused, from: original, to: region, display: display, restoreSize: original.size, motionRevision: nil)
    }

    /// A tab dragged out of its stack and dropped on another zone: the same move as Send to Stack, for
    /// that window rather than the focused one. The window becomes the selection of the stack it joins and
    /// is focused; if it was its old stack's selection, the window behind it takes its place (`memberBehind`).
    func sendStackWindow(_ id: WindowID, to zone: ZoneID, layout: DisplayLayouts, displays: [WindowDisplay]) {
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        let started = DispatchTime.now()
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            self.report(nil)
            guard self.displaysAreCurrent, self.displaysAreReady else { return }
            guard self.permissionAvailable() else {
                self.report("Enable Accessibility in Settings to control windows.")
                return
            }
            guard let window = self.windows[id], let source = self.stacks.zone(of: id), source != zone else {
                self.report("That window is no longer in this stack.")
                return
            }
            let behind = self.memberBehind(id, in: source)
            self.send(window, to: zone, layout: layout, displays: displays, motionRevision: motionRevision)
            guard self.displaysAreCurrent, self.stacks.zone(of: id) == zone else { return }
            if let behind { self.stacks.select(behind, in: source) }
            self.log.notice("Tab drag: window moved to \(zone.keys.joined(separator: "+"), privacy: .public) from \(source.keys.joined(separator: "+"), privacy: .public)")
            self.notifyStackChanged()
            self.focus(window, id: id, in: zone, generation: self.focusGeneration, started: started)
        }
    }

    /// A tab dragged out of its stack and dropped close to a line between zones (`TabLift`): the window
    /// leaves its stack and every zone, the same way Restore takes it out (`leaveStack`), at its own size
    /// centred where it was dropped (`point`, Quartz coordinates), and is focused. If it was its stack's
    /// selection, the window behind it takes its place, as when a tab is dropped on another zone.
    func releaseStackWindow(_ id: WindowID, at point: CGPoint, displays: [WindowDisplay]) {
        let revision = displayState.withLock {
            $0.inputRevision += 1
            return $0.revision
        }
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            self.report(nil)
            guard self.displaysAreCurrent, self.displaysAreReady else { return }
            guard self.permissionAvailable() else {
                self.report("Enable Accessibility in Settings to control windows.")
                return
            }
            guard let window = self.windows[id], let member = self.stacks.member(id), let source = self.stacks.zone(of: id),
                  case .frame(let current) = self.frame(of: window),
                  let display = displays.first(where: { $0.usableBounds.contains(point) })
            else {
                self.report("That window is no longer in this stack.")
                return
            }
            let behind = self.memberBehind(id, in: source)
            let free = TabLiftGesture.freeFrame(size: self.restoreFrames[id]?.size ?? member.restoreSize,
                                                at: point, in: display.usableBounds)
            self.leaveStack(window, id: id, from: current, to: free, on: display,
                            reason: "dragged by its tab to a line between zones: a window of its own")
            if let behind { self.stacks.select(behind, in: source) }
            self.log.notice("Tab drag: window freed from \(source.keys.joined(separator: "+"), privacy: .public) at \(Self.text(free), privacy: .public)")
            self.notifyStackChanged()
            self.focusFreed(window, id: id)
        }
    }

    /// The window seen in `zone` once `id`, its selection, is dragged away: the one right behind it on screen, not
    /// simply the next tab. So the highlight goes to that tab at once instead of to a wrong one first. Nil when `id`
    /// isn't the selection (the highlight then stays) or no other window is left. Read before the window leaves.
    func memberBehind(_ id: WindowID, in zone: ZoneID) -> WindowID? {
        guard stacks.selectedWindow(in: zone) == id, let whole = coverStacks().first(where: { $0.selected == id }) else { return nil }
        // Minimized and hidden members have no tab for now.
        let stack = StackCover.Stack(selected: id, members: whole.members.filter { $0.id == id || !pendingRecovery.contains($0.id) })
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { $0.layer == 0 }.map { (pid: $0.pid, frame: $0.frame) }
        let next = stacks.candidate(in: zone, from: id, direction: .next, skipping: pendingRecovery.union([id]))
        return StackCover.memberBehind(id, in: stack, onScreen: onScreen, next: next) { pid in
            guard let front = mainWindow(pid: pid) else { return nil }
            return stack.members.first { windows[$0.id]?.matches(front) == true }?.id
        }
    }

    /// Takes a stacked window out of its stack and every zone and places it at `frame` (moved, if need be,
    /// so its title bar can be reached).
    func leaveStack(_ window: Window, id: WindowID, from current: CGRect, to frame: CGRect, on display: WindowDisplay?,
                    reason: String) {
        var frame = frame
        if let display, !display.hasReachableTitleBar(frame) {
            frame = display.reachableFrame(size: frame.size, near: frame.origin)
        }
        remove(id, reason: reason)
        _ = place(window, from: current, at: frame, rollback: false)
    }

    /// Brings a window that has just left its stack forward with the focus, in the order a switch uses
    /// (`focus`): in front and main before its app comes forward, so the app doesn't show the window it used
    /// last on the way. Until the app reports it focused (one look, 90 ms later), focus passing over the app's
    /// stacked windows is the switch under way (`FocusIntent`), not the user's choice.
    func focusFreed(_ window: Window, id: WindowID) {
        let generation = focusGeneration
        switchIntent = FocusIntent(pid: window.pid, window: id, source: .switching, at: ProcessInfo.processInfo.systemUptime,
                                   generation: generation)
        pendingSiblingFocus = nil
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != window.pid {
            _ = AXUIElementSetMessagingTimeout(window.element, 0.25)
            let raised = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
            if raised == .success || raised == .cannotComplete {
                _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
            }
            if raised == .success { awaitMain(window) }
            AppActivation.bringForward(window.pid)
        }
        _ = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementSetAttributeValue(window.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        queue.asyncAfter(deadline: .now() + .milliseconds(90)) {
            guard generation == self.focusGeneration else { self.endSwitch(to: id, generation: generation); return }
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid,
               let focused = self.attribute(self.application(window.pid), kAXFocusedWindowAttribute, as: AXUIElement.self),
               CFEqual(focused, window.element) {
                self.switchIntent?.confirm(at: ProcessInfo.processInfo.systemUptime)
            } else {
                self.log.notice("Tab drag: pid \(window.pid, privacy: .public) hasn't focused the freed window yet; its focus is taken at its word from here")
                self.endSwitch(to: id, generation: generation)
            }
        }
    }

    /// Fills the display's usable area; run again to return. A snapped window returns to its zone and
    /// is left out of stack switching while maximized. A loose window returns to where it was.
    /// `fromTitleBar`: a green-button click or title-bar double-click Multisway took over. A window that already fills
    /// the screen with nothing to return to then gets a frame of its own (`MaximizedStacks.leaveFrame`), since the
    /// click itself never reached the app.
    func toggleMaximize(_ focused: Window?, displays: [WindowDisplay], layout: DisplayLayouts? = nil, fromTitleBar: Bool = false) {
        guard let focused, case .frame(let current) = frame(of: focused),
              let display = display(for: current, in: displays) else {
            report("Focus a standard window before maximizing it.")
            return
        }
        // Where it is now, before it is maximized: where un-maximizing it brings it back.
        recordNormal(focused, frame: current)
        // Stack maximized windows: the window joins (or leaves) its display's whole-screen stack. Not for an app
        // left alone, which is maximized as before.
        if stacksMaximized, let layout = layout ?? settledLayouts, !AppExceptions.excludes(pid: focused.pid, .snapping) {
            toggleMaximizeStacked(focused, current: current, display: display, layout: layout)
            return
        }
        let full = display.usableBounds
        let member = id(for: focused).flatMap { stacks.member($0) }
        if current.matchesWindowFrame(full) {
            if let member, !member.frame.matchesWindowFrame(full) {
                _ = place(focused, from: current, at: member.frame, rollback: false)
                if let id = id(for: focused) { _ = reconcile(id) }
                notifyStackChanged()
            } else if let index = maximizeReturns.lastIndex(where: { $0.window.matches(focused) }) {
                let back = maximizeReturns.remove(at: index).frame
                _ = place(focused, from: current, at: back, rollback: false)
            } else if fromTitleBar, member == nil {
                _ = place(focused, from: current, at: takeReturnFrame(for: focused, id: nil, usable: full), rollback: false)
            } else {
                report("This window already fills the screen.")
            }
            return
        }
        if member == nil {
            maximizeReturns.removeAll { $0.window.matches(focused) }
            maximizeReturns.append((focused, current))
            if maximizeReturns.count > 24 { maximizeReturns.removeFirst() }
        }
        if place(focused, from: current, at: full, rollback: false) == nil {
            report("The app didn’t let this window fill the screen.")
        }
        if let id = id(for: focused) { _ = reconcile(id) }
        notifyStackChanged()
    }

    /// Takes a window out of its stack and gives it back the frame it had before it was first snapped
    /// (or, if that isn't known, its earlier size around its current centre).
    func restore(_ focused: Window?, displays: [WindowDisplay]) {
        guard let focused, case .frame(let current) = frame(of: focused) else {
            report("Focus a standard window before restoring it.")
            return
        }
        if let id = id(for: focused), let member = stacks.member(id) {
            let display = display(for: current, in: displays)
            let back = restoreFrames[id] ?? CGRect(x: current.midX - member.restoreSize.width / 2,
                                                   y: current.midY - member.restoreSize.height / 2,
                                                   width: member.restoreSize.width, height: member.restoreSize.height)
            leaveStack(focused, id: id, from: current, to: back, on: display, reason: "restored to its own size (Restore)")
            return
        }
        if let index = maximizeReturns.lastIndex(where: { $0.window.matches(focused) }) {
            let back = maximizeReturns.remove(at: index).frame
            _ = place(focused, from: current, at: back, rollback: false)
            return
        }
        report("This window isn’t in a zone, so there’s nothing to restore.")
    }

    // MARK: Helpers

    /// False, with a status message, for an app the user told Multisway to leave alone.
    func allowsSnapping(_ pid: pid_t) -> Bool {
        guard AppExceptions.excludes(pid: pid, .snapping) else { return true }
        let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "This app"
        report("\(name) is set to be left alone. Change this in Settings → Snapping & Movement.")
        return false
    }

    static func fraction(of frame: CGRect, along direction: MoveDirection, in bounds: CGRect) -> CGFloat {
        direction.horizontal
            ? (frame.midY - bounds.minY) / max(bounds.height, 1)
            : (frame.midX - bounds.minX) / max(bounds.width, 1)
    }

    static func phrase(_ direction: MoveDirection) -> String {
        switch direction {
        case .left: "to the left of"
        case .right: "to the right of"
        case .up: "above"
        case .down: "below"
        }
    }
}
