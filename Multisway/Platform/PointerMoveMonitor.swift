import AppKit
import Carbon
import OSLog

// At an early session tap these fields may be unset. The worker can resolve
// the same Quartz point against the on-screen window list in that case.
func mouseWindowNumber(_ event: CGEvent) -> CGWindowID? {
    for field: CGEventField in [.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, .mouseEventWindowUnderMousePointer] {
        let raw = event.getIntegerValueField(field)
        if raw > 0, let number = CGWindowID(exactly: raw) { return number }
    }
    return nil
}

enum PointerMoveChord: String, CaseIterable, Identifiable {
    case optionCommand, controlOption, controlCommand, option

    static let enabledKey = "pointerMoveEnabled"
    static let chordKey = "pointerMoveChord"
    static let defaultChord: Self = .optionCommand

    var id: String { rawValue }

    var label: String {
        switch self {
        case .optionCommand: "Option + Command (⌥⌘)"
        case .controlOption: "Control + Option (⌃⌥)"
        case .controlCommand: "Control + Command (⌃⌘)"
        case .option: "Option (⌥)"
        }
    }

    func matches(_ flags: CGEventFlags) -> Bool {
        let modifiers = flags.intersection([.maskControl, .maskAlternate, .maskCommand])
        switch self {
        case .optionCommand: return modifiers == [.maskAlternate, .maskCommand]
        case .controlOption: return modifiers == [.maskControl, .maskAlternate]
        case .controlCommand: return modifiers == [.maskControl, .maskCommand]
        case .option: return modifiers == .maskAlternate
        }
    }
}

@MainActor
final class PointerMoveMonitor {
    private struct Gesture {
        let token: UUID
        let start: CGPoint
        let displays: [WindowDisplay]
        let layout: DisplayLayouts
        var pointer: CGPoint
        var moved = false
        var nextPermissionCheck = 0.0
    }

    private struct PendingGrab {
        let token: UUID
        let down: CGEvent?
        var drag: CGEvent?
        var up: CGEvent?
        var releaseShifting = false
        var shifting: Bool
    }

    private static let replayTag: Int64 = 0x4d535741595052
    private let log = Logger(subsystem: "com.multisway.app", category: "PointerMove")
    private var pendingGrab: PendingGrab?
    private var failedMoves = 0
    private let windows: WindowController
    private let layout: () -> DisplayLayouts
    private let preview: (WindowLayout.Zone?, String?) -> Void
    private let onGrab: () -> Void
    private let onEnd: () -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var chord = PointerMoveChord.defaultChord
    private var allowed = false
    private var gesture: Gesture?
    private var ownsButton = false
    private var forwardsMouseUp = false
    private var firstDragOrigin: (point: CGPoint, window: CGWindowID?)?
    private var sawDrag = false
    private var latestPoint: CGPoint?
    private var moveInFlight = false

    init(windows: WindowController, layout: @escaping () -> DisplayLayouts,
         preview: @escaping (WindowLayout.Zone?, String?) -> Void, onGrab: @escaping () -> Void,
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
        } else if !ownsButton {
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
        removeTap()
    }

    private func clearGesture() {
        guard gesture != nil else { return }
        gesture = nil
        latestPoint = nil
        preview(nil, nil)
        onEnd()
    }

    private func install() {
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged, .keyDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            // This callback runs on the main run loop installed below.
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated {
                let monitor = Unmanaged<PointerMoveMonitor>.fromOpaque(context).takeUnretainedValue()
                return monitor.consume(type, event: event)
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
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
        if event.getIntegerValueField(.eventSourceUserData) == Self.replayTag { return false }
        let point = event.location
        let flags = event.flags
        switch type {
        case .tapDisabledByTimeout:
            cancel()
            if (allowed || ownsButton), let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .tapDisabledByUserInput:
            stop()
            return false
        case .leftMouseDown:
            if let pendingGrab { rejectGrab(pendingGrab.token) }
            if ownsButton { cancel(); ownsButton = false }
            sawDrag = false
            firstDragOrigin = (point, mouseWindowNumber(event))
            guard allowed else { removeTap(); return false }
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
                                 windowNumber: firstDragOrigin?.window ?? mouseWindowNumber(event),
                                 includesMouseDown: false)
            }
            if pendingGrab != nil {
                pendingGrab?.drag = event.copy()
                pendingGrab?.shifting = flags.contains(.maskShift)
            } else {
                update(at: point, shifting: flags.contains(.maskShift))
            }
            return true
        case .leftMouseUp:
            firstDragOrigin = nil
            sawDrag = false
            guard ownsButton else { return false }
            let shifting = flags.contains(.maskShift)
                || CGEventSource.flagsState(.combinedSessionState).contains(.maskShift)
            if pendingGrab != nil {
                pendingGrab?.up = event.copy()
                pendingGrab?.releaseShifting = shifting
                return true
            }
            let consumed = !forwardsMouseUp
            finish(at: point, shifting: shifting)
            ownsButton = false
            forwardsMouseUp = false
            if !allowed { removeTap() }
            return consumed
        case .flagsChanged:
            let shifting = flags.contains(.maskShift)
            pendingGrab?.shifting = shifting
            if let pointer = gesture?.pointer { update(at: pointer, shifting: shifting, move: false) }
            return false
        case .keyDown:
            guard gesture != nil || pendingGrab != nil,
                  event.getIntegerValueField(.keyboardEventKeycode) == kVK_Escape else { return false }
            cancel()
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
                                  drag: includesMouseDown ? nil : sample, shifting: event.flags.contains(.maskShift))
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
            if let drag = pending.drag { self.update(at: drag.location, shifting: pending.shifting) }
            if let up = pending.up {
                self.finish(at: up.location, shifting: pending.releaseShifting)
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
        event.post(tap: .cgSessionEventTap)
    }

    private func update(at point: CGPoint, shifting: Bool, move: Bool = true) {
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
        gesture = current
        guard current.moved else { return }
        if shifting, let display = current.displays.first(where: { $0.usableBounds.contains(point) }),
           let zone = current.layout.layout(for: display.id).zone(at: point, in: display.usableBounds) {
            preview(zone, display.id)
        } else {
            preview(nil, nil)
        }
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

    private func finish(at point: CGPoint, shifting: Bool) {
        guard let current = gesture else { return }
        defer { clearGesture() }
        let moved = current.moved || hypot(point.x - current.start.x, point.y - current.start.y) >= 4
        guard moved, AccessibilityPermission.isGranted,
              let display = current.displays.first(where: { $0.bounds.contains(point) })
                  ?? current.displays.first(where: { $0.bounds.contains(current.start) }) else {
            windows.cancelDrag(current.token)
            return
        }
        windows.finishPointerMove(current.token, at: point, display: display, layout: current.layout, snapping: shifting)
    }
}
