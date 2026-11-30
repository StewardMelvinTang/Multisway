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
        guard region.id.display == display.id, !region.frame.isEmpty else { return }
        guard allowsSnapping(focused.pid) else { return }
        let existingID = id(for: focused)
        // A parked window (a tab dragged to another zone, or a parked window snapped by shortcut) leaves
        // parking here, before it moves: the moves below are Multisway's, not its app's.
        let parked = existingID.flatMap { offscreen.removeValue(forKey: $0) }
        if let existingID { parkRetries[existingID] = nil }
        let slide = display.hasReachableTitleBar(original) ? motionRevision : nil
        // The zone's shown members once this window is in it decide whether it sits below a tab bar: members
        // that are minimized or whose app is hidden show no tab, so with only those it fills the zone.
        let others = shownMembers(in: region.id).filter { $0.id != existingID }.count
        let target = stackFrame(region.id, zoneFrame: region.frame, members: others + 1)
        var placedFrame = place(focused, from: original, at: target, motionRevision: slide,
                                interactive: interactive, rollback: false)
        guard displaysAreCurrent else { return }
        var keptOwnSize = false
        if placedFrame == nil, !interactive, displaysAreCurrent {
            // A slow app may apply the size a moment later; that isn't a refusal.
            placedFrame = awaitFrame(of: focused, at: target)
        }
        if placedFrame == nil, interactive, let current = readFrame(of: focused, timeout: 0.25) {
            // A drop checks the frame within a few milliseconds. A slow app (Electron apps, for one)
            // may still be resizing then, which is not a refusal. Ask once more and wait properly
            // before deciding that the window keeps its own size.
            placedFrame = place(focused, from: current, at: target, rollback: false)
            guard displaysAreCurrent else { return }
        }
        if placedFrame == nil, !interactive, let current = readFrame(of: focused, timeout: 0.25) {
            // An app that sizes in steps may have rounded up past the usable area (under the Dock).
            placedFrame = stepDown(focused, from: current, asked: target, before: original.size, usable: display.usableBounds)
            guard displaysAreCurrent else { return }
        }
        if placedFrame == nil {
            // The app won't take the zone's size, usually because its minimum window size is larger.
            // Keep the window in the zone at the size the app allows. Sending it back where it came
            // from made it jump into the zone and out again, which read as a glitch.
            placedFrame = settle(focused, inZone: target, of: region.frame, on: display, interactive: interactive)
            keptOwnSize = placedFrame != nil
            guard displaysAreCurrent else { return }
        }
        guard let actual = placedFrame else {
            // The window could not be put in the zone at all (it can't be moved). Restore it.
            if let current = readFrame(of: focused), !current.matchesWindowFrame(original) {
                _ = place(focused, from: current, at: original, interactive: interactive, rollback: false)
            }
            // Back at its parking place, it is parked again, so it is never left there untracked.
            if let existingID, let parked { offscreen[existingID] = parked }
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
        stacks.place(id, in: region.id, frame: actual, restoreSize: restoreSize)
        pendingRecovery.remove(id)
        adoptLooseWindows(in: region, keeping: id)
        if keptOwnSize { learnLimit(id, requested: target.size, actual: actual.size) }
        notifyStackChanged()
        if keptOwnSize {
            report("This window can’t match the zone’s size, so it kept its own size.")
        }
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
        /// A window refused its size and its limit is now known; nothing was left changed.
        case refused
        case failed
    }

    /// Moves one divider towards `requested`, resizing every window in the zones it borders.
    func resizeDivider(display: String, divider: String, to requested: Double, from previous: DisplayLayouts,
                       displays: [WindowDisplay],
                       completion: @escaping @MainActor @Sendable (LinkedResizeOutcome) -> Void) {
        let revision = displayState.withLock { $0.revision }
        queue.async {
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
                guard result == .refused else { break }
                // The limit is known now. Go as far as it allows, in the same step.
                fraction = self.feasibleFraction(requested, display: display, divider: divider,
                                                 from: previous, displays: displays)
            }
            let result = outcome
            DispatchQueue.main.async { completion(result) }
        }
    }

    func applyLinkedResize(from previous: DisplayLayouts, to layout: DisplayLayouts,
                           displays: [WindowDisplay], revision: Int, nativeSource: WindowID? = nil) -> LinkedResize {
        commandDisplayRevision = revision
        guard displaysAreCurrent, displaysAreReady, permissionAvailable() else { return .failed }
        if settledLayouts != previous || settledDisplays != displays {
            reflow(previous, displays: displays)
        }
        guard displaysAreCurrent else { return .failed }
        focusGeneration += 1
        defer { lastLinkedResize = ProcessInfo.processInfo.systemUptime }
        typealias Change = (zone: ZoneID, id: WindowID, window: Window, original: CGRect, target: CGRect, room: CGRect)
        var shrinking: [Change] = []
        var growing: [Change] = []
        var deferred: Set<WindowID> = []
        var nativeFrame: (zone: ZoneID, id: WindowID, frame: CGRect)?
        let started = ProcessInfo.processInfo.systemUptime
        for display in displays {
            let old = previous.layout(for: display.id)
            let new = layout.layout(for: display.id)
            guard old != new else { continue }
            for zone in stacks.occupiedZones where zone.display == display.id {
                guard let region = new.region(zone, in: display.usableBounds),
                      region.frame != old.region(zone, in: display.usableBounds)?.frame else { continue }
                for member in stacks.members(in: zone) {
                    guard displaysAreCurrent else { return .failed }
                    guard let window = windows[member.id] else { continue }
                    if member.id == nativeSource {
                        nativeFrame = (zone, member.id, stackFrame(zone, zoneFrame: region.frame))
                        continue
                    }
                    if member.isResized || pendingRecovery.contains(member.id) {
                        deferred.insert(member.id)
                        continue
                    }
                    let original: CGRect
                    if let recent = verifiedFrames[member.id], started - recent.time < 0.25,
                       recent.frame.matchesWindowFrame(member.frame) {
                        // Written and read back by the previous step of this drag a moment ago.
                        original = recent.frame
                    } else {
                        switch frame(of: window, timeout: 0.065, checkingParked: true) {
                        case .frame(let frame): original = frame
                        case .parked:
                            deferred.insert(member.id)
                            continue
                        case .closed, .unavailable:
                            report("A window is unavailable. Try resizing again when it responds.")
                            return .failed
                        }
                    }
                    if !original.matchesWindowFrame(member.frame) {
                        _ = reconcile(member.id)
                        if stacks.member(member.id)?.isResized == true { deferred.insert(member.id) }
                        continue
                    }
                    // A window that keeps its own size is asked for that size, not for the zone's.
                    let target = fittedFrame(for: member.id, zone: stackFrame(zone, zoneFrame: region.frame),
                                             within: region.frame, on: display)
                    if original.matchesWindowFrame(target, tolerance: 0.5) { continue }
                    let change: Change = (zone, member.id, window, original, target, display.usableBounds)
                    if target.width < original.width - 0.5 || target.height < original.height - 0.5 {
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
        // window that has no room to grow in place is moved first.
        let attempted = growing + shrinking
        for (index, change) in attempted.enumerated() {
            guard displaysAreCurrent, AXIsProcessTrusted() else { return .failed }
            let grows = index < growing.count
            let moves = abs(change.original.minX - change.target.minX) > 0.5 || abs(change.original.minY - change.target.minY) > 0.5
            let resizes = abs(change.original.width - change.target.width) > 0.5 || abs(change.original.height - change.target.height) > 0.5
            let grownInPlace = CGRect(origin: change.original.origin, size: change.target.size)
            // Moved first at its old size, a shrinking window whose top or left edge goes towards the
            // screen's edge would reach past it, which macOS doesn't allow: the move fails, the step looks
            // refused, and the old size was learned as a minimum (the lower half after Split Below then
            // couldn't be made smaller). Such a window is resized in place first.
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

        // Read every frame back on shared deadlines. The last, longer wait is only reached when a window
        // has not taken its frame, and separates a slow app from one that refuses the size.
        var placed: [(zone: ZoneID, id: WindowID, frame: CGRect)] = []
        var measuredFrames: [WindowID: CGRect] = [:]
        var waiting = attempted
        for wait: TimeInterval in [0, 0.008, 0.014, 0.020, 0.060] {
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
            guard displaysAreCurrent else { return .failed }
            waiting = waiting.filter { change in
                guard let measured = readFrame(of: change.window, timeout: 0.065) else { return true }
                measuredFrames[change.id] = measured
                // An app that sizes in steps lands a little short of the target; that is where it goes.
                guard measured.approximates(change.target) else { return true }
                placed.append((change.zone, change.id, measured))
                return false
            }
            if waiting.isEmpty { break }
        }
        guard waiting.isEmpty else {
            var learned = false
            // Only a refused *shrink* is taken as a limit. A window that failed to grow or to move may
            // have been held back by the screen edge or by timing, which says nothing about the app.
            for change in waiting where shrinking.contains(where: { $0.id == change.id }) {
                guard let measured = measuredFrames[change.id] else { continue }
                if learnLimit(change.id, requested: change.target.size, actual: measured.size, minimumOnly: true) { learned = true }
            }
            for change in attempted.reversed() {
                guard displaysAreCurrent else { return .failed }
                verifiedFrames[change.id] = nil
                if let observed = readFrame(of: change.window, timeout: 0.065),
                   place(change.window, from: observed, at: change.original, interactive: true, knownMovable: true) != nil { continue }
                pendingRecovery.insert(change.id)
            }
            retryRecovery(previous, displays: displays, revision: revision)
            if !learned { report("A window couldn’t fit. The divider stayed at its last accepted position.") }
            return learned ? .refused : .failed
        }
        if let nativeFrame { placed.append(nativeFrame) }
        // A display notification may arrive on another thread. Publish the accepted layout
        // and its member frames together before display recovery can observe this sample.
        guard displayState.withLock({ [placed, deferred] state in
            guard state.revision == revision && state.ready else { return false }
            for result in placed {
                stacks.updateFrame(of: result.id, in: result.zone, to: result.frame)
                pendingRecovery.remove(result.id)
            }
            pendingRecovery.formUnion(deferred)
            settledLayouts = layout
            return true
        }) else { return .failed }
        let finished = ProcessInfo.processInfo.systemUptime
        for result in placed { verifiedFrames[result.id] = (result.frame, finished) }
        report(nil)
        notifyStackChanged()
        return .applied
    }

    /// `summary`: log one line for this pass (a display recovery): the usable area used and what each window did.
    func reflow(_ layout: DisplayLayouts, displays: [WindowDisplay], all: Bool = false,
                        pendingOnly: Bool = false, pid: pid_t? = nil, summary: Bool = false) {
        guard let primary = displays.first, displaysAreCurrent else { return }
        // After an interrupted recovery, member frames and `settledDisplays` no longer agree: place them all.
        let everyWindow = all || (!pendingOnly && reflowInterrupted)
        var placedCount = 0, inPlace = 0, keptOwnSize = 0, waiting = 0
        defer {
            if !displaysAreCurrent {
                if !pendingOnly { reflowInterrupted = true }
                if summary {
                    log.notice("Recovery: interrupted by a newer display change after placing \(placedCount, privacy: .public) window(s); the next recovery places every window")
                }
            } else if summary {
                let usable = displays.map { Self.text($0.usableBounds) }.joined(separator: "; ")
                log.notice("Recovery: usable \(usable, privacy: .public)\(everyWindow ? " (every window)" : "", privacy: .public): placed \(placedCount, privacy: .public), already in place \(inPlace, privacy: .public), kept their own size \(keptOwnSize, privacy: .public), waiting \(waiting, privacy: .public)")
            }
        }
        var constrained = false
        var changed = false
        if !pendingOnly {
            for source in stacks.occupiedZones {
                let display = displays.first { $0.id == source.display } ?? primary
                let fallback = layout.layout(for: display.id).destination(
                    for: source, on: display.id, from: settledLayouts?.layout(for: source.display)
                )
                if source != fallback {
                    pendingRecovery.formUnion(stacks.members(in: source).map(\.id))
                    stacks.moveStack(from: source, to: fallback, preferIncomingSelection: source.display != display.id)
                    changed = true
                }
            }
        }

        // Each stack's selection first: the windows that can be seen settle first.
        let placements = stacks.occupiedZones.flatMap { zone in
            stacks.members(in: zone).map { (zone, $0) }
        }.sorted { first, second in
            (stacks.selectedWindow(in: first.0) == first.1.id) && (stacks.selectedWindow(in: second.0) != second.1.id)
        }
        for (source, member) in placements {
            guard displaysAreCurrent else { return }
            guard let window = windows[member.id], pid == nil || window.pid == pid,
                  dragTarget?.window.matches(window) != true,
                  nativeDrag.map({ nativeDragMatches($0, id: member.id) }) != true,
                  !pendingOnly || pendingRecovery.contains(member.id),
                  let destination = displays.first(where: { $0.id == source.display }) else { continue }
            // A parked window stays parked; it is placed when it is brought in (`bringIn`).
            if offscreen[member.id] != nil { continue }

            let previous = settledDisplays.first { $0.id == source.display }
            let selected = layout.layout(for: source.display)
            let layoutChanged = settledLayouts?.layout(for: source.display) != selected
            let geometryChanged = previous != destination
            let reading = frame(of: window, checkingParked: true)
            guard displaysAreCurrent else { return }
            let observed: CGRect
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
            case .parked, .unavailable:
                pendingRecovery.insert(member.id)
                // Minimized or its app hidden: no tab, no room for the strip. Only slow: still a tab.
                if case .parked = reading { unshown.insert(member.id) }
                waiting += 1
                continue
            }
            if member.isResized {
                let zoneFrame = layout.layout(for: source.display).region(source, in: destination.usableBounds)?.frame
                // Part of a recovery: whatever frame the window has, it never leaves its stack for its size here.
                stacks.reconcile(member.id, observedFrame: observed, zoneFrame: zoneFrame, movedByUser: false, answered: true)
                if stacks.member(member.id)?.isResized != false {
                    if geometryChanged || layoutChanged, stacks.member(member.id) != nil { pendingRecovery.insert(member.id) }
                    waiting += 1
                    continue
                }
                changed = true
            }
            guard everyWindow || geometryChanged || layoutChanged || pendingRecovery.contains(member.id)
                    || !observed.matchesWindowFrame(member.frame) else { inPlace += 1; continue }
            guard let zoneFrame = selected.region(source, in: destination.usableBounds)?.frame, !zoneFrame.isEmpty else { continue }
            // A window that keeps its own size is asked for that size, so it is not nudged on every reflow.
            let target = fittedFrame(for: member.id, zone: stackFrame(source, zoneFrame: zoneFrame, for: member.id),
                                     within: zoneFrame, on: destination)
            // A slow app gets a moment before its size counts as refused (`placeConfirmed`).
            let result = placeConfirmed(window, from: observed, at: target, usable: destination.usableBounds, context: "reflow")
            guard displaysAreCurrent else { return }
            if let placed = result.placed {
                stacks.updateFrame(of: member.id, in: source, to: placed)
                pendingRecovery.remove(member.id)
                changed = true
                placedCount += 1
                continue
            }

            // An app may enforce a larger minimum than the zone. Keep its real size and
            // prioritize an accessible title bar if the system left it offscreen.
            guard let current = result.obtained ?? readFrame(of: window) else {
                pendingRecovery.insert(member.id)
                waiting += 1
                continue
            }
            learnLimit(member.id, requested: target.size, actual: current.size, minimumOnly: true)
            let reachable = StackFrames.keptSizeFrame(size: current.size, target: target, zone: zoneFrame, on: destination)
            let rescued = place(window, from: current, at: reachable)
                ?? (destination.hasReachableTitleBar(current) ? current : nil)
            guard displaysAreCurrent else { return }
            if let rescued, destination.hasReachableTitleBar(rescued) {
                stacks.updateFrame(of: member.id, in: source, to: rescued)
                pendingRecovery.remove(member.id)
                constrained = true
                changed = true
                keptOwnSize += 1
            } else {
                pendingRecovery.insert(member.id)
                waiting += 1
            }
        }
        guard displaysAreCurrent else { return }
        if !pendingOnly {
            settledDisplays = displays
            settledLayouts = layout
            reflowInterrupted = false
        }
        if changed { notifyStackChanged() }
        if constrained {
            report("Some windows kept a larger size because they couldn’t fit their zones.")
        }
    }
}
