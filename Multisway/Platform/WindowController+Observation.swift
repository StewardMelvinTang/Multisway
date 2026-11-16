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
                    // Focus moved to another window of an app Multisway watches: mark it in its stack.
                    if let window = self.windows.values.first(where: { CFEqual($0.element, element) }),
                       self.selectFocusedWindow(window) {
                        self.pendingFocus = nil
                    }
                    self.notifyStackChanged()
                }
                return
            }
            guard let id = self.windows.first(where: { CFEqual($0.value.element, element) })?.key else { return }
            if notification == kAXUIElementDestroyedNotification {
                self.trace("AX destroyed: pid \(self.windows[id]?.pid ?? 0)")
                self.pendingRecovery.insert(id)
                if self.displaysAreReady, let layout = self.settledLayouts {
                    let revision = self.displayState.withLock { $0.revision }
                    self.retryRecovery(layout, displays: self.settledDisplays, revision: revision)
                }
            }
            if notification == kAXWindowMiniaturizedNotification { self.pendingRecovery.insert(id) }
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
                    .map { stackFrame(zone, zoneFrame: $0.frame) }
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
            stacks.reconcile(id, observedFrame: observed)
            guard stacks.zone(of: id) != nil else {
                remove(id)
                return nil
            }
            let isResized = stacks.member(id)?.isResized == true
            if wasResized != isResized { notifyStackChanged() }
            return isResized ? nil : observed
        case .closed:
            trace("reconcile: pid \(window.pid) reads as closed (locked=\(screenLocked))")
            if !pendingRecovery.contains(id), let layout = settledLayouts {
                pendingRecovery.insert(id)
                let revision = displayState.withLock { $0.revision }
                retryRecovery(layout, displays: settledDisplays, revision: revision)
            }
            return nil
        case .parked:
            pendingRecovery.insert(id)
            return nil
        case .unavailable:
            // An unresponsive app can still own its window. Try again on a future event or action.
            return nil
        }
    }

    func remove(_ id: WindowID) {
        stacks.remove(id)
        dirtyWindows.remove(id)
        pendingRecovery.remove(id)
        sizeLimits[id] = nil
        restoreFrames[id] = nil
        verifiedFrames[id] = nil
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
