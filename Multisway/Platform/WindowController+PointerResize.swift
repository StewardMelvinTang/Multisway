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
    /// The frame last written, so each step writes only what changed.
    var lastFrame: CGRect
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
            self.pointerResize = PointerResizeTarget(token: token, revision: revision, window: window,
                                                     grab: PointerResize(start: point, frame: original),
                                                     bounds: bounds, lastFrame: original)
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
            let frame = target.grab.resizedFrame(at: point, within: target.bounds)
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
            let id = self.id(for: target.window)
            if cancelled, self.displaysAreCurrent, self.permissionAvailable() {
                // From the size it was asked for last: a slow app may not show it yet.
                _ = self.submitInteractiveFrame(target.grab.frame, of: target.window, from: target.lastFrame, canMove: true, canResize: true)
                // Back where it was, so it stays in its stack, however long it takes to get there.
                if let id, self.stacks.member(id)?.isResized == false, let zone = self.stacks.zone(of: id), let place = self.zonePlace(zone) {
                    self.follow(id, to: target.grab.frame, from: target.lastFrame.size, in: zone, zoneFrame: place.frame, on: place.display)
                    self.notifyStackChanged()
                    return
                }
            }
            guard let id else { return }
            // Where the user let go, also when a slow app isn't there yet.
            if cancelled || !self.takeDividersAlong(id, from: target.grab.frame, to: target.lastFrame) { _ = self.reconcile(id) }
            self.notifyStackChanged()
        }
    }
}
