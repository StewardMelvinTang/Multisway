import AppKit
import Carbon
import OSLog

/// The window a press at `point` (Quartz coordinates) lands on, asked of macOS: overlays that let clicks through are
/// looked through, whatever their layer; menus and panels that take clicks are not. Asked at the press, while a menu
/// is still open. The event's own window fields are often unset at a session tap, and one of them names a
/// click-through overlay. A window-server lookup: about 0.03 ms (0.1 ms at worst, a few on the first call).
@MainActor
func pressedWindow(at point: CGPoint) -> CGWindowID? {
    guard let top = NSScreen.screens.first?.frame.maxY else { return nil }
    let number = NSWindow.windowNumber(at: NSPoint(x: point.x, y: top - point.y), belowWindowWithWindowNumber: 0)
    return number > 0 ? CGWindowID(exactly: number) : nil
}

@MainActor
final class PointerMoveMonitor {
    private struct Gesture {
        let token: UUID
        let start: CGPoint
        let displays: [WindowDisplay]
        let layout: DisplayLayouts
        var pointer: CGPoint
        var selection = DragSnapSelection()
        var highlightedRegion: SnapRegion?
        var moved = false
        var nextPermissionCheck = 0.0
    }

    private struct PendingGrab {
        let token: UUID
        let down: CGEvent?
        var drag: CGEvent?
        var up: CGEvent?
        var releaseFlags: CGEventFlags = []
        var flags: CGEventFlags
    }

    private static let replayTag: Int64 = 0x4d535741595052
    private let log = Logger(subsystem: "com.multisway.app", category: "PointerMove")
    private var pendingGrab: PendingGrab?
    private var failedMoves = 0
    private let windows: WindowController
    private let layout: () -> DisplayLayouts
    private let preview: (SnapRegion?) -> Void
    private let onGrab: () -> Void
    private let onEnd: () -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var chord = PointerMoveChord.defaultChord
    private var allowed = false
    private var gesture: Gesture?
    private var ownsButton = false
    private var ownsReturn = false
    private var forwardsMouseUp = false
    private var firstDragOrigin: (point: CGPoint, window: CGWindowID?)?
    private var sawDrag = false
    private var latestPoint: CGPoint?
    private var moveInFlight = false
    private let touches = TouchReleaseWatcher()

    init(windows: WindowController, layout: @escaping () -> DisplayLayouts,
         preview: @escaping (SnapRegion?) -> Void, onGrab: @escaping () -> Void,
         onEnd: @escaping () -> Void) {
        self.windows = windows
        self.layout = layout
        self.preview = preview
        self.onGrab = onGrab
        self.onEnd = onEnd
    }

    var isMoving: Bool { gesture != nil }

