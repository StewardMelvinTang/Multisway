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
    /// Where the pointer is, and the frame for it. The window gets that as soon as its app is free.
    var point: CGPoint
    var wanted: CGRect
    /// What the window shows against what it was asked for, and its smallest size when it turns out to have reached it: it
    /// isn't asked for less then, or its other edge would move away from its place.
    var watch: DragSizeWatch
    var smallest = PointerResize.minimumSize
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
            guard let (window, _, original) = held else { return }
            if let previous = self.dragTarget { self.clearDrag(previous.token) }
            if let previous = self.nativeDrag { self.clearDrag(previous.token) }
            self.focusGeneration += 1
            // Whatever size it was asked for before, the user sizes it now.
            self.following[self.key(window)] = nil
            let bounds = self.settledDisplays.first { $0.usableBounds.contains(point) }?.usableBounds
            var target = PointerResizeTarget(token: token, revision: revision, window: window,
                                             grab: PointerResize(start: point, frame: original), bounds: bounds, point: point, wanted: original,
                                             watch: DragSizeWatch(size: original.size, at: ProcessInfo.processInfo.systemUptime))
            if let known = self.id(for: window).flatMap(self.limit)?.minimum { target.keep(atLeast: known) }
            self.pointerResize = target
            accepted = true
        }
    }

    func resizePointerWindow(_ token: UUID, to point: CGPoint,
                             completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            let isUnderWay = self.pointerResize?.token == token
            if isUnderWay {
                self.pointerResize?.point = point
                self.resizeToPointer()
            }
            MainLoop.run { completion(isUnderWay) }
        }
    }

    private func resizeToPointer() {
        guard var target = pointerResize, target.revision == displayState.withLock({ $0.revision }), permissionAvailable() else { return }
        let frame = target.grab.resizedFrame(at: target.point, minimum: target.smallest, within: target.bounds)
        target.wanted = frame
        pointerResize = target
        commandDisplayRevision = target.revision
        resize(target.window, to: frame, in: target.bounds ?? .infinite) { [token = target.token] size, wasSilent, time in
            guard var target = self.pointerResize, target.token == token else { return }
            if wasSilent { target.watch.restart(size: size, at: time) }
            // Smaller than its smallest size known from before: the app has other limits now.
            if size.width < target.smallest.width - 2 || size.height < target.smallest.height - 2 {
                target.smallest = PointerResize.minimumSize
            }
            let least = target.watch.observe(size, asked: frame.size, at: time)
            if let least { target.keep(atLeast: least) }
            self.pointerResize = target
            if least != nil { self.resizeToPointer() }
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
            // A busy app may not have been asked for all yet, and a slow one may still show an earlier size than the last one.
            let shown = self.readFrame(of: window)
            let isThere = self.sendFrame(goal, to: window, from: shown ?? .zero, in: target.bounds ?? .infinite, patience: 0.065) {
                self.displaysAreCurrent && self.permissionAvailable()
            }
            guard let id = self.id(for: window) else {
                if !isThere || self.isUnanswered(window) { self.follow(window, to: goal, from: shown?.size) }
                return
            }
            if cancelled, self.stacks.member(id)?.isResized == false, let zone = self.stacks.zone(of: id), let place = self.zonePlace(zone) {
                // Back where it was, so it stays in its stack, however long it takes to get there.
                self.follow(id, to: goal, from: shown?.size, in: zone, zoneFrame: place.frame, on: place.display)
            } else if cancelled || !self.takeDividersAlong(id, by: target, from: shown?.size) {
                // Nobody follows it, so it goes all the way now.
                if !isThere { _ = self.setPosition(goal.origin, of: window) }
                _ = self.reconcile(id)
            }
            self.notifyStackChanged()
        }
    }

    /// The dividers beside a stacked window go to the edges it was dragged to, or to those of the size it keeps instead: that
    /// is known when it has come to rest. Returns false when there is nothing to wait for or to move.
    private func takeDividersAlong(_ id: WindowID, by target: PointerResizeTarget, from before: CGSize?) -> Bool {
        let window = target.window, goal = target.wanted
        guard stacks.member(id)?.isResized == false, let zone = stacks.zone(of: id) else { return false }
        let seen = settledFrame(of: window, interactive: true, matching: { $0.matchesWindowFrame(goal) })
        if seen?.matchesWindowFrame(goal) == true { return takeDividersAlong(id, from: target.grab.frame, to: goal) }
        follow(window, to: goal, from: before, resized: .init(grab: target.grab, watch: target.watch),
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
