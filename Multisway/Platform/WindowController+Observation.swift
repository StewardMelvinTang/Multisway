import AppKit
@preconcurrency import ApplicationServices
import os

// AX observer notifications, debounced reconciliation and removal of managed windows.
extension WindowController {
    static let windowNotifications = [kAXUIElementDestroyedNotification, kAXMovedNotification,
                                              kAXResizedNotification, kAXTitleChangedNotification,
                                              kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification]

    func observe(_ window: Window) {
        // A size asked for before it was in a stack says nothing about it any more.
        if let write = ownWrite(window), ProcessInfo.processInfo.systemUptime - write.time > AskedSizes.memory {
            let key = key(window)
            ownWrites.withLock { $0[key] = nil }
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let observer = appObserver(for: window.pid) else { return }
        for notification in Self.windowNotifications {
            _ = AXObserverAddNotification(observer, window.element, notification as CFString, context)
        }
    }

    /// The app's observer, created on first use with its app-level notifications: any of its windows moving,
    /// resizing, being created or taking the focus.
    func appObserver(for pid: pid_t) -> AXObserver? {
        if let observer = observers[pid] { return observer }
        let context = Unmanaged.passUnretained(self).toOpaque()
        var observer: AXObserver?
        let result = AXObserverCreate(pid, { _, element, notification, context in
            guard let context else { return }
            let controller = Unmanaged<WindowController>.fromOpaque(context).takeUnretainedValue()
            controller.receive(element, notification: notification as String)
        }, &observer)
        guard result == .success, let observer else { return nil }
        observers[pid] = observer
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        let app = application(pid)
        for notification in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXFocusedWindowChangedNotification,
                             kAXWindowCreatedNotification] {
            _ = AXObserverAddNotification(observer, app, notification as CFString, context)
        }
        return observer
    }

