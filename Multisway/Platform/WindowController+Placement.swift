import AppKit
@preconcurrency import ApplicationServices
import os

// Snapping, linked zone resizing and reflowing stacks into the current layouts.
extension WindowController {
    func snap(_ focused: Window?, toSlot slot: Int, layout: DisplayLayouts,
                      displays: [WindowDisplay], motionRevision: Int) {
        guard let focused, case .frame(let original) = frame(of: focused),
              let display = display(for: original, in: displays) else {
            report("Focus a standard window on the desktop before snapping.")
            return
        }
        let selected = layout.layout(for: display.id)
        let zones = selected.zones
        guard zones.indices.contains(slot) else {
            report("That zone isn’t in this display’s layout.")
            return
        }
        let id = ZoneID(display: display.id, key: zones[slot].id)
        guard let region = selected.region(id, in: display.usableBounds) else { return }
        snap(focused, from: original, to: region, display: display,
             restoreSize: original.size, motionRevision: motionRevision)
    }

    func snap(_ focused: Window, from original: CGRect, to region: SnapRegion,
                      display: WindowDisplay, restoreSize: CGSize, motionRevision: Int?, interactive: Bool = false) {
        // With Stack maximized windows on, a span over every zone is the display's whole-screen stack.
        let region = stackRegion(for: region)
        guard region.id.display == display.id, !region.frame.isEmpty else { return }
        guard allowsSnapping(focused.pid) else { return }
        let existingID = id(for: focused)
        let slide = display.hasReachableTitleBar(original) ? motionRevision : nil
        // The zone's shown members once this window is in it decide whether it sits below a tab bar: members
        // that are minimized or whose app is hidden show no tab, so with only those it fills the zone.
        let others = shownMembers(in: region.id).filter { $0.id != existingID }.count
        let zoneFrame = stackFrame(region.id, zoneFrame: region.frame, members: others + 1)
        // One known not to get as small goes straight to where a window of its size belongs.
        let target = existingID.map { fittedFrame(for: $0, zone: zoneFrame, within: region.frame, on: display) } ?? zoneFrame
        let placed = place(focused, from: original, at: target, motionRevision: slide, interactive: interactive)
        guard displaysAreCurrent else { return }
        if placed == nil, !canMove(focused) {
            if let existingID { _ = reconcile(existingID) }
            report("The window couldn’t be moved into the selected area.")
            return
        }

        let id = existingID ?? WindowID()
        if existingID == nil {
            windows[id] = focused
            observe(focused)
            // Remember where it was, for Restore (⌃⌥⌫ by default).
            restoreFrames[id] = original
        }
        stacks.place(id, in: region.id, frame: placed ?? readFrame(of: focused, timeout: 0.1) ?? target, restoreSize: restoreSize)
        pendingRecovery.remove(id)
        adoptLooseWindows(in: region, keeping: id)
        if placed == nil {
            // Its app is slow, or keeps a size of its own (usually a smallest size larger than the zone). Either way it is in
            // its zone now, and the rest is seen when it has come to rest.
            follow(id, to: target, room: zoneFrame, from: original.size, in: region.id, zoneFrame: region.frame, on: display,
                   note: "This window can’t match the zone’s size, so it kept its own size.")
        }
        notifyStackChanged()
    }

    /// False when the window's app says it can't be moved.
    func canMove(_ window: Window) -> Bool {
        var settable = DarwinBoolean(true)
        let answer = AXUIElementIsAttributeSettable(window.element, kAXPositionAttribute as CFString, &settable)
        return answer != .success || settable.boolValue
    }

    /// What a divider drag step achieved: the layouts now in effect (nil when nothing changed) and the
    /// divider's fraction, which is short of the request when a window would not go further.
    struct LinkedResizeOutcome: Sendable {
        let layouts: DisplayLayouts?
        let changed: WindowLayout?
        let fraction: Double?
    }

    enum LinkedResize {
        case applied
        /// A window turned out to be at its minimum size; nothing was changed in this step, and the divider
        /// goes as far as that limit allows instead.
        case refused
        /// The displays changed meanwhile: nothing changed, and the line isn't held, so the next sample tries again.
        case failed
    }

