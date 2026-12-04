import AppKit
@preconcurrency import ApplicationServices
import os

// AX observer notifications, debounced reconciliation and removal of managed windows.
extension WindowController {
    static let windowNotifications = [kAXUIElementDestroyedNotification, kAXMovedNotification,
                                              kAXResizedNotification, kAXTitleChangedNotification,
                                              kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification]

    func observe(_ window: Window) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if observers[window.pid] == nil {
            var observer: AXObserver?
            let result = AXObserverCreate(window.pid, { _, element, notification, context in
                guard let context else { return }
                let controller = Unmanaged<WindowController>.fromOpaque(context).takeUnretainedValue()
                controller.receive(element, notification: notification as String)
            }, &observer)
            guard result == .success, let observer else { return }
            observers[window.pid] = observer
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            let app = application(window.pid)
            for notification in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXFocusedWindowChangedNotification,
                                 kAXWindowCreatedNotification] {
                _ = AXObserverAddNotification(observer, app, notification as CFString, context)
            }
        }

        guard let observer = observers[window.pid] else { return }
        for notification in Self.windowNotifications {
            _ = AXObserverAddNotification(observer, window.element, notification as CFString, context)
        }
    }

    func receive(_ element: AXUIElement, notification: String) {
        queue.async(execute: DispatchWorkItem {
            if notification == kAXFocusedWindowChangedNotification || notification == kAXWindowCreatedNotification {
                // A new window may still be moving into its restored frame; look once now and once later.
                if notification == kAXFocusedWindowChangedNotification { self.adoptWindowOnQueue(element) }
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
            guard let id = self.windows.first(where: { CFEqual($0.value.element, element) })?.key else { return }
            if notification == kAXUIElementDestroyedNotification {
                self.trace("AX destroyed: pid \(self.windows[id]?.pid ?? 0)")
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
        switch frame(of: window, checkingParked: true) {
        case .frame(let observed):
            guard displaysAreReady else { return nil }
            unshown.remove(id)
            // A parked window belongs where its stack puts it, wherever its app moved it: it is never dropped
            // from its stack for a move it didn't make itself.
            if let parked = offscreen[id] {
                if isStillParked(id, at: observed) { return stacks.member(id)?.frame }
                return parkedWindowMoved(id, window: window, observed: observed, parked: parked)
            }
            let wasResized = stacks.member(id)?.isResized == true
            if dragTarget?.window.matches(window) == true || edgeResize?.id == id
                || pointerResize?.window.matches(window) == true
                || nativeDrag.map({ nativeDragMatches($0, id: id) }) == true { return wasResized ? nil : observed }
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
            // A window a divider drag is resizing may trail its zone, or stay at its minimum while the line moves
            // on past it: it is fitted and checked when the drag ends (`refitStacks`), which also moves the line
            // back to where it fits. Until then it keeps its place in its stack, never out of rotation for it.
            if dragCatchUp.contains(id), !byUser,
               ProcessInfo.processInfo.systemUptime - lastLinkedResize < Self.dragCatchUpLimit { return wasResized ? nil : observed }
            let stored = stacks.member(id)?.frame
            let zone = stacks.zone(of: id)
            let place = zone.flatMap(zonePlace)
            let answered = answersOwnWrite(id, observed: observed, zone: place?.frame)
            let outcome = stacks.reconcile(id, observedFrame: observed, zoneFrame: place?.frame, movedByUser: byUser,
                                           answered: answered,
                                           maximum: limit(for: id)?.maximum ?? CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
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
            let justMoved = ownWrites[id].map { ProcessInfo.processInfo.systemUptime - $0.time < Self.ownWriteGrace } ?? false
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
            if wasResized != isResized || outcome == .keptInZone { notifyStackChanged() }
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
        // A parked window leaving its stack comes back to where it was before it was parked.
        if offscreen[id] != nil {
            commandDisplayRevision = displayState.withLock { $0.revision }
            stacks.remove(id)
            unpark(id, to: nil)
        } else if let window = windows[id], let member = stacks.member(id),
                  let frame = readFrame(of: window, timeout: 0.1),
                  StackParking.isParked(frame, displays: settledDisplays.map(\.bounds)) {
            // Not held as parked but at a parking place all the same: never leave it there.
            commandDisplayRevision = displayState.withLock { $0.revision }
            if place(window, from: frame, at: member.frame, knownMovable: true, rollback: false) == nil {
                _ = setPosition(member.frame.origin, of: window)
            }
            log.notice("Parking: brought back pid \(window.pid, privacy: .public)'s window from a parking place as it left its stack")
        }
        parkRetries[id] = nil
        stacks.remove(id)
        dirtyWindows.remove(id)
        pendingRecovery.remove(id)
        sizeLimits[id] = nil
        lastRefit[id] = nil
        overflowRefits[id] = nil
        refusals[id] = nil
        restoreFrames[id] = nil
        verifiedFrames[id] = nil
        ownWrites[id] = nil
        unshown.remove(id)
        dragCatchUp.remove(id)
        dragWatches[id] = nil
        releaseWatches[id] = nil
        dragFitRetries[id] = nil
        limitHoldLogged[id] = nil
        guard let window = windows.removeValue(forKey: id) else { return }
        notifyStackChanged()
        guard let observer = observers[window.pid] else { return }
        if windows.values.contains(where: { $0.pid == window.pid }) {
            for notification in Self.windowNotifications {
                _ = AXObserverRemoveNotification(observer, window.element, notification as CFString)
            }
        } else {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            observers[window.pid] = nil
        }
    }
}
