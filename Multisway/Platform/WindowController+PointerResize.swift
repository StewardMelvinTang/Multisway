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
// The window is resized live; a snapped window that ends up a different size leaves stack switching
// until it returns to its zone's frame, exactly as after a native edge resize.
extension WindowController {
    func beginPointerResize(_ token: UUID, at point: CGPoint, windowNumber: CGWindowID?,
                            completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        let deadline = DispatchTime.now() + .milliseconds(165)
        let revision = displayState.withLock {
            $0.inputRevision += 1
            return $0.revision
        }
        queue.async {
            var accepted = false
            defer {
                let result = accepted
                DispatchQueue.main.async { completion(result) }
            }
            guard DispatchTime.now() < deadline, self.displaysAreReady,
                  self.displayState.withLock({ $0.revision == revision }), self.permissionAvailable(),
                  let (_, pid, frame) = self.windowServerHit(at: point, hint: windowNumber), frame.contains(point),
                  !AppExclusions.excludes(pid: pid, .pointerGestures),
                  let (window, original) = self.windowForDrag(server: (pid, frame), deadline: deadline),
                  DispatchTime.now() < deadline else { return }
            var resizable = DarwinBoolean(false)
            guard AXUIElementIsAttributeSettable(window.element, kAXSizeAttribute as CFString, &resizable) == .success,
                  resizable.boolValue else { return }
            if let previous = self.dragTarget { self.clearDrag(previous.token) }
            if let previous = self.nativeDrag { self.clearDrag(previous.token) }
            self.focusGeneration += 1
            _ = AXUIElementSetMessagingTimeout(window.element, 0.075)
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
                DispatchQueue.main.async { completion(result) }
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
            guard let target = self.pointerResize, target.token == token else { return }
            self.pointerResize = nil
            self.commandDisplayRevision = target.revision
            if cancelled, self.displaysAreCurrent, self.permissionAvailable(),
               let current = self.readFrame(of: target.window) {
                _ = self.place(target.window, from: current, at: target.grab.frame, rollback: false)
            }
            if let id = self.id(for: target.window) {
                _ = self.reconcile(id)
                self.notifyStackChanged()
            }
        }
    }
}
