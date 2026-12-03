import AppKit
import OSLog

/// Ends a trackpad drag when the fingers leave the trackpad.
///
/// With three-finger drag (and tap-to-drag), macOS keeps the button "down" for a while after the
/// fingers lift, in case they come back to carry on, and only then sends the mouse-up. A drop onto a
/// zone waits for that mouse-up, so the snap lagged up to a second or two behind the release.
///
/// While a drag is in progress, this watches the trackpad's touches (gesture events, which carry no
/// pointer or key data) and calls `onRelease` once no finger has touched the trackpad for `grace`.
/// Putting a finger back within `grace` carries on the drag as before. A drag made with a mouse
/// produces no touches, so nothing happens. The tap exists only between `start` and `stop`.
@MainActor
final class TouchReleaseWatcher {
    /// Long enough to put the fingers back down to continue, short enough that the drop feels immediate.
    static let grace: TimeInterval = 0.15
    /// Marks the mouse-up this posts, so Multisway's own taps can tell it from a real one.
    static let releaseTag: Int64 = 0x4d535741595455

    private let log = Logger(subsystem: "com.multisway.app", category: "TouchRelease")
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var sawTouch = false
    private var timer: DispatchWorkItem?
    private var onRelease: (() -> Void)?

    var isWatching: Bool { tap != nil }

    func start(onRelease: @escaping () -> Void) {
        self.onRelease = onRelease
        guard tap == nil else { return }
        let mask = CGEventMask(1) << CGEventMask(NSEvent.EventType.gesture.rawValue)
        let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            nonisolated(unsafe) let event = event
            MainActor.assumeIsolated {
                EventAccess.received("TouchRelease", type)
                let watcher = Unmanaged<TouchReleaseWatcher>.fromOpaque(context).takeUnretainedValue()
                watcher.receive(type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        EventAccess.tapCreated("TouchRelease", listenOnly: true, tap: created)
        guard let tap = created, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            log.error("Could not watch trackpad touches")
            return
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        timer?.cancel()
        timer = nil
        onRelease = nil
        sawTouch = false
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
    }

    /// Ends the drag for the app being dragged (and the window server) at `point`, as a real mouse-up
    /// would. The real one that macOS sends later then arrives with no drag to end.
    static func postMouseUp(at point: CGPoint, flags: CGEventFlags) {
        guard let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point,
                               mouseButton: .left) else { return }
        up.flags = flags
        up.setIntegerValueField(.eventSourceUserData, value: releaseTag)
        EventAccess.posting("TouchRelease mouse-up", .leftMouseUp, to: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func receive(_ type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard let gesture = NSEvent(cgEvent: event), gesture.type == .gesture else { return }
        let touching = gesture.touches(matching: .touching, in: nil).count
        if touching > 0 {
            sawTouch = true
            timer?.cancel()
            timer = nil
            return
        }
        guard sawTouch, timer == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.timer != nil else { return }
            self.timer = nil
            let release = self.onRelease
            self.log.info("Fingers left the trackpad; ending the drag")
            release?()
        }
        timer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.grace, execute: work)
    }
}