    func refresh(active: Bool) {
        let defaults = UserDefaults.standard
        let newChord = defaults.string(forKey: PointerMoveChord.chordKey)
            .flatMap(PointerMoveChord.init(rawValue:)) ?? .defaultChord
        allowed = active && defaults.bool(forKey: PointerMoveChord.enabledKey) && AccessibilityPermission.isGranted
        if !allowed || newChord != chord { cancel() }
        chord = newChord
        if allowed {
            if tap.map({ CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) }) != true {
                removeTap()
                install()
            }
        } else if !ownsButton && !ownsReturn {
            removeTap()
        }
    }

    func cancel() {
        if let pendingGrab { windows.cancelDrag(pendingGrab.token) }
        if let up = pendingGrab?.up {
            if forwardsMouseUp { replay(up) }
            ownsButton = false
            forwardsMouseUp = false
        }
        pendingGrab = nil
        if let gesture { windows.cancelPointerMove(gesture.token) }
        clearGesture()
    }

    func stop() {
        allowed = false
        cancel()
        ownsButton = false
        ownsReturn = false
        removeTap()
    }

    private func clearGesture() {
        guard gesture != nil else { return }
        gesture = nil
        touches.stop()
        latestPoint = nil
        preview(nil)
        onEnd()
    }

    private func install() {
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged, .keyDown, .keyUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            // This callback runs on the main run loop installed below.
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated {
                EventAccess.received("PointerMove", type)
                EventAccess.answered("PointerMove", type, event)
                let monitor = Unmanaged<PointerMoveMonitor>.fromOpaque(context).takeUnretainedValue()
                return monitor.consume(type, event: event)
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        EventAccess.tapCreated("PointerMove", listenOnly: false, tap: created)
        guard let tap = created, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            log.error("Could not install the move-from-anywhere event tap")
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
        let tag = event.getIntegerValueField(.eventSourceUserData)
        // Events Multisway posts itself go to the app untouched.
        if tag == Self.replayTag || tag == TouchReleaseWatcher.releaseTag {
            EventAccess.postArrived(tag == Self.replayTag ? "PointerMove replay" : "TouchRelease mouse-up", seenBy: "PointerMove", type)
            return false
        }
        let point = event.location
        let flags = event.flags
        switch type {
        case .tapDisabledByTimeout:
            EventAccess.timedOut("PointerMove")
            cancel()
            if (allowed || ownsButton || ownsReturn), let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .tapDisabledByUserInput:
            stop()
            return false
        case .leftMouseDown:
            if let pendingGrab { rejectGrab(pendingGrab.token) }
            if ownsButton { cancel(); ownsButton = false }
            sawDrag = false
            firstDragOrigin = (point, pressedWindow(at: point))
            guard allowed else {
                if !ownsReturn { removeTap() }
                return false
            }
            guard chord.matches(flags) else { return false }
            return beginGrab(event, at: point, windowNumber: firstDragOrigin?.window, includesMouseDown: true)
        case .leftMouseDragged:
            if !ownsButton {
                // Trackpad drags can report the modifier on the first drag sample
                // even when the preceding mouse-down wasn't claimed.
                guard !sawDrag else { return false }
                sawDrag = true
                guard allowed, chord.matches(flags) else { return false }
                return beginGrab(event, at: firstDragOrigin?.point ?? point,
                                 windowNumber: firstDragOrigin?.window ?? pressedWindow(at: firstDragOrigin?.point ?? point),
                                 includesMouseDown: false)
            }
            if pendingGrab != nil {
                pendingGrab?.drag = event.copy()
                pendingGrab?.flags = flags
            } else {
                update(at: point, flags: flags)
            }
            return true
        case .leftMouseUp:
            firstDragOrigin = nil
            sawDrag = false
            guard ownsButton else { return false }
            var releaseFlags = flags
            if CGEventSource.flagsState(.combinedSessionState).contains(.maskShift) {
                releaseFlags.insert(.maskShift)
            }
            if pendingGrab != nil {
                pendingGrab?.up = event.copy()
                pendingGrab?.releaseFlags = releaseFlags
                return true
            }
            let consumed = !forwardsMouseUp
            finish(at: point, flags: releaseFlags)
            ownsButton = false
            forwardsMouseUp = false
            if !allowed && !ownsReturn { removeTap() }
            return consumed
        case .flagsChanged:
            pendingGrab?.flags = flags
            if let pointer = gesture?.pointer { update(at: pointer, flags: flags, move: false) }
            return false
        case .keyDown:
            switch event.getIntegerValueField(.keyboardEventKeycode) {
            case Int64(kVK_Escape):
                guard gesture != nil || pendingGrab != nil else { return false }
                cancel()
            case Int64(kVK_Return):
                if ownsReturn { return true }
                guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
                      let pointer = gesture?.pointer,
                      finish(at: pointer, flags: flags, confirmingPreview: true) else { return false }
                // Finish clears the gesture. The tap still owns the mouse sequence
                // until macOS sends its real mouse-up.
                ownsReturn = true
            default: return false
            }
            return true
        case .keyUp:
            guard ownsReturn, event.getIntegerValueField(.keyboardEventKeycode) == kVK_Return else { return false }
            ownsReturn = false
            if !allowed && !ownsButton { removeTap() }
            return true
        default: return false
        }
    }

    private func beginGrab(_ event: CGEvent, at point: CGPoint, windowNumber: CGWindowID?,
                           includesMouseDown: Bool) -> Bool {
        guard AccessibilityPermission.isGranted, let sample = event.copy() else { return false }
        let displays = WindowDisplay.connected
        guard displays.contains(where: { $0.usableBounds.contains(point) }) else { return false }
        let token = UUID()
        pendingGrab = PendingGrab(token: token, down: includesMouseDown ? sample : nil,
                                  drag: includesMouseDown ? nil : sample, flags: event.flags)
        ownsButton = true
        forwardsMouseUp = !includesMouseDown
        windows.beginPointerMove(token, at: point, windowNumber: windowNumber) { [weak self] accepted in
            guard let self, let pending = self.pendingGrab, pending.token == token else { return }
            guard accepted else { self.rejectGrab(token); return }
            self.pendingGrab = nil
            self.failedMoves = 0
            self.gesture = Gesture(token: token, start: point, displays: displays,
                                   layout: self.layout(), pointer: point)
            self.onGrab()
            if let drag = pending.drag { self.update(at: drag.location, flags: pending.flags) }
            if let up = pending.up {
                self.finish(at: up.location, flags: pending.releaseFlags)
                if self.forwardsMouseUp { self.replay(up) }
                self.ownsButton = false
                self.forwardsMouseUp = false
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(180)) { [weak self] in
            self?.rejectGrab(token)
        }
        return true
    }

    private func rejectGrab(_ token: UUID) {
        guard let pending = pendingGrab, pending.token == token else { return }
        pendingGrab = nil
        ownsButton = false
        windows.cancelDrag(token)
        forwardsMouseUp = false
        for event in [pending.down, pending.drag, pending.up].compactMap({ $0 }) { replay(event) }
    }

    private func replay(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: Self.replayTag)
        EventAccess.posting("PointerMove replay", event.type, to: .cgSessionEventTap)
        event.post(tap: .cgSessionEventTap)
    }

    private func update(at point: CGPoint, flags: CGEventFlags, move: Bool = true) {
        guard var current = gesture else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= current.nextPermissionCheck {
            guard AccessibilityPermission.isGranted else { allowed = false; cancel(); return }
            current.nextPermissionCheck = now + 0.25
        }
        if move { current.pointer = point }
        if move, !current.moved, hypot(point.x - current.start.x, point.y - current.start.y) >= 4 {
            current.moved = true
        }
        current.highlightedRegion = current.selection.update(at: current.pointer, flags: flags, layout: current.layout,
                                                             displays: current.displays, moving: current.moved)
        gesture = current
        guard current.moved else { return }
        if !touches.isWatching { touches.start { [weak self] in self?.releaseEarly() } }
        preview(current.highlightedRegion)
        if move {
            latestPoint = point
            flush()
        }
    }

    private func flush() {
        guard !moveInFlight, let current = gesture, let point = latestPoint else { return }
        latestPoint = nil
        moveInFlight = true
        windows.movePointerWindow(current.token, to: point) { [weak self] moved in
            guard let self else { return }
            self.moveInFlight = false
            if self.gesture?.token == current.token {
                self.failedMoves = moved ? 0 : self.failedMoves + 1
                if self.failedMoves >= 3 { self.cancel() }
            }
            self.flush()
        }
    }

    /// The fingers left the trackpad during a three-finger (or tap-to-) drag: drop now rather than when
    /// macOS sends its mouse-up. The button stays ours, so that later mouse-up is swallowed.
    private func releaseEarly() {
        guard let current = gesture, ownsButton, pendingGrab == nil,
              CGEventSource.buttonState(.combinedSessionState, button: .left) else { return }
        if forwardsMouseUp {
            // The app saw the mouse-down (a trackpad drag claimed on its first sample); end its click too.
            TouchReleaseWatcher.postMouseUp(at: current.pointer, flags: [])
            forwardsMouseUp = false
        }
        finish(at: current.pointer, flags: CGEventSource.flagsState(.combinedSessionState))
    }

    @discardableResult
    private func finish(at point: CGPoint, flags: CGEventFlags, confirmingPreview: Bool = false) -> Bool {
        guard var current = gesture else { return false }
        if confirmingPreview, (!flags.contains(.maskShift) || current.highlightedRegion == nil) { return false }
        defer { clearGesture() }
        let moved = current.moved || hypot(point.x - current.start.x, point.y - current.start.y) >= 4
        guard moved, AccessibilityPermission.isGranted,
              let display = current.displays.first(where: { $0.bounds.contains(point) })
                  ?? current.displays.first(where: { $0.bounds.contains(current.start) }) else {
            windows.cancelDrag(current.token)
            return false
        }
        let region = confirmingPreview ? current.highlightedRegion : current.selection.update(
            at: point, flags: flags, layout: current.layout, displays: current.displays, moving: moved
        )
        windows.finishPointerMove(current.token, at: point, display: display, region: region)
        return true
    }
}
