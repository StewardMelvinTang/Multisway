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
        endDragChecks(of: id)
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

    /// One step of a divider drag (the grip, or a window's own edge with `nativeSource`). It waits for no window: each one gets its new
    /// frame as soon as its app is free (`resize`), so the line follows the pointer however slow an app is, and every window
    /// follows as closely as its own app can. The hidden members of a shrinking zone would stick out, so they are resized too, now and then
    /// (`StackFrames.tucked`). Every member is fitted, and checked, once when the drag ends (`dragCatchUp`, `refitStacks`). A window that stays at
    /// one size while asked for less, for longer than that window takes to answer (`DragSizeWatch`), is at its
    /// minimum: that is learned, and the divider goes back to where the window fits.
    /// - Parameter isOver: no more steps follow, so the hidden members go to their exact place at once.
    func applyLinkedResize(from previous: DisplayLayouts, to layout: DisplayLayouts, displays: [WindowDisplay], revision: Int,
                           nativeSource: WindowID? = nil, isOver: Bool = false) -> LinkedResize {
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
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastLinkedResize = now }
        dragPace.step(at: now)
        typealias Change = (zone: ZoneID, id: WindowID, window: Window, target: CGRect, room: CGRect)
        var growing: [Change] = []
        var shrinking: [Change] = []
        var hidden: [Change] = []
        var maximized: [Change] = []
        var deferred: Set<WindowID> = []
        var nativeFrame: (zone: ZoneID, id: WindowID, frame: CGRect)?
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
                    // Maximized since: it stays so, and comes back to where its zone is then.
                    if let asked = maximizedAt(window, zone: region.frame, on: display) {
                        if MaximizedStacks.fillsScreen(member.frame, usable: display.usableBounds) { continue }
                        if now - asked < Self.ownWriteGrace {
                            maximized.append((zone, member.id, window, target, display.usableBounds))
                            continue
                        }
                    }
                    dragCatchUp.insert(member.id)
                    dragFitRetries[member.id] = nil
                    following[key(window)] = nil
                    if member.id != shownID {
                        // Nobody sees it, unless it sticks out.
                        if let tucked = StackFrames.tucked(askedFrames[key(window)] ?? member.frame, into: target, least: limit(for: member.id)?.minimum ?? .zero) {
                            hidden.append((zone, member.id, window, isOver ? target : tucked, display.usableBounds))
                        }
                        continue
                    }
                    if let minimum = dragMinimums.removeValue(forKey: member.id), var watch = dragWatches[member.id] {
                        let wait = watch.wait(at: now)
                        log.notice("Divider: pid \(window.pid, privacy: .public)'s window stayed at \(Int(watch.size.width), privacy: .public)x\(Int(watch.size.height), privacy: .public) while asked for less for \(String(format: "%.1f", wait), privacy: .public) s\(wait < DragSizeWatch.confirm ? " (it answers within \(Int(wait / DragSizeWatch.margin * 1000)) ms)" : "", privacy: .public): taken as its minimum, the divider goes back to where it fits")
                        watch.restart(size: watch.size, at: now)
                        dragWatches[member.id] = watch
                        learnMinimum(member.id, minimum)
                        return .refused
                    }
                    dragFront.insert(member.id)
                    dragPace.note(member.id, pid: window.pid, isNew: false, at: now)
                    let change: Change = (zone, member.id, window, target, display.usableBounds)
                    let shrinks = target.width < member.frame.width - 0.5 || target.height < member.frame.height - 0.5
                    if shrinks { shrinking.append(change) } else { growing.append(change) }
                }
            }
        }

        // A display notification may arrive on another thread. Publish the accepted layout
        // and its member frames together before display recovery can observe this sample.
        guard displayState.withLock({ [placed = growing + shrinking + maximized, deferred, nativeFrame] state in
            guard state.revision == revision && state.ready else { return false }
            // The frames asked for, not yet seen: the frame each was placed at (Part 38's measure) stays.
            for change in placed { stacks.updateFrame(of: change.id, in: change.zone, to: change.target, keepingPlaced: true) }
            if let nativeFrame { stacks.updateFrame(of: nativeFrame.id, in: nativeFrame.zone, to: nativeFrame.frame) }
            pendingRecovery.formUnion(deferred)
            settledLayouts = layout
            return true
        }) else { return failed("displays changed before the step was published") }
        // Windows that grow go first, so that windows of one app overlap for a moment instead of leaving a strip of desktop between them.
        for change in growing + shrinking {
            resize(change.window, to: change.target, in: change.room) { size, _, time in
                self.noteDragSize(change.id, size, asked: change.target.size, at: time)
            }
        }
        for change in hidden { resize(change.window, to: change.target, in: isOver ? change.room : nil, behind: true) }
        report(nil)
        notifyStackChanged()
        return .applied
    }

    /// Gives a window the frame it should have by now, while the user drags a line, an edge or the window itself. Nobody waits for it: it
    /// gets there as soon as its app is free, and what was wanted of it before that is left out (`AppWork`).
    /// - Parameters:
    ///   - room: the usable area of its display. Nil for a window nobody sees now: it may reach past the edge for a while.
    ///   - behind: another window of its stack lies in front of it.
    ///   - mayGoUp: see `sendFrame`.
    ///   - seen: called on the window queue, with the size it had until it got this one, whether its app was too busy to say so for a
    ///     while, and when that was.
    func resize(_ window: Window, to target: CGRect, in room: CGRect?, behind: Bool = false, mayGoUp: Bool = false,
                seen: (@Sendable (_ size: CGSize, _ wasSilent: Bool, _ time: TimeInterval) -> Void)? = nil) {
        let revision = commandDisplayRevision
        // Whoever places a window takes over from what it was asked before.
        following[key(window)] = nil
        askedFrames[key(window)] = target
        appWork.want(of: key(window), behind: behind) { frame, wasSilent, isWanted in
            if seen != nil || wasSilent {
                let now = ProcessInfo.processInfo.systemUptime
                self.queue.async {
                    // How long it kept its size while its app was busy with something else says nothing.
                    if wasSilent, let id = self.id(for: window) {
                        self.dragWatches[id]?.restart(size: frame.size, at: now)
                        self.releaseWatches[id]?.restart(size: frame.size, at: now)
                    }
                    seen?(frame.size, wasSilent, now)
                }
            }
            return self.sendFrame(target, to: window, from: frame, in: room, mayGoUp: mayGoUp) {
                isWanted() && self.displayState.withLock { $0.revision == revision } && self.permissionAvailable()
            }
        }
    }

    /// Asks a window that is at `frame` for `target`, as long as `mayGoOn`. False when it can't go all the way before it has its new size.
    ///
    /// The order matters for what the eye sees: a window overlaps its neighbour for a moment instead of pulling away from it. One that
    /// shrinks is moved before it is resized, one that grows is resized before it is moved. Unless it would reach past the edge of the usable
    /// area (`room`) meanwhile: macOS lets no window grow there, and one that shrinks gets its new size first.
    /// - Parameters:
    ///   - mayGoUp: one that reaches past the lower edge already goes up to get its new height. Otherwise it stays: it may just be higher than
    ///     its zone, and nobody knows yet.
    ///   - patience: how long its app has to say what it made of the new size.
    func sendFrame(_ target: CGRect, to window: Window, from frame: CGRect, in room: CGRect?, mayGoUp: Bool = false, patience: Float = 0.25,
                   while mayGoOn: () -> Bool) -> Bool {
        var origin = frame.origin
        func isAt(_ place: CGPoint) -> Bool { abs(origin.x - place.x) <= 0.5 && abs(origin.y - place.y) <= 0.5 }
        func move(to place: CGPoint) {
            guard !isAt(place), mayGoOn() else { return }
            _ = sendPosition(place, to: window)
            origin = place
        }
        func size() {
            // Also when it has the size: another one asked for just before may still be on its way, and would come after this.
            guard abs(frame.width - target.width) > 0.5 || abs(frame.height - target.height) > 0.5 || mayStillLeave(target.size, window),
                  mayGoOn() else { return }
            _ = sendSize(target.size, to: window)
        }
        /// Browser windows take no smaller height while they reach past the lower edge. So one that would, with the height it has, goes down
        /// as far as it fits, and the rest of the way with its new size.
        func place(whileAt frame: CGRect) -> CGPoint {
            guard let room else { return target.origin }
            let below = CGRect(x: -100_000, y: room.minY, width: 200_000, height: room.height)
            guard let inside = StackFrames.stagingOrigin(observed: frame, target: target, usable: below) else { return target.origin }
            return CGPoint(x: inside.x, y: mayGoUp ? inside.y : max(inside.y, min(frame.minY, target.minY)))
        }
        let first = place(whileAt: frame)
        if first != target.origin {
            move(to: first)
            size()
            if mayGoOn(), case .frame(let now) = Self.frame(of: window.element, timeout: patience) { move(to: place(whileAt: now)) }
            return isAt(target.origin)
        }
        let grows = target.width >= frame.width - 0.5 && target.height >= frame.height - 0.5
        let isSizedFirst = room.map { room in
            let room = room.insetBy(dx: -1, dy: -1)
            return grows ? room.contains(CGRect(origin: frame.origin, size: target.size))
                         : !room.contains(CGRect(origin: target.origin, size: frame.size))
        } ?? true
        if isSizedFirst { size() }
        move(to: target.origin)
        if !isSizedFirst { size() }
        return true
    }

    /// A window in front of its zone had `size` when it got `asked`, during a drag. Whether that means it is at its minimum is up to the next
    /// step, or to the check when the drag ends.
    private func noteDragSize(_ id: WindowID, _ size: CGSize, asked: CGSize, at time: TimeInterval) {
        guard let window = windows[id] else { return }
        let isNew = asked != dragWatches[id]?.lastAsked && (abs(size.width - asked.width) > 0.5 || abs(size.height - asked.height) > 0.5)
        dragPace.note(id, pid: window.pid, isNew: isNew, at: time)
        // Seen below a minimum learned earlier (a stall taken for one, or the app relaxed it): lowered.
        lowerMinimum(id, toAtMost: size)
        var watch = dragWatches[id] ?? DragSizeWatch(size: size, at: time)
        let minimum = watch.observe(size, asked: asked, at: time)
        dragWatches[id] = watch
        // Once the line is let go, that is up to the check.
        dragMinimums[id] = dragStepRequests.withLock { $0 } == releasedSteps ? nil : minimum
    }

    /// - Parameters:
    ///   - request: which layout this is, by number, when the user has just chosen it (`layoutRequests`). The stacks go through each one,
    ///     so everything comes out as if it had been worked off. The windows only go where the newest one wants them.
    ///   - summary: log one line for this pass (a display recovery): the usable area used and what each window did.
    func reflow(_ layout: DisplayLayouts, displays: [WindowDisplay], all: Bool = false,
                        pendingOnly: Bool = false, pid: pid_t? = nil, request: LayoutRequest? = nil, summary: Bool = false) {
        guard let primary = displays.first, displaysAreCurrent else { return }
        /// Another layout has been chosen since. It places every window.
        var isOvertaken: Bool { request.map { request in layoutRequests.withLock { $0 != request.number } } ?? false }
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
        let fronts = Set(stacks.occupiedZones.compactMap(stacks.selectedWindow))
        let placements = stacks.occupiedZones.flatMap { zone in
            stacks.members(in: zone).map { (zone, $0) }
        }.sorted { fronts.contains($0.1.id) && !fronts.contains($1.1.id) }
        /// A layout was chosen: a window is asked on its app's queue, so none waits for another one's app. Not one that is out of rotation or
        /// can't be seen now: what becomes of that depends on where it is. Those come last.
        func isSent(_ member: WindowStacks.Member) -> Bool { request != nil && !member.isResized && !unshown.contains(member.id) }
        if request != nil { layoutPace = nil }
        for (source, member) in placements.filter({ isSent($0.1) }) + placements.filter({ !isSent($0.1) }) {
            if let request, layoutPace == nil, !fronts.contains(member.id) {
                layoutPace = LayoutPace(began: request.time, fronts: fronts, frontsAsked: ProcessInfo.processInfo.systemUptime)
            }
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
            let reading = isSent(member) ? nil : frame(of: window, checkingParked: true)
            guard displaysAreCurrent else { return }
            var observed: CGRect?
            switch reading {
            case nil:
                break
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
            endDragChecks(of: member.id)
            changed = true
            let place = FollowedWindow.Place(id: member.id, zone: source, room: stackFrame(source, zoneFrame: zoneFrame, for: member.id), minimumOnly: true,
                                             note: "Some windows kept a larger size because they couldn’t fit their zones.")
            guard let observed else {
                // Followed from now on. For its stack it stays where it was until its app has answered.
                pendingRecovery.remove(member.id)
                bringAlong(window, place, to: target, zoneFrame: zoneFrame, on: destination)
                continue
            }
            // Asked once, and nobody waits for it: a window that isn't there yet is followed.
            let current = ask(window, from: observed, for: target, on: destination)
            guard displaysAreCurrent else { return }
            switch conclude(place, from: observed, to: target, current: current, zoneFrame: zoneFrame, on: destination) {
            case true?: placedCount += 1
            case false?: followed += 1
            case nil: waiting += 1
            }
        }
        guard displaysAreCurrent else { return }
        if !pendingOnly {
            settledDisplays = displays
            reflowInterrupted = false
        }
        if let request {
            let now = ProcessInfo.processInfo.systemUptime
            layoutPace = layoutPace ?? LayoutPace(began: request.time, fronts: fronts, frontsAsked: now)
            layoutPace?.all = (Set(placements.map(\.1.id)), now)
            noteLayoutPace()
        }
        // The tab bars go along as soon as the windows one can see are there (`answered`), or when that takes long.
        if changed, frontsAreUnderWay {
            queue.asyncAfter(deadline: .now() + Self.headStart) { if !isOvertaken { self.notifyStackChanged() } }
        } else if changed {
            notifyStackChanged()
        }
    }
}
