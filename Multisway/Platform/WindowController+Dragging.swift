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
            // The user may have the window in hand now. What the last drag of a line still wants of it can wait (`refitStacks`).
            for window in self.windows.values where window.pid == pid { self.takeOver(window, waits: false) }
            if let edge = self.grabbedEdge(at: point, pid: pid, number: number, frame: frame, token: token, revision: revision,
                                           motionRevision: motionRevision) {
                self.edgeResize = edge
                accepted = .sharedEdge
                return
            }
            // A window can be resized from just outside its frame.
            guard frame.insetBy(dx: -4, dy: -4).contains(point) else { return }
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

    /// The edge pressed for `token` follows the pointer, now at `point`. `completion(true)`: it isn't an edge that is dragged
    /// but the title bar beside it, and the drag goes on as one.
    func trackEdgeResize(_ token: UUID, to point: CGPoint, finished: Bool = false, cancelled: Bool = false,
                         completion: @escaping @MainActor @Sendable (Bool) -> Void = { _ in }) {
        let work = {
            // Noticed now, or at a step whose answer came when the drag was over already.
            let isMove = self.nativeDrag?.token == token || !cancelled && self.becomesTitleBarDrag(token, pointer: point)
            if !isMove {
                self.applyEdgeResize(token, pointer: point, finished: finished, cancelled: cancelled)
            } else if cancelled {
                self.clearDrag(token)
            }
            DispatchQueue.main.async { completion(isMove && !cancelled) }
        }
        if !finished { dragStepRequests.withLock { $0 += 1 } }
        if finished {
            // The app may still be committing its native frame when mouse-up reaches us.
            queue.asyncAfter(deadline: .now() + .milliseconds(70), execute: DispatchWorkItem(block: work))
        } else {
            queue.async(execute: DispatchWorkItem(block: work))
        }
    }

    /// Pressed at the very top of its title bar, a window is as close to its upper edge, and that can be the edge between two
    /// zones. When the window moves with the pointer, its title bar was meant.
    private func becomesTitleBarDrag(_ token: UUID, pointer: CGPoint) -> Bool {
        guard let drag = edgeResize, drag.token == token, !drag.hasResized, drag.edge.leading, drag.edge.divider.axis == .rows,
              // Not when the next press has begun already.
              nativeDrag == nil, dragTarget == nil,
              let window = windows[drag.id], let observed = windowServerFrame(drag.number, pid: window.pid),
              !AppExceptions.excludes(pid: window.pid, .snapping) else { return false }
        let gesture = TitleBarDrag(start: drag.start, frame: drag.original)
        guard gesture.hasMoved(window: observed, pointer: pointer) else { return false }
        edgeResize = nil
        focusGeneration += 1
        nativeDrag = NativeDragTarget(token: token, revision: drag.revision, motionRevision: drag.motionRevision,
                                      number: drag.number, pid: window.pid, gesture: gesture)
        return true
    }

    func applyEdgeResize(_ token: UUID, pointer: CGPoint, finished: Bool, cancelled: Bool) {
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
              layout.layout(for: drag.zone.display).id == drag.layoutID else { return }
        let observed = windowServerFrame(drag.number, pid: window.pid)
        // Only an edge that begins to go along with the pointer is being dragged. (On the way the window is looked at a little
        // later than the pointer, and can be ahead of it.)
        let travel = drag.edge.travel(from: drag.start, to: pointer)
        if !drag.hasResized, abs(travel) >= 3, let pulled = observed.flatMap({ drag.edge.pulled(from: drag.original, to: $0) }), abs(pulled) > 2,
           EdgePull.follows(pulled, pointer: travel, slack: finished ? 16 : 40 + abs(travel)) {
            drag.hasResized = true
            // Whatever size it was asked for before, the user sizes it now.
            following[key(window)] = nil
        }
        // Alone at its new frame, the grabbed window can be told from the others of its app.
        if drag.hasResized, !drag.isCertain, drag.questions < 3, let observed {
            drag.questions += 1
            if let answer = windowForDrag(server: (window.pid, observed), deadline: .now() + .milliseconds(60)).flatMap({ id(for: $0.0) }) {
                drag.isCertain = true
                if stacks.zone(of: answer) == drag.zone { drag.id = answer }
            }
            edgeResize = drag
        }
        guard let member = stacks.member(drag.id) else { return }
        // Only once it is really resized: a press alone moves nothing, wherever the window's edge is.
        if !cancelled, drag.hasResized, let observed, let fraction = drag.edge.fraction(afterResizeFrom: drag.original, to: observed) {
            lastDividerDrag = (drag.zone.display, drag.edge.divider.id)
            if !observed.matchesWindowFrame(member.frame), finished || drag.lastAttempt != observed {
                drag.lastAttempt = observed
                if let (proposed, changed) = layout.resizing(display: drag.zone.display,
                                                             divider: drag.edge.divider.id, fraction: fraction),
                   applyLinkedResize(from: layout, to: proposed, displays: settledDisplays,
                                     revision: drag.revision, nativeSource: drag.id, isOver: finished) == .applied {
                    let display = drag.zone.display
                    DispatchQueue.main.async { self.linkedLayoutChanged(layout, proposed, display, changed) }
                }
            }
            edgeResize = drag
        }
        // The divider can stop before the window's edge does.
        if finished, !cancelled, drag.hasResized, let observed { fitExactly(drag.id, from: observed) }
    }

    /// Puts a stacked window the user has just resized, or brings back from maximized, exactly where its zone has it now.
    func fitExactly(_ id: WindowID, from observed: CGRect, interactive: Bool = true) {
        guard let window = windows[id], let zone = stacks.zone(of: id), let place = zonePlace(zone) else { return }
        let goal = fittedFrame(for: id, zone: stackFrame(zone, zoneFrame: place.frame, for: id), within: place.frame, on: place.display)
        if let placed = self.place(window, from: observed, at: goal, interactive: interactive) {
            stacks.updateFrame(of: id, in: zone, to: placed)
        } else if displaysAreCurrent {
            follow(id, to: goal, from: observed.size, in: zone, zoneFrame: place.frame, on: place.display, minimumOnly: true)
        }
    }

    /// The window under a press with the hold keys: its number, and its frame.
    typealias HeldWindow = (window: Window, number: CGWindowID, frame: CGRect)

    /// Looks for the window under a held press whose `attribute` other apps may set, on `queue`. `found` runs there too,
    /// with nil when there is none.
    ///
    /// An app that is too busy to answer is asked again, as long as the press may be held (`patience`) and somebody still
    /// wants it (`heldPress`). A clear no ends it at once, so the app gets its click back without delay.
    func findHeldWindow(_ token: UUID, at point: CGPoint, windowNumber: CGWindowID?, patience: TimeInterval, revision: Int,
                        settable attribute: String, found: @escaping @Sendable (HeldWindow?) -> Void) {
        // The monitor gives the press back when its own time is up. This has to be over a little earlier.
        let deadline = DispatchTime.now() + patience - 0.02
        @Sendable func look(timeout: Float) {
            // Only the window that was pressed: if it is gone by now, the one behind it isn't meant.
            guard self.heldPress == token, DispatchTime.now() < deadline, self.displaysAreReady,
                  self.displayState.withLock({ $0.revision == revision }), self.permissionAvailable(),
                  let (number, pid, frame) = self.windowServerHit(at: point, hint: windowNumber), frame.contains(point),
                  windowNumber == nil || number == windowNumber,
                  !AppExceptions.excludes(pid: pid, .pointer) else { return found(nil) }
            let answers = AppAnswers(timeout: timeout, until: deadline)
            if let (window, original) = self.windowForDrag(server: (pid, frame), deadline: deadline, answers: answers) {
                var settable = DarwinBoolean(false)
                let error = AXUIElementIsAttributeSettable(window.element, attribute as CFString, &settable)
                answers.note(error)
                if error == .success, DispatchTime.now() < deadline { return found(settable.boolValue ? (window, number, original) : nil) }
            }
            guard answers.isMissing else { return found(nil) }
            self.queue.asyncAfter(deadline: .now() + .milliseconds(20)) { look(timeout: 0.15) }
        }
        queue.async {
            self.heldPress = token
            look(timeout: 0.045)
        }
    }

    func beginPointerMove(_ token: UUID, at point: CGPoint, windowNumber: CGWindowID?, patience: TimeInterval,
                          completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        findHeldWindow(token, at: point, windowNumber: windowNumber, patience: patience, revision: revision,
                       settable: kAXPositionAttribute) { held in
            var accepted = false
            defer {
                let result = accepted
                MainLoop.run { completion(result) }
            }
            guard let (window, number, original) = held else { return }
            if let previous = self.dragTarget { self.clearDrag(previous.token) }
            if let previous = self.nativeDrag { self.clearDrag(previous.token) }
            guard self.displayState.withLock({ $0.revision == revision && $0.ready }) else { return }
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
            // An app that is only busy hasn't lost its window: the drag goes on, and the window catches up.
            let moved = self.currentDrag(token).map {
                self.isBusy($0.window) || self.setPosition($0.gesture.movedOrigin(at: point), of: $0.window) || self.isUnanswered($0.window)
            } ?? false
            MainLoop.run { completion(moved) }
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
            guard self.displaysAreCurrent else { self.clearDrag(token); return }
            // An app that is too busy to answer moves its window as soon as it can.
            let frame = self.settledFrame(of: drag.window, interactive: true, matching: {
                abs($0.minX - origin.x) <= 2 && abs($0.minY - origin.y) <= 2
            }) ?? CGRect(origin: origin, size: drag.gesture.frame.size)
            guard !frame.matchesWindowFrame(drag.gesture.frame) else { self.clearDrag(token); return }
            if region == nil, drag.member == nil {
                if !display.hasReachableTitleBar(frame) {
                    self.bring(drag.window, from: frame, to: display.reachableFrame(size: frame.size, near: frame.origin))
                } else if self.isUnanswered(drag.window) {
                    self.follow(drag.window, to: CGRect(origin: origin, size: frame.size), from: frame.size)
                }
            }
            self.applyDrop(drag, from: frame, at: point, display: display, region: region)
        }
    }

    func cancelPointerMove(_ token: UUID) {
        queue.async {
            guard let drag = self.currentDrag(token) else { self.clearDrag(token); return }
            self.commandDisplayRevision = drag.revision
            // Written whatever its frame says now: a slow app may not show yet where it was moved last.
            _ = self.setPosition(drag.gesture.frame.origin, of: drag.window)
            // Back where it was, so it leaves no stack, however long it takes to get there.
            guard let id = drag.member?.id, self.stacks.member(id)?.isResized == false, let zone = self.stacks.zone(of: id),
                  let place = self.zonePlace(zone) else {
                self.clearDrag(token)
                if self.id(for: drag.window) == nil, self.isUnanswered(drag.window) {
                    self.follow(drag.window, to: drag.gesture.frame, from: drag.gesture.frame.size)
                }
                return
            }
            self.dragTarget = nil
            self.follow(id, to: drag.gesture.frame, from: drag.gesture.frame.size, in: zone, zoneFrame: place.frame, on: place.display)
            self.coverAfterPress(drag.window.pid)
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
            if self.nativeDrag?.token == token { self.nativeDrag?.released = point }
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
                                      movementConfirmed: movementConfirmed, generation: generation, retries: 3,
                                      until: .now() + .milliseconds(1500))
            }
        }
    }

    /// An app that is too busy to say which of its windows was dragged is asked again until `deadline`.
    func finishNativeDrop(_ token: UUID, at point: CGPoint, display: WindowDisplay,
                                  region: SnapRegion?, movementConfirmed: Bool,
                                  generation: Int, retries: Int, until deadline: DispatchTime, timeout: Float = 0.045) {
        guard generation == focusGeneration, let native = nativeDrag, native.token == token,
              native.revision == displayState.withLock({ $0.revision }), permissionAvailable()
        else { clearDrag(token); return }
        let answers = AppAnswers(timeout: timeout)
        if let serverFrame = windowServerFrame(native.number, pid: native.pid),
           movementConfirmed || native.gesture.hasMoved(window: serverFrame, pointer: point),
           let (window, actual) = windowForDrag(server: (native.pid, serverFrame), deadline: .now() + .milliseconds(150 + Int(timeout * 1000)),
                                                answers: answers) {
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
                self.finishNativeDrop(token, at: point, display: display, region: region, movementConfirmed: movementConfirmed,
                                      generation: generation, retries: retries - 1, until: deadline, timeout: timeout)
            }
        } else if answers.isMissing, DispatchTime.now() < deadline {
            queue.asyncAfter(deadline: .now() + .milliseconds(20)) {
                self.finishNativeDrop(token, at: point, display: display, region: region, movementConfirmed: movementConfirmed,
                                      generation: generation, retries: 0, until: deadline, timeout: 0.15)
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
            if let zone = stacks.zone(of: member.id) { rememberDraggedOut(drag.window, from: zone) }
            remove(member.id, reason: "dragged out of its zone by the user")
            // Already at its earlier size since the drag began (Restore size when dragged): left where it was dropped.
            guard !restoredDrags.contains(drag.token) else { return }
            bring(drag.window, from: frame, to: drag.gesture.restoredFrame(size: member.restoreSize, at: point, in: display.usableBounds),
                  interactive: true)
        }
    }

    /// The drag ends without a drop. `released`: where the button came up, when that is why.
    func cancelDrag(_ token: UUID, released: CGPoint? = nil) {
        queue.async {
            if self.nativeDrag?.token == token { self.nativeDrag?.released = released }
            if self.heldPress == token { self.heldPress = nil }
            if self.edgeResize?.token == token {
                self.applyEdgeResize(token, pointer: self.edgeResize?.start ?? .zero, finished: true, cancelled: true)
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

    /// The stacked window of app `pid` at `frame` whose edge was grabbed at `point`, when a divider goes with that edge.
    ///
    /// Known from the stacks alone. The app is asked only when several of its windows lie at that frame, and does not have
    /// to answer: the same press often brings it to the front, and until it is there it may be too busy.
    func grabbedEdge(at point: CGPoint, pid: pid_t, number: CGWindowID, frame: CGRect, token: UUID, revision: Int,
                     motionRevision: Int) -> EdgeResize? {
        guard let display = settledDisplays.first(where: { $0.usableBounds.contains(point) }),
              let layout = settledLayouts?.layout(for: display.id) else { return nil }
        func missed(_ why: String) -> EdgeResize? {
            log.notice("Edge: a resize of pid \(pid, privacy: .public)'s window at \(Self.text(frame), privacy: .public) moves no divider: \(why, privacy: .public)")
            return nil
        }
        let stacked = windows.filter { $0.value.pid == pid }.keys.compactMap { id in
            stacks.member(id).flatMap { member in stacks.zone(of: id).map { (member: member, zone: $0) } }
        }.filter { $0.zone.display == display.id }
        guard !stacked.isEmpty else { return nil }
        var there = stacked.filter { $0.member.frame.matchesWindowFrame(frame) }
        if there.isEmpty {
            // Not at an edge at all: a press inside a window that isn't stacked.
            guard !frame.insetBy(dx: 8, dy: 8).contains(point) else { return nil }
            // It may have moved a moment ago, and its stack doesn't know yet.
            there = stacked.filter { entry in
                windows[entry.member.id].flatMap { readFrame(of: $0, timeout: 0.03) }?.matchesWindowFrame(frame) == true
                    && reconcile(entry.member.id) != nil
            }
            guard !there.isEmpty else { return missed("none of its \(stacked.count) stacked windows is known to be there") }
        }
        let edges = there.compactMap { candidate -> (member: WindowStacks.Member, zone: ZoneID, edge: WindowLayout.SharedEdge)? in
            guard let zone = layout.region(candidate.zone, in: display.usableBounds)?.frame,
                  let edge = layout.sharedEdge(at: point, of: frame, zone: candidate.zone.keys, in: display.usableBounds,
                                               inset: stackFrame(candidate.zone, zoneFrame: zone).minY - zone.minY) else { return nil }
            return (candidate.member, candidate.zone, edge)
        }
        guard !edges.isEmpty else { return nil }
        let usable = edges.filter { !$0.member.isResized && !pendingRecovery.contains($0.member.id) }
        guard var chosen = usable.first else { return missed("it is out of rotation or waiting to be placed") }
        var isCertain = usable.count == 1
        if !isCertain {
            let answer = windowForDrag(server: (pid, frame), deadline: .now() + .milliseconds(85)).flatMap { id(for: $0.0) }
            if let known = usable.first(where: { $0.member.id == answer }) {
                chosen = known
                isCertain = true
            } else if let front = usable.first(where: { stacks.selectedWindow(in: $0.zone) == $0.member.id }) {
                // Most likely the one in front of its stack. Asked again once it has moved (`applyEdgeResize`).
                chosen = front
            }
        }
        return EdgeResize(token: token, revision: revision, motionRevision: motionRevision, start: point, id: chosen.member.id,
                          zone: chosen.zone, edge: chosen.edge, original: frame, number: number, layoutID: layout.id,
                          isCertain: isCertain)
    }

    func clearDrag(_ token: UUID) {
        restoredDrags.remove(token)
        // The user dragged these windows: a window dragged out of its zone leaves its stack.
        if let native = nativeDrag, native.token == token {
            nativeDrag = nil
            let now = windowServerFrame(native.number, pid: native.pid)
            let dragged = windows.keys.filter { nativeDragMatches(native, id: $0) }
            // Several of its app can have lain there: the one that is where the dragged window is now.
            let resized = dragged.count == 1 ? dragged.first : now.flatMap { frame in
                dragged.first { windows[$0].flatMap { readFrame(of: $0, timeout: 0.1) }?.matchesWindowFrame(frame) == true }
            }
            let pull = native.released.map { EdgePull(start: native.gesture.start, end: $0) }
            for id in dragged {
                if id == resized, let now, let pull, takeDividersAlong(id, from: native.gesture.frame, to: now, pull: pull) { continue }
                reconcileMovedByUser(id)
            }
            // Ended without a release seen here (cancelled, or replaced by a new press).
            if nativeDragReleased != token { coverAfterPress(native.pid) }
        }
        guard let drag = dragTarget, drag.token == token else { return }
        dragTarget = nil
        if let id = id(for: drag.window) { reconcileMovedByUser(id) }
        coverAfterPress(drag.window.pid)
    }

    /// The user resized a stacked window from `before` to `after` without a divider going along: by a corner, with the right
    /// button from anywhere in it, or by an edge that wasn't recognized. The dividers its zone ends on at the edges that moved
    /// go there now, and every window beside them is fitted. Returns false when there is no such divider, or when the window
    /// was made so much smaller in another direction that it doesn't belong to its zone any more.
    /// - Parameter pull: the pull at its own edge or corner that did it. Without one, the change is known to be the user's.
    func takeDividersAlong(_ id: WindowID, from before: CGRect, to after: CGRect, pull: EdgePull? = nil) -> Bool {
        // Whatever size it was asked for before, the user sizes it now.
        if let window = windows[id], pull?.resized(from: before, to: after) == true { following[key(window)] = nil }
        guard !before.matchesWindowFrame(after), displaysAreReady, permissionAvailable(),
              let window = windows[id], following[key(window)] == nil, !pendingRecovery.contains(id),
              stacks.member(id)?.isResized == false, let zone = stacks.zone(of: id), let place = zonePlace(zone),
              let start = settledLayouts else { return false }
        let display = place.display, usable = display.usableBounds
        let inset = stackFrame(zone, zoneFrame: place.frame).minY - place.frame.minY
        let resized = start.layout(for: display.id).dividersResized(zone: zone.keys, from: before, to: after, pull: pull,
                                                                    in: usable, inset: inset)
        guard !resized.isEmpty else {
            // It was in its place, so the last drag of a divider has left nothing to check about it. Smaller now, it keeps the size the user
            // gave it, also when the windows behind it are fitted in a moment.
            let room = stackFrame(zone, zoneFrame: place.frame)
            if pull?.resized(from: before, to: after) != false, room.insetBy(dx: -2, dy: -2).contains(after),
               before.matchesWindowFrame(fittedFrame(for: id, zone: room, within: place.frame, on: display)) {
                endDragChecks(of: id)
                sizedSinceDrag[id] = (lastLinkedResize, room)
            }
            return false
        }
        let wanted = resized.reduce(start) { $0.resizing(display: display.id, divider: $1.divider, fraction: $1.fraction)?.0 ?? $0 }
        guard let whole = wanted.layout(for: display.id).region(zone, in: usable)?.frame,
              !StackFrames.leavesByShrinking(after, placed: stackFrame(zone, zoneFrame: whole), zone: whole,
                                             maximum: CGSize(width: CGFloat.infinity, height: CGFloat.infinity)) else { return false }
        let revision = displayState.withLock { $0.revision }
        commandDisplayRevision = revision
        dragStepRequests.withLock { $0 += 1 }
        var current = start
        for (divider, fraction) in resized {
            // A second try when a window turns out to be at its smallest size: as far as it allows.
            for _ in 0..<2 {
                let fits = feasibleFraction(fraction, display: display.id, divider: divider, from: current, displays: settledDisplays)
                guard let (next, _) = current.resizing(display: display.id, divider: divider, fraction: fits) else { break }
                let result = applyLinkedResize(from: current, to: next, displays: settledDisplays, revision: revision, nativeSource: id, isOver: true)
                if result == .refused { continue }
                guard result == .applied else { break }
                lastDividerDrag = (display.id, divider)
                current = next
                break
            }
        }
        guard current != start else {
            // What the last drag left is still to be fitted.
            fitDragCatchUp()
            return false
        }
        // One change of the layout, also for a corner that moved two dividers.
        let settled = dividerSettled, end = current
        DispatchQueue.main.async { settled?(start, end, display.id, end.layout(for: display.id)) }
        log.notice("Edge: pid \(window.pid, privacy: .public)'s window in \(zone.keys.joined(separator: "+"), privacy: .public) was resized to \(Self.text(after), privacy: .public); the divider beside it went along afterwards")
        fitExactly(id, from: after)
        fitDragCatchUp()
        return true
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