    func receive(_ element: AXUIElement, notification: String) {
        queue.async(execute: DispatchWorkItem {
            if notification == kAXFocusedWindowChangedNotification || notification == kAXWindowCreatedNotification {
                // A new window may still be moving into its restored frame; look once now and once later.
                if notification == kAXFocusedWindowChangedNotification {
                    self.adoptWindowOnQueue(element)
                    // The window the user turns to: its frame now is where un-maximizing it should bring it back.
                    self.noteFocusedFrame(element)
                }
                self.queue.asyncAfter(deadline: .now() + .milliseconds(350)) { self.adoptWindowOnQueue(element) }
                if notification == kAXFocusedWindowChangedNotification {
                    // Focus moved to another window of an app Multisway watches: mark it in its stack. Only while
                    // it is still that app's focused window: when the focus has left it again by now, the app was
                    // passing over it, and the report of where it went follows.
                    if let window = self.windows.values.first(where: { CFEqual($0.element, element) }) {
                        if let current = self.attribute(self.application(window.pid), kAXFocusedWindowAttribute, as: AXUIElement.self),
                           !CFEqual(current, element) {
                            self.log.debug("Focus: pid \(window.pid, privacy: .public) reported a window as focused that no longer is; not acted on")
                        } else {
                            self.selectFocusedWindow(window, source: "focused window changed")
                        }
                    }
                    // The app may have brought other windows forward with it, over a stack's selection.
                    var pid: pid_t = 0
                    if AXUIElementGetPid(element, &pid) == .success,
                       NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
                        self.keepStacksCoveredOnQueue(activated: pid)
                        // Only the app in front: a cover pass raising a window behind it can move that app's focus.
                        if let changed = self.focusChanged {
                            let focused = pid
                            DispatchQueue.main.async { changed(focused) }
                        }
                    }
                    self.notifyStackChanged()
                }
                return
            }
            guard let id = self.windows.first(where: { CFEqual($0.value.element, element) })?.key else {
                // A window that isn't in a stack moved or resized: it may have been maximized.
                if notification == kAXWindowMovedNotification || notification == kAXWindowResizedNotification {
                    self.considerMaximized(element)
                }
                return
            }
            if notification == kAXUIElementDestroyedNotification {
                self.trace("AX destroyed: pid \(self.windows[id]?.pid ?? 0)")
                if let window = self.windows[id] { self.lastNormal.forget(self.key(window)) }
                self.pendingRecovery.insert(id)
                // While the screen is locked windows can report themselves gone; a real close is caught by the
                // `.closed` read that follows.
                if !self.screenLocked { self.unshown.insert(id) }
                if self.displaysAreReady, let layout = self.settledLayouts {
                    let revision = self.displayState.withLock { $0.revision }
                    self.retryRecovery(layout, displays: self.settledDisplays, revision: revision)
                }
            }
            if notification == kAXWindowMiniaturizedNotification {
                self.pendingRecovery.insert(id)
                self.unshown.insert(id)
            }
            if notification == kAXWindowDeminiaturizedNotification { self.unshown.remove(id) }
            self.dirtyWindows.insert(id)
            if !self.reconcileScheduled {
                self.reconcileScheduled = true
                self.queue.asyncAfter(deadline: .now() + .milliseconds(120)) { self.flushDirtyWindows() }
            }
        })
    }

    func flushDirtyWindows() {
        if ProcessInfo.processInfo.systemUptime - lastLinkedResize < 0.11 {
            queue.asyncAfter(deadline: .now() + .milliseconds(120)) { self.flushDirtyWindows() }
            return
        }
        let pending = dirtyWindows
        dirtyWindows.removeAll()
        reconcileScheduled = false
        guard permissionAvailable() else { return }
        for id in pending { _ = reconcile(id) }
        notifyStackChanged()
    }

    func reconcile(_ id: WindowID) -> CGRect? {
        guard displaysAreReady, let window = windows[id] else { return nil }
        // Its app is still at work on it, or a divider drag is resizing it: it may trail its zone, or stay at its minimum while the line moves
        // on past it. It is fitted and checked when the drag ends (`refitStacks`), which also moves the line
        // back to where it fits. Until then it keeps its place in its stack, never out of rotation for it.
        let isLeftToDrag = dragCatchUp.contains(id) && !movedByUser.contains(id) && !pendingRecovery.contains(id)
            && ProcessInfo.processInfo.systemUptime - lastLinkedResize < Self.dragCatchUpLimit
        if isLeftToDrag || appWork.has(key(window)) { return stacks.member(id).flatMap { $0.isResized ? nil : $0.frame } }
        switch frame(of: window, checkingParked: true) {
        case .frame(let observed):
            guard displaysAreReady else { return nil }
            unshown.remove(id)
            recordNormal(window, frame: observed)
            let wasResized = stacks.member(id)?.isResized == true
            if dragTarget?.window.matches(window) == true || edgeResize?.id == id
                || pointerResize?.window.matches(window) == true
                || nativeDrag.map({ nativeDragMatches($0, id: id) }) == true { return wasResized ? nil : observed }
            // On its way to its zone: nothing is concluded from its frame until it is there (`follow`), unless the user
            // has dragged it away meanwhile. A press on one that a layout is moving isn't that (a drop is seen in `applyDrop`).
            if let followed = following[key(window)] {
                let start = stacks.member(id)?.frame.origin ?? observed.origin
                guard movedByUser.contains(id), !followed.isUnderWay, hypot(observed.minX - start.x, observed.minY - start.y) > 6 else { return observed }
                following[key(window)] = nil
            }
            if pendingRecovery.contains(id) {
                guard ProcessInfo.processInfo.systemUptime >= sessionSettlingUntil,
                      let member = stacks.member(id), let layout = settledLayouts,
                      let zone = stacks.zone(of: id),
                      let display = settledDisplays.first(where: { $0.id == zone.display }) else { return nil }
                let target = layout.layout(for: zone.display).region(zone, in: display.usableBounds)
                    .map { stackFrame(zone, zoneFrame: $0.frame, for: id) }
                if let target, observed.matchesWindowFrame(target) {
                    pendingRecovery.remove(id)
                    stacks.updateFrame(of: id, in: zone, to: observed)
                    notifyStackChanged()
                    return observed
                }
                // Out of rotation because it is maximized (here or on another display): it belongs there, and waits for
                // nothing in its old zone.
                if wasResized, let place = zonePlace(zone),
                   moveToScreenStack(id, window: window, observed: observed, zone: zone, zoneFrame: place.frame,
                                     displays: settledDisplays, layout: layout,
                                     answered: answersOwnWrite(id, observed: observed, zone: place.frame)) {
                    pendingRecovery.remove(id)
                    notifyStackChanged()
                    return observed
                }
                if !wasResized || observed.matchesWindowFrame(member.frame) {
                    retryRecovery(for: window.pid, layout: layout, displays: settledDisplays)
                }
                return nil
            }
            if ProcessInfo.processInfo.systemUptime < sessionSettlingUntil,
               stacks.member(id)?.frame.matchesWindowFrame(observed) != true {
                pendingRecovery.insert(id)
                return nil
            }
            let byUser = movedByUser.contains(id)
            let wasAway = stacks.member(id)?.isAway == true
            let stored = stacks.member(id)?.frame
            let zone = stacks.zone(of: id)
            let place = zone.flatMap(zonePlace)
            let answered = answersOwnWrite(id, observed: observed, zone: place?.frame)
            // Maximized windows: a zone's window that now fills the screen moves to the whole-screen stack, and a
            // whole-screen window that no longer does leaves it.
            if let zone, let place, stacks.member(id)?.frame.matchesWindowFrame(observed) == false,
               reconcileMaximized(id, window: window, observed: observed, zone: zone, place: place, answered: answered) {
                return stacks.member(id)?.isResized == false ? observed : nil
            }
            // It stands where it was put, at a size it was asked for before the last one.
            if !wasResized, let zone, let place, !zone.isScreen, let stored, !stored.matchesWindowFrame(observed),
               stored.matchesWindowFrame(CGRect(origin: observed.origin, size: stored.size)),
               ownWrite(window)?.isBehind(at: observed.size, now: ProcessInfo.processInfo.systemUptime) == true {
                let target = fittedFrame(for: id, zone: stackFrame(zone, zoneFrame: place.frame, for: id), within: place.frame, on: place.display)
                follow(id, to: target, from: observed.size, in: zone, zoneFrame: place.frame, on: place.display, minimumOnly: true)
                return observed
            }
            let maximum = limit(for: id)?.maximum ?? CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
            // Clearly smaller than its zone, and not for Multisway: it leaves its stack for that, but only if it is still so
            // in a moment. A window can pass through such a size on its way to another one.
            if let place, !answered, let member = stacks.member(id), StackFrames.isInZone(observed, zone: place.frame),
               StackFrames.leavesByShrinking(observed, placed: member.placed, zone: place.frame, maximum: maximum) {
                guard staysSmall(id, at: observed.size) else { return observed }
            } else {
                shrunk[id] = nil
            }
            let outcome = stacks.reconcile(id, observedFrame: observed, zoneFrame: place?.frame, movedByUser: byUser,
                                           answered: answered, maximum: maximum, usable: place?.display.usableBounds)
            if outcome != .inPlace, let zone {
                log.notice("Membership: pid \(window.pid, privacy: .public)'s window in \(zone.keys.joined(separator: "+"), privacy: .public) is at \(Self.text(observed), privacy: .public), expected \(Self.text(stored), privacy: .public): \(String(describing: outcome ?? .removed), privacy: .public)\(byUser ? " (dragged by the user)" : "", privacy: .public)")
            }
            guard stacks.zone(of: id) != nil else {
                // The stack has already let it go, so say here why and what is left.
                if let zone {
                    let left = stacks.members(in: zone).count
                    let reason = outcome == .madeSmaller ? "made smaller than its zone outside Multisway (another tiler, macOS tiling or a resize)"
                                                         : "dragged out of its zone by the user"
                    if outcome != .madeSmaller { rememberDraggedOut(window, from: zone) }
                    log.notice("Membership: pid \(window.pid, privacy: .public)'s window left \(zone.keys.joined(separator: "+"), privacy: .public): \(reason, privacy: .public)\(left == 1 ? "; the stack is down to one window" : left == 0 ? "; the zone is empty" : "", privacy: .public)")
                }
                remove(id)
                return nil
            }
            // A window in its zone that reaches past the usable area (under the Dock) is fitted again. Not while it
            // is still answering Multisway's own move (an app that animates a zoom back into the zone passes through
            // larger frames, for up to `ownWriteGrace`): those frames used up the refits meant for a window that
            // really stays too large.
            let justMoved = ownWrite(window).map { ProcessInfo.processInfo.systemUptime - $0.time < Self.ownWriteGrace } ?? false
            if outcome == .keptInZone, !(answered && justMoved), let zone, let place,
               StackFrames.overflows(observed, usable: place.display.usableBounds) {
                let now = ProcessInfo.processInfo.systemUptime
                let recent = (overflowRefits[id] ?? []).filter { now - $0 < Self.refitCooldown }
                if recent.count < Self.overflowRetries {
                    overflowRefits[id] = recent + [now]
                    scheduleRefit([zone], delay: 150)
                } else {
                    overflowRefits[id] = recent
                    log.notice("Fit: pid \(window.pid, privacy: .public)'s window keeps reaching past the usable area; not asked again for now")
                }
            }
            let isResized = stacks.member(id)?.isResized == true
            if wasResized != isResized || wasAway != (stacks.member(id)?.isAway == true) || outcome == .keptInZone { notifyStackChanged() }
            return isResized ? nil : observed
        case .closed:
            trace("reconcile: pid \(window.pid) reads as closed (locked=\(screenLocked))")
            if !screenLocked { unshown.insert(id) }
            if !pendingRecovery.contains(id), let layout = settledLayouts {
                pendingRecovery.insert(id)
                let revision = displayState.withLock { $0.revision }
                retryRecovery(layout, displays: settledDisplays, revision: revision)
            }
            return nil
        case .parked:
            pendingRecovery.insert(id)
            unshown.insert(id)
            return nil
        case .unavailable:
            // An unresponsive app can still own its window. Try again on a future event or action.
            return nil
        }
    }

    /// How long a window has to stay clearly smaller than its zone before it leaves its stack for that.
    static let shrinkRest: TimeInterval = 0.4

    /// Whether the window has had this size for `shrinkRest`. If not it is looked at again then.
    private func staysSmall(_ id: WindowID, at size: CGSize) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if let seen = shrunk[id], abs(seen.size.width - size.width) <= 2, abs(seen.size.height - size.height) <= 2 {
            return now - seen.since >= Self.shrinkRest - 0.02
        }
        shrunk[id] = (size, now)
        queue.asyncAfter(deadline: .now() + Self.shrinkRest) {
            guard self.shrunk[id]?.since == now else { return }
            _ = self.reconcile(id)
            // Not that small any more, or on its way: fitted to its zone again.
            if let zone = self.stacks.zone(of: id) { self.scheduleRefit([zone]) }
            self.notifyStackChanged()
        }
        return false
    }

    /// The whole zone of a stack, and its display, from the layouts in effect.
    func zonePlace(_ zone: ZoneID) -> (frame: CGRect, display: WindowDisplay)? {
        guard let layout = settledLayouts, let display = settledDisplays.first(where: { $0.id == zone.display }),
              let region = layout.layout(for: display.id).region(zone, in: display.usableBounds),
              !region.frame.isEmpty else { return nil }
        return (region.frame, display)
    }

    static func text(_ rect: CGRect?) -> String {
        rect.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "none"
    }

    /// Takes a window out of its stack and stops watching it. `reason` goes to the log, with whether its
    /// stack fell below two windows.
    func remove(_ id: WindowID, reason: String) {
        if let zone = stacks.zone(of: id) {
            let left = stacks.members(in: zone).count - 1
            log.notice("Membership: pid \(self.windows[id]?.pid ?? 0, privacy: .public)'s window left \(zone.keys.joined(separator: "+"), privacy: .public): \(reason, privacy: .public)\(left == 1 ? "; the stack is down to one window" : left == 0 ? "; the zone is empty" : "", privacy: .public)")
        }
        remove(id)
    }

    func remove(_ id: WindowID) {
        stacks.remove(id)
        dirtyWindows.remove(id)
        pendingRecovery.remove(id)
        sizeLimits[id] = nil
        lastRefit[id] = nil
        overflowRefits[id] = nil
        refusals[id] = nil
        restoreFrames[id] = nil
        zoneReturns[id] = nil
        unshown.remove(id)
        shrunk[id] = nil
        endDragChecks(of: id)
        dragWatches[id] = nil
        dragMinimums[id] = nil
        limitHoldLogged[id] = nil
        titles[id] = nil
        guard let window = windows.removeValue(forKey: id) else { return }
        following[key(window)] = nil
        takeOver(window, waits: false)
        notifyStackChanged()
        guard let observer = observers[window.pid] else { return }
        if windows.values.contains(where: { $0.pid == window.pid }) || window.pid == watchedApp {
            for notification in Self.windowNotifications {
                _ = AXObserverRemoveNotification(observer, window.element, notification as CFString)
            }
        } else {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            observers[window.pid] = nil
        }
    }
}
