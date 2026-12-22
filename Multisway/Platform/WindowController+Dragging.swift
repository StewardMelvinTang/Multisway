import AppKit
@preconcurrency import ApplicationServices
import os

// Title-bar drags, move-from-anywhere drags and native edge resizing.
// Window Server reads happen on the caller; AX work and drag state stay on `queue`.
extension WindowController {
    func beginDrag(_ token: UUID, at point: CGPoint, windowNumber: CGWindowID? = nil,
                   completion: @escaping @MainActor @Sendable (NativeDrag?) -> Void = { _ in }) {
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        // Take the starting frame before the target app moves it. This reads
        // Window Server metadata only. Accessibility stays on the worker.
        let hit = windowServerHit(at: point, hint: windowNumber)
        queue.async {
            var accepted: NativeDrag?
            defer {
                let result = accepted
                DispatchQueue.main.async { completion(result) }
            }
            if let previous = self.dragTarget { self.clearDrag(previous.token) }
            if let previous = self.nativeDrag { self.clearDrag(previous.token) }
            guard self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
                  self.permissionAvailable(),
                  let (number, pid, frame) = hit
            else { return }
            if let display = self.settledDisplays.first(where: { $0.usableBounds.contains(point) }),
               let layout = self.settledLayouts?.layout(for: display.id),
               let edge = layout.sharedEdge(at: point, of: frame, in: display.usableBounds,
                                            spans: self.stacks.occupiedZones.filter { $0.display == display.id && $0.keys.count > 1 }.map(\.keys),
                                            topInset: { keys in
                   layout.region(ZoneID(display: display.id, keys: keys), in: display.usableBounds).map {
                       self.stackFrame(ZoneID(display: display.id, keys: keys), zoneFrame: $0.frame).minY - $0.frame.minY
                   } ?? 0
               }),
               self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
               self.permissionAvailable() {
                if let id = self.edgeWindow(pid: pid, frame: frame),
                   let member = self.stacks.member(id),
                   !member.isResized, !self.pendingRecovery.contains(id), member.frame.matchesWindowFrame(frame),
                   let zone = self.stacks.zone(of: id), zone.display == display.id {
                    self.edgeResize = EdgeResize(token: token, revision: revision, id: id, zone: zone,
                                                 edge: edge, original: member.frame, number: number, layoutID: layout.id)
                    accepted = .sharedEdge
                    return
                }
            }
            guard frame.contains(point) else { return }
            // An app the user excluded from snapping gets no zone preview either.
            guard !AppExceptions.excludes(pid: pid, .snapping) else { return }
            accepted = .titleBar
            self.focusGeneration += 1
            // AppKit can track a drag inside the target's event loop. Observe Quartz
            // here and resolve the exact AX window after that tracking loop ends.
            self.nativeDrag = NativeDragTarget(token: token, revision: revision, motionRevision: motionRevision,
                                               number: number, pid: pid,
                                               gesture: TitleBarDrag(start: point, frame: frame))
        }
    }

    func trackEdgeResize(_ token: UUID, finished: Bool = false, cancelled: Bool = false,
                         completion: @escaping @MainActor @Sendable () -> Void = {}) {
        let work = {
            defer { DispatchQueue.main.async { completion() } }
            self.applyEdgeResize(token, finished: finished, cancelled: cancelled)
        }
        if !finished { dragStepRequests.withLock { $0 += 1 } }
        if finished {
            // The app may still be committing its native frame when mouse-up reaches us.
            queue.asyncAfter(deadline: .now() + .milliseconds(70), execute: DispatchWorkItem(block: work))
        } else {
            queue.async(execute: DispatchWorkItem(block: work))
        }
    }

