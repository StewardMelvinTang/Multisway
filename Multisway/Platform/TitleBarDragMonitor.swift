import AppKit
import Carbon
import OSLog

@MainActor
final class TitleBarDragMonitor {
    private struct Gesture {
        let token = UUID()
        let start: CGPoint
        let display: WindowDisplay
        let displays: [WindowDisplay]
        let layout: DisplayLayouts
        var pointer: CGPoint
        var flags: CGEventFlags
        var selection = DragSnapSelection()
        var accepted: WindowController.NativeDrag?
        var release: (point: CGPoint, flags: CGEventFlags)?
        var sampledFlags: CGEventFlags
        var sharedEdge: Bool { accepted == .sharedEdge }
        var confirmed = false
        var checking = false
        var remainingChecks = 8
        var lastCheckPointer: CGPoint?
        var nextCheck = 0.0
        var nextPermissionCheck = 0.0
        var buttonReleasedAt: TimeInterval?
        /// Restore size when dragged: a question is under way or decided for this drag, and how many were asked.
        var restoreAsked = false
        var restoreTries = 0
    }

    private static let snapFlags: CGEventFlags = [.maskShift, .maskCommand]
    private let log = Logger(subsystem: "com.multisway.app", category: "Drag")
    private let windows: WindowController
    private let layout: () -> DisplayLayouts
    private let preview: (SnapRegion?) -> Void
    private let edgeFinished: @MainActor @Sendable () -> Void
    private let edgeFeedback: (CGPoint?, CGPoint?) -> Void
    private var mouseDownMonitor: Any?
    private var trackingMonitor: Any?
    private var sessionTap: CFMachPort?
    private var sessionSource: CFRunLoopSource?
    private var localMonitor: Any?
    private var escapeMonitor: Any?
    private var trackingTimer: Timer?
    private var gesture: Gesture?
    private let touches = TouchReleaseWatcher()

    init(windows: WindowController, layout: @escaping () -> DisplayLayouts,
         preview: @escaping (SnapRegion?) -> Void,
         edgeFinished: @escaping @MainActor @Sendable () -> Void = {},
         edgeFeedback: @escaping (CGPoint?, CGPoint?) -> Void = { _, _ in }) {
        self.windows = windows
        self.layout = layout
        self.preview = preview
        self.edgeFinished = edgeFinished
        self.edgeFeedback = edgeFeedback
    }

