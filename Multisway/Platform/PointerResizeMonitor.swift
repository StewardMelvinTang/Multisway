import AppKit
import Carbon
import OSLog

/// Resize from anywhere: with the move-from-anywhere keys held (`PointerMoveChord`), a right-button
/// drag inside a window resizes it from the edge or corner nearest the grab (`PointerResize`).
/// Escape puts the window back (`DragKeys`). The tap is installed only while the setting is on.
///
/// The right-button events of a claimed gesture are held back while the window is looked up. If no
/// window can be resized there (an app the user left alone, a fixed-size window, Multisway's own
/// panels), they are replayed unchanged, so the app still gets its right-click.
@MainActor
final class PointerResizeMonitor {
    private struct Pending {
        let token: UUID
        var events: [CGEvent]
        var latest: CGPoint?
        var released = false
    }

    private static let replayTag: Int64 = 0x4d535741595253
    private let log = Logger(subsystem: "com.multisway.app", category: "PointerResize")
    private let windows: WindowController
    private let onEnd: () -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var chord = PointerMoveChord.defaultChord
    private var allowed = false
    private var pending: Pending? { didSet { listenForKeys() } }
    private var active: UUID? { didSet { listenForKeys() } }
    private var ownsButton = false
    private var latestPoint: CGPoint?
    private var resizeInFlight = false
    private lazy var keys = DragKeys("PointerResize keys") { [weak self] key, _ in
        guard key == kVK_Escape, let self else { return false }
        self.cancel()
        return true
    }

    init(windows: WindowController, onEnd: @escaping () -> Void) {
        self.windows = windows
        self.onEnd = onEnd
    }

    var isResizing: Bool { active != nil }

    func refresh(active: Bool) {
        let newChord = UserDefaults.standard.string(forKey: PointerMoveChord.chordKey)
            .flatMap(PointerMoveChord.init(rawValue:)) ?? .defaultChord
        allowed = active && PointerResizePreference.enabled && AccessibilityPermission.isGranted
        if !allowed || newChord != chord { cancel() }
        chord = newChord
        if allowed {
            if tap.map({ CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) }) != true {
                removeTap()
                install()
            }
        } else if !ownsButton {
            removeTap()
        }
    }

    /// Stops any resize in progress and puts the window back.
    func cancel() {
        if let pending { reject(pending.token) }
        if let active {
            windows.finishPointerResize(active, cancelled: true)
            self.active = nil
            latestPoint = nil
            onEnd()
        }
    }

    func stop() {
        allowed = false
        cancel()
        ownsButton = false
        removeTap()
    }

    /// The keyboard matters only while a window is grabbed.
    private func listenForKeys() {
        keys.isOn = pending != nil || active != nil
    }

    private func install() {
        let types: [CGEventType] = [.rightMouseDown, .rightMouseDragged, .rightMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            // This callback runs on the main run loop installed below.
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated {
                EventAccess.received("PointerResize", type)
                EventAccess.answered("PointerResize", type, event)
                let monitor = Unmanaged<PointerResizeMonitor>.fromOpaque(context).takeUnretainedValue()
                return monitor.consume(type, event: event)
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        EventAccess.tapCreated("PointerResize", listenOnly: false, tap: created)
        guard let tap = created, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            log.error("Could not install the resize-from-anywhere event tap")
            return
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func removeTap() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
    }

    private func consume(_ type: CGEventType, event: CGEvent) -> Bool {
        if event.getIntegerValueField(.eventSourceUserData) == Self.replayTag {
            EventAccess.postArrived("PointerResize replay", seenBy: "PointerResize", type)
            return false
        }
        let point = event.location
        switch type {
        case .tapDisabledByTimeout:
            EventAccess.timedOut("PointerResize")
            cancel()
            if allowed || ownsButton, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .tapDisabledByUserInput:
            stop()
            return false
        case .rightMouseDown:
            if pending != nil || active != nil { cancel() }
            ownsButton = false
            guard allowed, chord.matches(event.flags), AccessibilityPermission.isGranted, let sample = event.copy(),
                  WindowDisplay.connected.contains(where: { $0.usableBounds.contains(point) }) else { return false }
            begin(sample, at: point, windowNumber: pressedWindow(at: point))
            return true
        case .rightMouseDragged:
            guard ownsButton else { return false }
            if pending != nil {
                if let copy = event.copy() { pending?.events.append(copy) }
                pending?.latest = point
            } else if active != nil {
                latestPoint = point
                flush()
            }
            return true
        case .rightMouseUp:
            guard ownsButton else { return false }
            if pending != nil {
                if let copy = event.copy() { pending?.events.append(copy) }
                pending?.released = true
                return true
            }
            ownsButton = false
            finish(at: point)
            if !allowed { removeTap() }
            return true
        default:
            return false
        }
    }

    private func begin(_ sample: CGEvent, at point: CGPoint, windowNumber: CGWindowID?) {
        let token = UUID()
        pending = Pending(token: token, events: [sample])
        ownsButton = true
        windows.beginPointerResize(token, at: point, windowNumber: windowNumber) { [weak self] accepted in
            guard let self, let current = self.pending, current.token == token else { return }
            guard accepted else { self.reject(token); return }
            // Before `pending` goes, so the keys stay on.
            self.active = token
            self.pending = nil
            if let latest = current.latest {
                self.latestPoint = latest
                self.flush()
            }
            if current.released {
                self.ownsButton = false
                self.finish(at: current.latest ?? point)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(180)) { [weak self] in
            self?.reject(token)
        }
    }

    /// Gives the held-back events to the app, as if Multisway had not been there.
    private func reject(_ token: UUID) {
        guard let current = pending, current.token == token else { return }
        pending = nil
        // A late acceptance on the worker is cleared by this, which is queued after it.
        windows.finishPointerResize(token, cancelled: false)
        // If the button is still down, its remaining events now pass through untouched.
        ownsButton = false
        for event in current.events {
            event.setIntegerValueField(.eventSourceUserData, value: Self.replayTag)
            EventAccess.posting("PointerResize replay", event.type, to: .cgSessionEventTap)
            event.post(tap: .cgSessionEventTap)
        }
    }

    private func flush() {
        guard !resizeInFlight, let token = active, let point = latestPoint else { return }
        latestPoint = nil
        resizeInFlight = true
        windows.resizePointerWindow(token, to: point) { [weak self] _ in
            guard let self else { return }
            self.resizeInFlight = false
            self.flush()
        }
    }

    private func finish(at point: CGPoint) {
        guard let token = active else { return }
        // Write the final position, then end the resize. The worker runs both in order, after any
        // write still in flight.
        windows.resizePointerWindow(token, to: point) { _ in }
        latestPoint = nil
        active = nil
        windows.finishPointerResize(token, cancelled: false)
        onEnd()
    }
}