    func applyEdgeResize(_ token: UUID, finished: Bool, cancelled: Bool) {
        guard var drag = edgeResize, drag.token == token else { return }
        defer {
            if finished {
                edgeResize = nil
                _ = reconcile(drag.id)
                notifyStackChanged()
            }
        }
        commandDisplayRevision = drag.revision
        guard displaysAreCurrent, displaysAreReady, permissionAvailable(),
              let window = windows[drag.id], let layout = settledLayouts,
              layout.layout(for: drag.zone.display).id == drag.layoutID,
              let member = stacks.member(drag.id) else { return }
        let observed = windowServerFrame(drag.number, pid: window.pid)
        if !cancelled, let observed, let fraction = drag.edge.fraction(afterResizeFrom: drag.original, to: observed) {
            lastDividerDrag = (drag.zone.display, drag.edge.divider.id)
            if !observed.matchesWindowFrame(drag.original) { drag.hasResized = true }
            if !observed.matchesWindowFrame(member.frame), finished || drag.lastAttempt != observed {
                drag.lastAttempt = observed
                if let (proposed, changed) = layout.resizing(display: drag.zone.display,
                                                             divider: drag.edge.divider.id, fraction: fraction),
                   applyLinkedResize(from: layout, to: proposed, displays: settledDisplays,
                                     revision: drag.revision, nativeSource: drag.id) == .applied {
                    let display = drag.zone.display
                    DispatchQueue.main.async { self.linkedLayoutChanged(layout, proposed, display, changed) }
                }
            }
            edgeResize = drag
        }
        if finished, drag.hasResized, displaysAreCurrent,
           let expected = stacks.member(drag.id)?.frame, case .frame(let actual) = frame(of: window),
           !actual.matchesWindowFrame(expected), place(window, from: actual, at: expected) == nil {
            pendingRecovery.insert(member.id)
            retryRecovery(settledLayouts ?? layout, displays: settledDisplays, revision: drag.revision)
        }
    }

    func beginPointerMove(_ token: UUID, at point: CGPoint, windowNumber: CGWindowID?,
                          completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        let deadline = DispatchTime.now() + .milliseconds(165)
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        queue.async {
            var accepted = false
            defer {
                let result = accepted
                DispatchQueue.main.async { completion(result) }
            }
            guard DispatchTime.now() < deadline, self.displaysAreReady,
                  self.displayState.withLock({ $0.revision == revision }), self.permissionAvailable(),
                  let (number, pid, frame) = self.windowServerHit(at: point, hint: windowNumber), frame.contains(point),
                  !AppExceptions.excludes(pid: pid, .pointer),
                  let (window, original) = self.windowForDrag(server: (pid, frame), deadline: deadline),
                  DispatchTime.now() < deadline else { return }
            var movable = DarwinBoolean(false)
            guard AXUIElementIsAttributeSettable(window.element, kAXPositionAttribute as CFString, &movable) == .success,
                  movable.boolValue, DispatchTime.now() < deadline else { return }
            if let previous = self.dragTarget { self.clearDrag(previous.token) }
            if let previous = self.nativeDrag { self.clearDrag(previous.token) }
            guard DispatchTime.now() < deadline,
                  self.displayState.withLock({ $0.revision == revision && $0.ready }) else { return }
            self.focusGeneration += 1
            _ = AXUIElementSetMessagingTimeout(window.element, 0.075)
            let member = self.id(for: window).flatMap(self.stacks.member)
            self.dragTarget = DragTarget(token: token, revision: revision, window: window,
                                         gesture: TitleBarDrag(start: point, frame: original),
                                         member: member, windowNumber: number, motionRevision: motionRevision)
            accepted = true
        }
    }