    func refreshPermission() {
        guard AccessibilityPermission.isGranted else {
            if mouseDownMonitor != nil || sessionTap != nil { stop() }
            return
        }
        if let sessionTap, CGEvent.tapIsEnabled(tap: sessionTap) { return }
        if sessionTap != nil { removeSessionTap() }
        if installSessionTap() {
            if let mouseDownMonitor { NSEvent.removeMonitor(mouseDownMonitor) }
            mouseDownMonitor = nil
            log.info("Native drag session listener installed")
        } else if mouseDownMonitor == nil {
            mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self else { return }
                let point = self.pointer(for: event)
                self.mouseDown(at: point, flags: self.flags(for: event), windowNumber: pressedWindow(at: point))
            }
        }
    }

    func stop() {
        cancel()
        if let mouseDownMonitor { NSEvent.removeMonitor(mouseDownMonitor) }
        mouseDownMonitor = nil
        removeSessionTap()
    }

    private func removeSessionTap() {
        if let sessionSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), sessionSource, .commonModes) }
        if let sessionTap { CFMachPortInvalidate(sessionTap) }
        sessionSource = nil
        sessionTap = nil
    }

    private func installSessionTap() -> Bool {
        // The tail tap sees native drags after the optional move-from-anywhere
        // filter. It never consumes events intended for the app being dragged.
        let events: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        let mask = events.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                          options: .listenOnly, eventsOfInterest: mask,
                                          callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let point = event.location
            var flags = event.flags
            if type == .leftMouseUp, CGEventSource.flagsState(.combinedSessionState).contains(.maskShift) {
                flags.insert(.maskShift)
            }
            let tag = event.getIntegerValueField(.eventSourceUserData)
            MainActor.assumeIsolated {
                EventAccess.received("TitleBarDrag", type)
                if tag == TouchReleaseWatcher.releaseTag {
                    EventAccess.postArrived("TouchRelease mouse-up", seenBy: "TitleBarDrag", type)
                }
                let monitor = Unmanaged<TitleBarDragMonitor>.fromOpaque(context).takeUnretainedValue()
                switch type {
                case .leftMouseDown: monitor.mouseDown(at: point, flags: flags, windowNumber: pressedWindow(at: point))
                case .leftMouseDragged: monitor.dragged(to: point, flags: flags)
                case .leftMouseUp: monitor.finish(at: point, flags: flags)
                case .tapDisabledByTimeout, .tapDisabledByUserInput:
                    // macOS disables a tap that answers slowly, or during secure input (password fields).
                    // Turn it back on at once instead of waiting for the next menu open.
                    if let tap = monitor.sessionTap { CGEvent.tapEnable(tap: tap, enable: true) }
                default: break
                }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        EventAccess.tapCreated("TitleBarDrag", listenOnly: true, tap: created)
        guard let tap = created, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
        sessionTap = tap
        sessionSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return true
    }

    func cancel() {
        guard let current = gesture else { return }
        endTracking()
        if current.sharedEdge {
            windows.trackEdgeResize(current.token, to: current.pointer, finished: true, cancelled: true) { [edgeFinished] _ in edgeFinished() }
        } else {
            windows.cancelDrag(current.token)
        }
    }

    private func mouseDown(at point: CGPoint, flags: CGEventFlags, windowNumber: CGWindowID?) {
        cancel()
        guard AccessibilityPermission.isGranted else { return }
        let displays = WindowDisplay.connected
        guard let display = displays.first(where: { $0.usableBounds.contains(point) }) else { return }

        let newGesture = Gesture(start: point, display: display, displays: displays, layout: layout(), pointer: point,
                                 flags: flags, sampledFlags: CGEventSource.flagsState(.combinedSessionState)
                                    .intersection(Self.snapFlags))
        gesture = newGesture
        let token = newGesture.token
        windows.beginDrag(token, at: point, windowNumber: windowNumber) { [weak self] accepted in
            guard let self, self.gesture?.token == token else { return }
            guard let accepted else { self.cancel(); return }
            self.gesture?.accepted = accepted
            if let release = self.gesture?.release {
                self.finish(at: release.point, flags: release.flags)
            } else {
                if accepted == .sharedEdge { self.listenForEscape() }
                self.confirmMovement()
            }
        }
        startTracking()
    }

    private func startTracking() {
        guard trackingTimer == nil else { return }
        let events: NSEvent.EventTypeMask = sessionTap == nil
            ? [.leftMouseDragged, .leftMouseUp] : [.leftMouseUp]
        trackingMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            self?.track(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            self?.track(event)
            return event
        }
        // Native title-bar tracking can withhold AppKit drag or mouse-up events. Sample the
        // session pointer only while the mouse button is held, and keep event positions when available.
        // This also asks whether Escape, Shift or ⌘ is down, without listening to the keyboard.
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.samplePointer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        trackingTimer = timer
    }

    /// Only once a window really moves with Shift held, or an edge between two is dragged: every key typed in any app
    /// comes by here. The timer finds Escape too, but not when it is down for only a few milliseconds. Tools that turn
    /// Caps Lock into Escape send it like that.
    private func listenForEscape() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if Int(event.keyCode) == kVK_Escape { self?.cancel() }
        }
    }

    private func pointer(for event: NSEvent? = nil) -> CGPoint {
        if let event, let location = event.cgEvent?.location { return location }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let screenPoint = event.map {
            $0.window?.convertPoint(toScreen: $0.locationInWindow) ?? $0.locationInWindow
        } ?? NSEvent.mouseLocation
        return CGPoint(x: screenPoint.x, y: top - screenPoint.y)
    }

    private func samplePointer() {
        guard let current = gesture else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= current.nextPermissionCheck {
            guard AccessibilityPermission.isGranted else { stop(); return }
            gesture?.nextPermissionCheck = now + 0.25
        }
        if CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Escape)) {
            cancel()
            return
        }
        let point = pointer()
        let sampled = CGEventSource.flagsState(.combinedSessionState).intersection(Self.snapFlags)
        let changed = sampled.symmetricDifference(current.sampledFlags)
        let flags = current.flags.subtracting(changed).union(sampled.intersection(changed))
        gesture?.sampledFlags = sampled
        if sessionTap.map({ CGEvent.tapIsEnabled(tap: $0) }) == true {
            updatePointer(point, flags: flags)
            return
        }
        if CGEventSource.buttonState(.combinedSessionState, button: .left)
            || NSEvent.pressedMouseButtons & 1 != 0 {
            gesture?.buttonReleasedAt = nil
        } else if let releasedAt = current.buttonReleasedAt {
            if now - releasedAt >= 0.09 {
                finish(at: point, flags: flags)
                return
            }
        } else {
            gesture?.buttonReleasedAt = now
        }
        updatePointer(point, flags: flags)
    }

    private func dragged(to point: CGPoint, flags: CGEventFlags) {
        gesture?.buttonReleasedAt = nil
        updatePointer(point, flags: flags)
    }

    private func updatePointer(_ point: CGPoint, flags: CGEventFlags) {
        guard let gesture, gesture.release == nil else { return }
        self.gesture?.pointer = point
        self.gesture?.flags = flags
        if gesture.sharedEdge {
            let now = ProcessInfo.processInfo.systemUptime
            guard let current = self.gesture, !current.checking, now >= current.nextCheck else { return }
            self.gesture?.checking = true
            self.gesture?.nextCheck = now + 1.0 / 30.0
            edgeFeedback(current.start, point)
            windows.trackEdgeResize(current.token, to: point) { [weak self] isMove in
                guard let self, self.gesture?.token == current.token else { return }
                self.gesture?.checking = false
                guard isMove else { return }
                self.edgeFeedback(nil, nil)
                self.edgeFinished()
                self.gesture?.accepted = .titleBar
                self.updatePointer(self.gesture?.pointer ?? point, flags: self.gesture?.flags ?? flags)
            }
            return
        }
        updatePreview()
        confirmMovement()
        // Restore size when dragged: a plain title-bar drag (no Shift, so never a drag into a zone) that has begun to
        // move. The window controller checks the rest (setting, a maximized window, a known size) once.
        if let current = self.gesture, current.accepted == .titleBar, !current.restoreAsked,
           !current.selection.wasEngaged, !flags.contains(.maskShift),
           hypot(point.x - current.start.x, point.y - current.start.y) >= 6,
           current.restoreTries < 12, MaximizedWindowsPreference.greenButton, MaximizedWindowsPreference.restoresOnDrag {
            self.gesture?.restoreAsked = true
            self.gesture?.restoreTries += 1
            let token = current.token
            windows.restoreOnDrag(token, at: point) { [weak self] decided in
                // Not moving with the pointer yet: asked again at the next pointer move.
                if !decided, self?.gesture?.token == token { self?.gesture?.restoreAsked = false }
            }
        }
    }

    private func finish(at point: CGPoint, flags: CGEventFlags) {
        guard var current = gesture else { return }
        if current.accepted == nil {
            if current.release == nil { gesture?.release = (point, flags) }
            return
        }
        let region = current.selection.update(at: point, flags: flags, layout: current.layout,
                                              displays: current.displays, moving: true)
        endTracking()
        let ended = current
        guard ended.sharedEdge else { return finishTitleBar(ended, at: point, region: region) }
        windows.trackEdgeResize(ended.token, to: point, finished: true) { [weak self] isMove in
            guard let self else { return }
            self.edgeFinished()
            if isMove { self.finishTitleBar(ended, at: point, region: region) }
        }
    }

    private func finishTitleBar(_ current: Gesture, at point: CGPoint, region: SnapRegion?) {
        // A plain drag (Shift never held) only matters when the window was snapped: on release it gets
        // back the size it had before, if that option is on.
        let plainDrag = !current.selection.wasEngaged
        guard !plainDrag || RestoreSizePreference.enabled else {
            windows.cancelDrag(current.token, released: point)
            return
        }
        let destination = current.displays.first { $0.bounds.contains(point) } ?? current.display
        windows.finishDrag(current.token, at: point, display: destination, region: plainDrag ? nil : region,
                           movementConfirmed: current.confirmed, snappedWindowsOnly: plainDrag)
    }

    private func track(_ event: NSEvent) {
        guard gesture != nil else { return }
        switch event.type {
        case .leftMouseDragged:
            dragged(to: pointer(for: event), flags: flags(for: event))
        case .leftMouseUp:
            finish(at: pointer(for: event), flags: flags(for: event))
        default:
            break
        }
    }

    private func confirmMovement() {
        guard var current = gesture, current.accepted == .titleBar, current.flags.contains(.maskShift),
              !current.confirmed, !current.checking,
              hypot(current.pointer.x - current.start.x, current.pointer.y - current.start.y) >= 6,
              ProcessInfo.processInfo.systemUptime >= current.nextCheck else { return }
        if current.remainingChecks == 0, let last = current.lastCheckPointer,
           hypot(current.pointer.x - last.x, current.pointer.y - last.y) < 20 { return }
        current.checking = true
        current.remainingChecks = max(0, current.remainingChecks - 1)
        current.lastCheckPointer = current.pointer
        current.nextCheck = ProcessInfo.processInfo.systemUptime + 0.035
        gesture = current

        let token = current.token
        windows.confirmDrag(token, at: current.pointer) { [weak self] moved in
            guard let self, self.gesture?.token == token else { return }
            self.gesture?.checking = false
            self.gesture?.confirmed = moved
            if moved {
                self.log.info("Native title-bar movement confirmed")
                self.listenForEscape()
            }
            self.updatePreview()
        }
    }

    private func flags(for event: NSEvent) -> CGEventFlags {
        event.cgEvent?.flags ?? CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
    }

    private func updatePreview() {
        guard var current = gesture else { return }
        let moving = current.confirmed || hypot(current.pointer.x - current.start.x, current.pointer.y - current.start.y) >= 6
        let region = current.selection.update(at: current.pointer, flags: current.flags, layout: current.layout,
                                              displays: current.displays, moving: moving)
        gesture = current
        preview(current.confirmed ? region : nil)
        // Once Shift is used, a drop does something. On a trackpad, end the drag when the fingers lift
        // instead of when macOS gets round to its mouse-up (`TouchReleaseWatcher`).
        if current.accepted == .titleBar, current.selection.wasEngaged, !touches.isWatching {
            touches.start { [weak self] in self?.releaseEarly() }
        }
    }

    /// The fingers left the trackpad during a three-finger (or tap-to-) drag. End the app's drag with a
    /// mouse-up of our own and drop the window now; the later real mouse-up then finds nothing to end.
    private func releaseEarly() {
        guard let current = gesture, current.accepted == .titleBar,
              CGEventSource.buttonState(.combinedSessionState, button: .left) else { return }
        TouchReleaseWatcher.postMouseUp(at: current.pointer, flags: current.flags)
        finish(at: current.pointer, flags: current.flags)
    }

    private func endTracking() {
        if gesture?.sharedEdge == true { edgeFeedback(nil, nil) }
        gesture = nil
        touches.stop()
        trackingTimer?.invalidate()
        trackingTimer = nil
        if let trackingMonitor { NSEvent.removeMonitor(trackingMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        trackingMonitor = nil
        localMonitor = nil
        escapeMonitor = nil
        preview(nil)
    }
}