    /// Moves one divider towards `requested`, resizing every window in the zones it borders.
    func resizeDivider(display: String, divider: String, to requested: Double, from previous: DisplayLayouts,
                       displays: [WindowDisplay],
                       completion: @escaping @MainActor @Sendable (LinkedResizeOutcome) -> Void) {
        let revision = displayState.withLock { $0.revision }
        dragStepRequests.withLock { $0 += 1 }
        queue.async {
            self.lastDividerDrag = (display, divider)
            let current = self.dividerFraction(display: display, divider: divider, in: previous, displays: displays)
            var outcome = LinkedResizeOutcome(layouts: nil, changed: nil, fraction: current)
            // Never ask a window for a size it has just refused: that only shoves it and pulls it back.
            var fraction = self.feasibleFraction(requested, display: display, divider: divider,
                                                 from: previous, displays: displays)
            for _ in 0..<2 {
                guard let (proposed, changed) = previous.resizing(display: display, divider: divider, fraction: fraction)
                else { break }
                let result = self.applyLinkedResize(from: previous, to: proposed, displays: displays, revision: revision)
                if result == .applied {
                    outcome = LinkedResizeOutcome(layouts: proposed, changed: changed, fraction: fraction)
                    break
                }
                // Nothing changed (the displays changed meanwhile): no fraction, so the line isn't held there.
                if result == .failed { outcome = LinkedResizeOutcome(layouts: nil, changed: nil, fraction: nil) }
                guard result == .refused else { break }
                // The limit is known now. Go as far as it allows, in the same step.
                fraction = self.feasibleFraction(requested, display: display, divider: divider,
                                                 from: previous, displays: displays)
            }
            let result = outcome
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// One step of a divider drag (the grip, or a window's own edge with `nativeSource`). It never waits for a
    /// window: the window in front of each zone is asked for its new frame and the step goes on, so the line
    /// and the windows keep up with the pointer however slow an app is (an Electron or Chromium window may
    /// take half a second). Hidden members that would stick out of a shrinking zone are asked too. Every member
    /// is fitted, and checked, once when the drag ends (`dragCatchUp`, `refitStacks`). A window that stays at
    /// one size while asked for less, for longer than that window takes to answer (`DragSizeWatch`), is at its
    /// minimum: that is learned, and the divider goes back to where the window fits.
    func applyLinkedResize(from previous: DisplayLayouts, to layout: DisplayLayouts,
                           displays: [WindowDisplay], revision: Int, nativeSource: WindowID? = nil) -> LinkedResize {
        commandDisplayRevision = revision
        func failed(_ why: String) -> LinkedResize {
            log.notice("Divider: step not applied: \(why, privacy: .public)")
            return .failed
        }
        guard displaysAreCurrent, displaysAreReady, permissionAvailable() else { return failed("displays not ready or no permission") }
        if settledLayouts != previous || settledDisplays != displays {
            reflow(previous, displays: displays)
        }
        guard displaysAreCurrent else { return failed("displays changed while the windows were put back to the previous layout") }
        focusGeneration += 1
        defer { lastLinkedResize = ProcessInfo.processInfo.systemUptime }
        typealias Change = (zone: ZoneID, id: WindowID, window: Window, original: CGRect, target: CGRect, room: CGRect)
        var shrinking: [Change] = []
        var growing: [Change] = []
        var hiddenShrinks: [Change] = []
        var asked: [(zone: ZoneID, id: WindowID, frame: CGRect)] = []
        var deferred: Set<WindowID> = []
        var nativeFrame: (zone: ZoneID, id: WindowID, frame: CGRect)?
        let now = ProcessInfo.processInfo.systemUptime
        for display in displays {
            let old = previous.layout(for: display.id)
            let new = layout.layout(for: display.id)
            guard old != new else { continue }
            for zone in stacks.occupiedZones where zone.display == display.id {
                guard let region = new.region(zone, in: display.usableBounds),
                      region.frame != old.region(zone, in: display.usableBounds)?.frame else { continue }
                // The window in front: the selected one when it shows and is in rotation, else the first that does.
                let shown = shownMembers(in: zone).filter { !$0.isResized && !pendingRecovery.contains($0.id) }
                let shownID = stacks.selectedWindow(in: zone).flatMap { id in shown.contains { $0.id == id } ? id : nil }
                    ?? shown.first?.id
                for member in stacks.members(in: zone) {
                    guard displaysAreCurrent else { return failed("displays changed while reading the windows") }
                    guard let window = windows[member.id] else { continue }
                    if member.id == nativeSource {
                        nativeFrame = (zone, member.id, stackFrame(zone, zoneFrame: region.frame))
                        continue
                    }
                    if member.isResized || pendingRecovery.contains(member.id) {
                        deferred.insert(member.id)
                        continue
                    }
                    // A window that keeps its own size is asked for that size, not for the zone's.
                    let target = fittedFrame(for: member.id, zone: stackFrame(zone, zoneFrame: region.frame),
                                             within: region.frame, on: display)
                    dragCatchUp.insert(member.id)
                    dragFitRetries[member.id] = nil
                    following[key(window)] = nil
                    if member.id != shownID {
                        if target.width < member.frame.width - 0.5 || target.height < member.frame.height - 0.5, !isBusy(window) {
                            hiddenShrinks.append((zone, member.id, window, member.frame, target, display.usableBounds))
                        }
                        continue
                    }
                    // Where it is now, read briefly; a slow app is taken to be where it was last asked to be.
                    let read = readFrame(of: window, timeout: 0.03)
                    let current = read ?? member.frame
                    // Seen below a minimum learned earlier (a stall taken for one, or the app relaxed it): lowered.
                    if let read { lowerMinimum(member.id, toAtMost: read.size) }
                    var watch = dragWatches[member.id] ?? DragSizeWatch(size: current.size, at: now)
                    let wait = watch.wait(at: now)
                    if let minimum = watch.observe(current.size, asked: target.size, at: now) {
                        watch.restart(size: current.size, at: now)
                        dragWatches[member.id] = watch
                        learnMinimum(member.id, minimum)
                        log.notice("Divider: pid \(window.pid, privacy: .public)'s window stayed at \(Int(current.width), privacy: .public)x\(Int(current.height), privacy: .public) while asked for less for \(String(format: "%.1f", wait), privacy: .public) s\(wait < DragSizeWatch.confirm ? " (it answers within \(Int(wait / DragSizeWatch.margin * 1000)) ms)" : "", privacy: .public): taken as its minimum, the divider goes back to where it fits")
                        return .refused
                    }
                    dragWatches[member.id] = watch
                    dragFront.insert(member.id)
                    asked.append((zone, member.id, target))
                    // Still busy with the last step: this one is left out.
                    if read == nil, isUnanswered(window) { continue }
                    if current.matchesWindowFrame(target, tolerance: 0.5) { continue }
                    let change: Change = (zone, member.id, window, current, target, display.usableBounds)
                    if target.width < current.width - 0.5 || target.height < current.height - 0.5 {
                        shrinking.append(change)
                    } else {
                        growing.append(change)
                    }
                }
            }
        }

        // Order matters for what the eye sees. Windows that grow go first, and each window is written so
        // that it overlaps a neighbour for a moment instead of pulling away from it: a shrinking window is
        // moved before it is resized, and a growing one is resized before it is moved. Shrinking first, or
        // resizing a shrinking window before moving it, opens a strip of desktop on every step.
        // One exception: macOS will not let a window grow past the edge of the screen, so a growing
        // window that has no room to grow in place is moved first. Hidden members come last.
        let writes = growing + shrinking + hiddenShrinks
        for (index, change) in writes.enumerated() {
            guard displaysAreCurrent, permissionAvailable() else { return failed("displays changed or permission lost while writing") }
            let grows = index < growing.count
            // Nobody sees a hidden one: the others don't wait for it.
            if index >= growing.count + shrinking.count { _ = AXUIElementSetMessagingTimeout(change.window.element, 0.02) }
            let moves = abs(change.original.minX - change.target.minX) > 0.5 || abs(change.original.minY - change.target.minY) > 0.5
            let resizes = abs(change.original.width - change.target.width) > 0.5 || abs(change.original.height - change.target.height) > 0.5
            let grownInPlace = CGRect(origin: change.original.origin, size: change.target.size)
            // Moved first at its old size, a shrinking window whose top or left edge goes towards the
            // screen's edge would reach past it, which macOS doesn't allow. Such a window is resized in place first.
            let movedFirst = CGRect(origin: change.target.origin, size: change.original.size)
            let room = change.room.insetBy(dx: -1, dy: -1)
            if grows ? room.contains(grownInPlace) : !room.contains(movedFirst) {
                if resizes { _ = setSize(change.target.size, of: change.window) }
                if moves { _ = setPosition(change.target.origin, of: change.window) }
            } else {
                if moves { _ = setPosition(change.target.origin, of: change.window) }
                if resizes { _ = setSize(change.target.size, of: change.window) }
            }
        }

        // A display notification may arrive on another thread. Publish the accepted layout
        // and its member frames together before display recovery can observe this sample.
        guard displayState.withLock({ [asked, deferred, nativeFrame] state in
            guard state.revision == revision && state.ready else { return false }
            // The frames asked for, not yet seen: the frame each was placed at (Part 38's measure) stays.
            for result in asked { stacks.updateFrame(of: result.id, in: result.zone, to: result.frame, keepingPlaced: true) }
            if let nativeFrame { stacks.updateFrame(of: nativeFrame.id, in: nativeFrame.zone, to: nativeFrame.frame) }
            pendingRecovery.formUnion(deferred)
            settledLayouts = layout
            return true
        }) else { return failed("displays changed before the step was published") }
        report(nil)
        notifyStackChanged()
        return .applied
    }

    /// - Parameters:
    ///   - request: which layout this is, by number, when the user has just chosen it (`layoutRequests`). The stacks go through each one,
    ///     so everything comes out as if it had been worked off. The windows only go where the newest one wants them.
    ///   - summary: log one line for this pass (a display recovery): the usable area used and what each window did.
    func reflow(_ layout: DisplayLayouts, displays: [WindowDisplay], all: Bool = false,
                        pendingOnly: Bool = false, pid: pid_t? = nil, request: Int? = nil, summary: Bool = false) {
        guard let primary = displays.first, displaysAreCurrent else { return }
        /// Another layout has been chosen since. It places every window.
        var isOvertaken: Bool { request.map { number in layoutRequests.withLock { $0 != number } } ?? false }
        // After an interrupted recovery, member frames and `settledDisplays` no longer agree: place them all.
        let everyWindow = all || (!pendingOnly && reflowInterrupted)
        var placedCount = 0, inPlace = 0, followed = 0, waiting = 0
        defer {
            if !displaysAreCurrent || isOvertaken {
                if !pendingOnly { reflowInterrupted = true }
                if summary {
                    log.notice("Recovery: interrupted by a newer display change after placing \(placedCount, privacy: .public) window(s); the next recovery places every window")
                }
            } else if summary {
                let usable = displays.map { Self.text($0.usableBounds) }.joined(separator: "; ")
                log.notice("Recovery: usable \(usable, privacy: .public)\(everyWindow ? " (every window)" : "", privacy: .public): placed \(placedCount, privacy: .public), already in place \(inPlace, privacy: .public), slow or at a size of their own \(followed, privacy: .public), waiting \(waiting, privacy: .public)")
            }
        }
        var changed = false
        let settled = settledLayouts ?? layout
        if !pendingOnly {
            let before = stacks
            for id in Set(stacks.occupiedZones.map(\.display)).sorted() {
                // The windows of a display that is gone go to the first one.
                let target = displays.first { $0.id == id } ?? primary
                if target.id != id { stacks.moveStack(from: .screen(id), to: .screen(target.id)) }
                stacks.change(on: id, from: settled.layout(for: id), to: layout.layout(for: target.id), of: target.id, returns: &zoneReturns)
            }
            joinScreenStacks(layout)
            let moved = windows.keys.filter { stacks.zone(of: $0) != before.zone(of: $0) }
            pendingRecovery.formUnion(moved)
            changed = !moved.isEmpty
            // From here on the stacks are those of the new layouts, also if a display change cuts this short.
            settledLayouts = layout
        }

        // Each stack's selection first: the windows that can be seen settle first.
        let placements = stacks.occupiedZones.flatMap { zone in
            stacks.members(in: zone).map { (zone, $0) }
        }.sorted { first, second in
            (stacks.selectedWindow(in: first.0) == first.1.id) && (stacks.selectedWindow(in: second.0) != second.1.id)
        }
        // Apps that didn't answer when a layout was chosen. The other windows don't wait for them twice.
        var busy: Set<pid_t> = []
        for (source, member) in placements {
            guard displaysAreCurrent, !isOvertaken else { return }
            guard let window = windows[member.id], pid == nil || window.pid == pid,
                  dragTarget?.window.matches(window) != true,
                  nativeDrag.map({ nativeDragMatches($0, id: member.id) }) != true,
                  !pendingOnly || pendingRecovery.contains(member.id),
                  let destination = displays.first(where: { $0.id == source.display }) else { continue }

            let previous = settledDisplays.first { $0.id == source.display }
            let selected = layout.layout(for: source.display)
            let layoutChanged = settled.layout(for: source.display) != selected
            let geometryChanged = previous != destination
            let reading = busy.contains(window.pid) ? .unavailable : frame(of: window, checkingParked: true)
            guard displaysAreCurrent else { return }
            let observed: CGRect?
            switch reading {
            case .frame(let frame):
                observed = frame
                unshown.remove(member.id)
            case .closed:
                // While the screen is locked, windows can read as closed; decide after the unlock.
                if pendingOnly, !screenLocked, ProcessInfo.processInfo.systemUptime >= sessionSettlingUntil,
                   let openWindows = attribute(application(window.pid), kAXWindowsAttribute, as: [AXUIElement].self),
                   !openWindows.contains(where: { CFEqual($0, window.element) }) {
                    trace("reflow: pid \(window.pid) closed and not in its app's windows → removed")
                    remove(member.id, reason: "closed")
                } else {
                    trace("reflow: pid \(window.pid) reads as closed → pending (locked=\(screenLocked))")
                    pendingRecovery.insert(member.id)
                    waiting += 1
                }
                continue
            case .unavailable where all && !member.isResized && !unshown.contains(member.id):
                // Its app is too busy to say where it is. It is asked as soon as it answers.
                observed = nil
                busy.insert(window.pid)
            case .parked, .unavailable:
                pendingRecovery.insert(member.id)
                // Minimized or its app hidden: no tab, no room for the strip. Only slow: still a tab.
                if case .parked = reading { unshown.insert(member.id) }
                waiting += 1
                continue
            }
            if member.isResized, let observed {
                let zoneFrame = layout.layout(for: source.display).region(source, in: destination.usableBounds)?.frame
                // Part of a recovery: whatever frame the window has, it never leaves its stack for its size here.
                stacks.reconcile(member.id, observedFrame: observed, zoneFrame: zoneFrame, movedByUser: false, answered: true,
                                 usable: destination.usableBounds)
                // Maximized somewhere, not on its way back to this zone: it joins the whole-screen stack it fills.
                if stacks.member(member.id)?.isResized == true, let zoneFrame,
                   moveToScreenStack(member.id, window: window, observed: observed, zone: source, zoneFrame: zoneFrame,
                                     displays: displays, layout: layout, answered: false) {
                    pendingRecovery.remove(member.id)
                    changed = true
                    continue
                }
                if stacks.member(member.id)?.isResized != false {
                    if geometryChanged || layoutChanged, stacks.member(member.id) != nil { pendingRecovery.insert(member.id) }
                    waiting += 1
                    continue
                }
                changed = true
            }
            guard everyWindow || geometryChanged || layoutChanged || pendingRecovery.contains(member.id)
                    || observed?.matchesWindowFrame(member.frame) != true else { inPlace += 1; continue }
            guard let zoneFrame = selected.region(source, in: destination.usableBounds)?.frame, !zoneFrame.isEmpty else { continue }
            // A window that keeps its own size is asked for that size, so it is not nudged on every reflow.
            let target = fittedFrame(for: member.id, zone: stackFrame(source, zoneFrame: zoneFrame, for: member.id),
                                     within: zoneFrame, on: destination)
            // One the user has just resized gets its place in the new layout all the same.
            if isOnItsWay(member.id, to: target), !(all && following[key(window)]?.resized != nil) {
                // The same place can have another name in this layout.
                following[key(window)]?.place?.zone = source
                pendingRecovery.remove(member.id)
                waiting += 1
                continue
            }
            // Placed anew: what a drag left to check about it is over.
            dragCatchUp.remove(member.id)
            // Asked once, and nobody waits for it: a window that isn't there yet is followed.
            let current = observed.flatMap { ask(window, from: $0, for: target, on: destination) }
            guard displaysAreCurrent else { return }
            if let current, !destination.hasReachableTitleBar(current) {
                pendingRecovery.insert(member.id)
                waiting += 1
                continue
            }
            let isThere = current?.matchesWindowFrame(target) == true
            // One that couldn't be asked yet is still where it was.
            if observed != nil { stacks.updateFrame(of: member.id, in: source, to: current ?? target, keepingPlaced: !isThere) }
            pendingRecovery.remove(member.id)
            changed = true
            if isThere {
                placedCount += 1
                continue
            }
            follow(member.id, to: target, from: observed?.size, wasInside: true, in: source, zoneFrame: zoneFrame, on: destination, minimumOnly: true,
                   note: "Some windows kept a larger size because they couldn’t fit their zones.")
            followed += 1
        }
        guard displaysAreCurrent else { return }
        if !pendingOnly {
            settledDisplays = displays
            reflowInterrupted = false
        }
        if changed { notifyStackChanged() }
    }
}