    func movePointerWindow(_ token: UUID, to point: CGPoint,
                           completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            let moved = self.currentDrag(token).map {
                self.setPosition($0.gesture.movedOrigin(at: point), of: $0.window)
            } ?? false
            DispatchQueue.main.async { completion(moved) }
        }
    }

    func finishPointerMove(_ token: UUID, at point: CGPoint, display: WindowDisplay,
                           region: SnapRegion?) {
        queue.async {
            guard let drag = self.currentDrag(token) else { self.clearDrag(token); return }
            self.commandDisplayRevision = drag.revision
            if let region, let frame = self.dragFrame(drag) {
                self.applyDrop(drag, from: frame, at: point, display: display, region: region)
                return
            }
            let origin = drag.gesture.movedOrigin(at: point)
            _ = self.setPosition(origin, of: drag.window)
            guard self.displaysAreCurrent,
                  let frame = self.settledFrame(of: drag.window, interactive: true, matching: {
                      abs($0.minX - origin.x) <= 2 && abs($0.minY - origin.y) <= 2
                  }) else {
                self.clearDrag(token)
                return
            }
            guard !frame.matchesWindowFrame(drag.gesture.frame) else { self.clearDrag(token); return }
            if region == nil, drag.member == nil, !display.hasReachableTitleBar(frame) {
                let reachable = display.reachableFrame(size: frame.size, near: frame.origin)
                _ = self.place(drag.window, from: frame, at: reachable)
            }
            self.applyDrop(drag, from: frame, at: point, display: display, region: region)
        }
    }

    func cancelPointerMove(_ token: UUID) {
        queue.async {
            defer { self.clearDrag(token) }
            guard let drag = self.currentDrag(token) else { return }
            self.commandDisplayRevision = drag.revision
            if case .frame(let frame) = self.frame(of: drag.window) {
                _ = self.place(drag.window, from: frame, at: drag.gesture.frame)
            }
        }
    }

    func confirmDrag(_ token: UUID, at point: CGPoint,
                     completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            let moved: Bool
            if let drag = self.nativeDrag, drag.token == token,
               drag.revision == self.displayState.withLock({ $0.revision }),
               let frame = self.windowServerFrame(drag.number, pid: drag.pid) {
                moved = drag.gesture.hasMoved(window: frame, pointer: point)
            } else {
                moved = false
            }
            DispatchQueue.main.async { completion(moved) }
        }
    }

    /// - Parameter snappedWindowsOnly: the drag was a plain one, so there is nothing to do unless the
    ///   dragged window belongs to a stack. Checked before any Accessibility call is made.
    func finishDrag(_ token: UUID, at point: CGPoint, display: WindowDisplay,
                    region: SnapRegion?, movementConfirmed: Bool = false, snappedWindowsOnly: Bool = false) {
        queue.async {
            if snappedWindowsOnly, let native = self.nativeDrag, native.token == token,
               !self.windows.values.contains(where: { $0.pid == native.pid }) {
                self.clearDrag(token)
                return
            }
            if let native = self.nativeDrag, native.token == token {
                // The button is up: stacks the press's app covered as it came forward are put right now.
                self.nativeDragReleased = token
                self.coverAfterPress(native.pid)
            }
            let generation = self.focusGeneration
            // The session tap sees mouse-up before the target app. Give the
            // native drag one frame to commit before writing our snap frame.
            self.queue.asyncAfter(deadline: .now() + .milliseconds(16)) {
                self.finishNativeDrop(token, at: point, display: display, region: region,
                                      movementConfirmed: movementConfirmed, generation: generation, retries: 3)
            }
        }
    }

    func finishNativeDrop(_ token: UUID, at point: CGPoint, display: WindowDisplay,
                                  region: SnapRegion?, movementConfirmed: Bool,
                                  generation: Int, retries: Int) {
        guard generation == focusGeneration, let native = nativeDrag, native.token == token,
              native.revision == displayState.withLock({ $0.revision }), permissionAvailable()
        else { clearDrag(token); return }
        if let serverFrame = windowServerFrame(native.number, pid: native.pid),
           movementConfirmed || native.gesture.hasMoved(window: serverFrame, pointer: point),
           let (window, actual) = windowForDrag(server: (native.pid, serverFrame)) {
            let member = id(for: window).flatMap(stacks.member)
            nativeDrag = nil
            let drag = DragTarget(token: token, revision: native.revision, window: window,
                                  gesture: native.gesture, member: member, windowNumber: native.number,
                                  motionRevision: native.motionRevision)
            dragTarget = drag
            applyDrop(drag, from: actual, at: point, display: display, region: region)
        } else if retries > 0 {
            // Quartz and Accessibility may publish the final bounds on different frames.
            queue.asyncAfter(deadline: .now() + .milliseconds(22)) {
                self.finishNativeDrop(token, at: point, display: display, region: region,
                                      movementConfirmed: movementConfirmed, generation: generation, retries: retries - 1)
            }
        } else {
            clearDrag(token)
        }
    }

    func applyDrop(_ drag: DragTarget, from frame: CGRect, at point: CGPoint,
                           display: WindowDisplay, region: SnapRegion?) {
        defer { clearDrag(drag.token) }
        commandDisplayRevision = drag.revision
        focusGeneration += 1
        report(nil)
        if let region {
            snap(drag.window, from: frame, to: region, display: display,
                 restoreSize: drag.gesture.frame.size, motionRevision: drag.motionRevision, interactive: true)
        } else if let member = drag.member, display.bounds.contains(point) {
            // Already at its earlier size since the drag began (Restore size when dragged): left where it was dropped.
            if !restoredDrags.contains(drag.token) {
                let restored = drag.gesture.restoredFrame(size: member.restoreSize, at: point, in: display.usableBounds)
                _ = place(drag.window, from: frame, at: restored)
            }
            if let zone = stacks.zone(of: member.id) { rememberDraggedOut(drag.window, from: zone) }
            remove(member.id, reason: "dragged out of its zone by the user")
        }
    }

    func cancelDrag(_ token: UUID) {
        queue.async {
            if self.edgeResize?.token == token {
                self.applyEdgeResize(token, finished: true, cancelled: true)
            }
            self.clearDrag(token)
        }
    }

    func currentDrag(_ token: UUID) -> DragTarget? {
        guard let dragTarget, dragTarget.token == token,
              dragTarget.revision == displayState.withLock({ $0.revision }), permissionAvailable() else { return nil }
        return dragTarget
    }

    func dragFrame(_ drag: DragTarget) -> CGRect? {
        readFrame(of: drag.window, timeout: 0.045)
            ?? drag.windowNumber.flatMap { windowServerFrame($0, pid: drag.window.pid) }
    }

    /// The ordinary window of another app under a press at `point`. `hint`: the window macOS says the press lands on
    /// (`pressedWindow(at:)`), taken at the press; it decides. Without it the on-screen list does, front to back.
    func windowServerHit(at point: CGPoint, hint: CGWindowID?) -> (CGWindowID, pid_t, CGRect)? {
        if let hint, let info = windowServerInfo(hint), info.frame.insetBy(dx: -4, dy: -4).contains(point) {
            return TitleBarDrag.pressTarget(hit: .init(number: hint, pid: info.pid, frame: info.frame, layer: info.layer),
                                            own: ProcessInfo.processInfo.processIdentifier).map { ($0.number, $0.pid, $0.frame) }
        }
        guard let descriptions = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                             kCGNullWindowID) as? [[String: Any]] else { return nil }
        // A press on a menu (Multisway's tab or divider menu included) is on that menu, not on the window below it.
        let listed = descriptions.compactMap { info -> TitleBarDrag.ServerWindow? in
            guard let window = Self.serverWindow(info),
                  let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return nil }
            return .init(number: number, pid: window.pid, frame: window.frame, layer: window.layer,
                         alpha: (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1)
        }
        return TitleBarDrag.pressTarget(at: point, in: listed, own: ProcessInfo.processInfo.processIdentifier)
            .map { ($0.number, $0.pid, $0.frame) }
    }

    static func serverWindow(_ info: [String: Any]) -> (pid: pid_t, frame: CGRect, layer: Int)? {
        guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
              let bounds = info[kCGWindowBounds as String] as? [String: Any],
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
        return (pid, frame, layer)
    }

    func windowServerInfo(_ number: CGWindowID) -> (pid: pid_t, frame: CGRect, layer: Int)? {
        // Quartz expects the window ID as a raw CFArray entry.
        var rawID = UnsafeRawPointer(bitPattern: UInt(number))
        let ids = CFArrayCreate(nil, &rawID, 1, nil)
        guard let descriptions = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]],
              let info = descriptions.first else { return nil }
        return Self.serverWindow(info)
    }

    func windowServerFrame(_ number: CGWindowID, pid: pid_t? = nil) -> CGRect? {
        guard let info = windowServerInfo(number), pid == nil || pid == info.pid else { return nil }
        return info.frame
    }

    func edgeWindow(pid: pid_t, frame: CGRect) -> WindowID? {
        guard windows.contains(where: { id, window in
            window.pid == pid && stacks.member(id)?.frame.matchesWindowFrame(frame) == true
        }) else { return nil }
        // Resolve only the app identified by Quartz. The system-wide AX point
        // lookup can assert when invoked on the window worker.
        return windowForDrag(server: (pid, frame), deadline: .now() + .milliseconds(85))
            .flatMap { id(for: $0.0) }
    }

    func clearDrag(_ token: UUID) {
        restoredDrags.remove(token)
        // The user dragged these windows: a window dragged out of its zone leaves its stack.
        if let native = nativeDrag, native.token == token {
            nativeDrag = nil
            for id in windows.keys.filter({ nativeDragMatches(native, id: $0) }) { reconcileMovedByUser(id) }
            // Ended without a release seen here (cancelled, or replaced by a new press).
            if nativeDragReleased != token { coverAfterPress(native.pid) }
        }
        guard let drag = dragTarget, drag.token == token else { return }
        dragTarget = nil
        if let id = id(for: drag.window) { reconcileMovedByUser(id) }
        coverAfterPress(drag.window.pid)
    }

    func reconcileMovedByUser(_ id: WindowID) {
        movedByUser.insert(id)
        _ = reconcile(id)
        movedByUser.remove(id)
    }

    func nativeDragMatches(_ drag: NativeDragTarget, id: WindowID) -> Bool {
        windows[id]?.pid == drag.pid && stacks.member(id)?.frame.matchesWindowFrame(drag.gesture.frame, tolerance: 6) == true
    }
}
