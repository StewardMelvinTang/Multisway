import AppKit
@preconcurrency import ApplicationServices
import os

/// A resize from anywhere in progress: the window, where the pointer went down and which edges move.
struct PointerResizeTarget {
    let token: UUID
    let revision: Int
    let window: WindowController.Window
    let grab: PointerResize
    /// The usable area of the display the window is on; moving edges stop there.
    let bounds: CGRect?
    let number: CGWindowID
    /// The frame last written, so each step writes only what changed.
    var lastFrame: CGRect
    /// The frame for the pointer. Not written yet while the app is busy.
    var wanted: CGRect
    /// What the window shows against what it was asked for, and its smallest size when it turns out to have reached it: it
    /// isn't asked for less then, or its other edge would move away from its place.
    var watch: DragSizeWatch
    var smallest = PointerResize.minimumSize
    /// Its app was too busy for the last step. Its size says nothing until it has answered again.
    var wasBusy = false
}

// Resize from anywhere: hold the move-from-anywhere keys and drag inside a window with the right mouse
// button. `PointerResizeMonitor` owns the event tap; the Accessibility work happens here, on `queue`.
// The window is resized live. When the button comes up, the dividers beside a snapped window go to its new edges
// (`takeDividersAlong`), as after a pull at its own corner.
extension WindowController {
    func beginPointerResize(_ token: UUID, at point: CGPoint, windowNumber: CGWindowID?, patience: TimeInterval,
                            completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        let revision = displayState.withLock {
            $0.inputRevision += 1
            return $0.revision
        }
        findHeldWindow(token, at: point, windowNumber: windowNumber, patience: patience, revision: revision,
                       settable: kAXSizeAttribute) { held in
            var accepted = false
            defer {
                let result = accepted
                MainLoop.run { completion(result) }
            }
            guard let (window, number, original) = held else { return }
            if let previous = self.dragTarget { self.clearDrag(previous.token) }
            if let previous = self.nativeDrag { self.clearDrag(previous.token) }
            self.focusGeneration += 1
            _ = AXUIElementSetMessagingTimeout(window.element, 0.075)
            // Whatever size it was asked for before, the user sizes it now.
            self.following[self.key(window)] = nil
            let bounds = self.settledDisplays.first { $0.usableBounds.contains(point) }?.usableBounds
            var target = PointerResizeTarget(token: token, revision: revision, window: window,
                                             grab: PointerResize(start: point, frame: original), bounds: bounds, number: number,
                                             lastFrame: original, wanted: original,
                                             watch: DragSizeWatch(size: original.size, at: ProcessInfo.processInfo.systemUptime))
            if let known = self.id(for: window).flatMap(self.limit)?.minimum { target.keep(atLeast: known) }
            self.pointerResize = target
            accepted = true
        }
    }

    func resizePointerWindow(_ token: UUID, to point: CGPoint,
                             completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            var written = false
            defer {
                let result = written
                MainLoop.run { completion(result) }
            }
            guard var target = self.pointerResize, target.token == token,
                  target.revision == self.displayState.withLock({ $0.revision }), self.permissionAvailable() else { return }
            var frame = target.grab.resizedFrame(at: point, minimum: target.smallest, within: target.bounds)
            target.wanted = frame
            guard !self.isBusy(target.window) else {
                target.wasBusy = true
                self.pointerResize = target
                written = true
                return
            }
            if let shown = self.windowServerFrame(target.number, pid: target.window.pid)?.size {
                let now = ProcessInfo.processInfo.systemUptime
                if target.wasBusy { target.watch.restart(size: shown, at: now) }
                target.wasBusy = false
                if shown.width < target.smallest.width - 2 || shown.height < target.smallest.height - 2 {
                    target.smallest = PointerResize.minimumSize
                }
                if let least = target.watch.observe(shown, asked: frame.size, at: now) {
                    target.keep(atLeast: least)
                    frame = target.grab.resizedFrame(at: point, minimum: target.smallest, within: target.bounds)
                    target.wanted = frame
                }
            }
            self.pointerResize = target
            let last = target.lastFrame
            let moves = abs(frame.minX - last.minX) > 0.5 || abs(frame.minY - last.minY) > 0.5
            let resizes = abs(frame.width - last.width) > 0.5 || abs(frame.height - last.height) > 0.5
            guard moves || resizes else { written = true; return }
            // Write so the window overlaps where it is going rather than opening a gap at the fixed edge:
            // a growing window is resized first, a shrinking one moved first.
            let grows = frame.width >= last.width && frame.height >= last.height
            if grows {
                if resizes { written = self.setSize(frame.size, of: target.window) }
                if moves { written = self.setPosition(frame.origin, of: target.window) || written }
            } else {
                if moves { written = self.setPosition(frame.origin, of: target.window) }
                if resizes { written = self.setSize(frame.size, of: target.window) || written }
            }
            target.lastFrame = frame
            self.pointerResize = target
        }
    }

    /// Ends the resize. `cancelled` (Escape) puts the window back at the frame it had when it was grabbed.
    func finishPointerResize(_ token: UUID, cancelled: Bool) {
        queue.async {
            if self.heldPress == token { self.heldPress = nil }
            guard let target = self.pointerResize, target.token == token else { return }
            self.pointerResize = nil
            self.commandDisplayRevision = target.revision
            let window = target.window, goal = cancelled ? target.grab.frame : target.wanted
            if self.displaysAreCurrent, self.permissionAvailable() {
                // From the size it was asked for last: a slow app may not show it yet, and a busy one hasn't been asked for all.
                _ = self.submitInteractiveFrame(goal, of: window, from: target.lastFrame, canMove: true, canResize: true)
            }
            guard let id = self.id(for: window) else {
                if self.isUnanswered(window) { self.follow(window, to: goal, from: target.lastFrame.size) }
                return
            }
            if cancelled, self.stacks.member(id)?.isResized == false, let zone = self.stacks.zone(of: id), let place = self.zonePlace(zone) {
                // Back where it was, so it stays in its stack, however long it takes to get there.
                self.follow(id, to: goal, from: target.lastFrame.size, in: zone, zoneFrame: place.frame, on: place.display)
            } else if cancelled || !self.takeDividersAlong(id, by: target) {
                _ = self.reconcile(id)
            }
            self.notifyStackChanged()
        }
    }

    /// The dividers beside a stacked window go to the edges it was dragged to, or to those of the size it keeps instead: that
    /// is known when it has come to rest. Returns false when there is nothing to wait for or to move.
    private func takeDividersAlong(_ id: WindowID, by target: PointerResizeTarget) -> Bool {
        let window = target.window, goal = target.wanted
        guard stacks.member(id)?.isResized == false, let zone = stacks.zone(of: id) else { return false }
        let seen = settledFrame(of: window, interactive: true, matching: { $0.matchesWindowFrame(goal) })
        if seen?.matchesWindowFrame(goal) == true { return takeDividersAlong(id, from: target.grab.frame, to: goal) }
        follow(window, to: goal, from: target.lastFrame.size, resized: .init(grab: target.grab, watch: target.watch),
               place: .init(id: id, zone: zone, room: goal, minimumOnly: true, note: nil))
        return true
    }
}

extension PointerResizeTarget {
    mutating func keep(atLeast size: CGSize) {
        smallest = CGSize(width: min(max(smallest.width, size.width), grab.frame.width),
                          height: min(max(smallest.height, size.height), grab.frame.height))
    }
}
