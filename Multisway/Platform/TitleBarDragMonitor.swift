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
        var modifier: DragSnapModifier
        var accepted: WindowController.NativeDrag?
        var release: (point: CGPoint, shifting: Bool)?
        var sampledShift: Bool
        var sharedEdge: Bool { accepted == .sharedEdge }
        var confirmed = false
        var checking = false
        var remainingChecks = 8
        var lastCheckPointer: CGPoint?
        var nextCheck = 0.0
        var nextPermissionCheck = 0.0
        var buttonReleasedAt: TimeInterval?
    }

    private let log = Logger(subsystem: "com.multisway.app", category: "Drag")
    private let windows: WindowController
    private let layout: () -> DisplayLayouts
    private let preview: (WindowLayout.Zone?, String?) -> Void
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

    init(windows: WindowController, layout: @escaping () -> DisplayLayouts,
         preview: @escaping (WindowLayout.Zone?, String?) -> Void,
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
                self.mouseDown(at: self.pointer(for: event),
                                shifting: event.modifierFlags.contains(.shift),
                                windowNumber: event.cgEvent.flatMap(mouseWindowNumber))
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
        let events: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged]
        let mask = events.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                          options: .listenOnly, eventsOfInterest: mask,
                                          callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let point = event.location
            let shifting = event.flags.contains(.maskShift)
                || (type == .leftMouseUp && CGEventSource.flagsState(.combinedSessionState).contains(.maskShift))
            let number = type == .leftMouseDown ? mouseWindowNumber(event) : nil
            MainActor.assumeIsolated {
                let monitor = Unmanaged<TitleBarDragMonitor>.fromOpaque(context).takeUnretainedValue()
                switch type {
                case .leftMouseDown: monitor.mouseDown(at: point, shifting: shifting, windowNumber: number)
                case .leftMouseDragged: monitor.dragged(to: point, shifting: shifting)
                case .leftMouseUp: monitor.finish(at: point, shifting: shifting)
                case .flagsChanged:
                    if let pointer = monitor.gesture?.pointer { monitor.updatePointer(pointer, shifting: shifting) }
                case .tapDisabledByTimeout:
                    if let tap = monitor.sessionTap { CGEvent.tapEnable(tap: tap, enable: true) }
                default: break
                }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
        sessionTap = tap
        sessionSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return true
    }

    func cancel() {
        guard let current = gesture else { return }
        endTracking()
        if current.sharedEdge {
            windows.trackEdgeResize(current.token, finished: true, cancelled: true, completion: edgeFinished)
        } else {
            windows.cancelDrag(current.token)
        }
    }

    private func mouseDown(at point: CGPoint, shifting: Bool, windowNumber: CGWindowID?) {
        cancel()
        guard AccessibilityPermission.isGranted else { return }
        let displays = WindowDisplay.connected
        guard let display = displays.first(where: { $0.usableBounds.contains(point) }) else { return }

        let newGesture = Gesture(start: point, display: display, displays: displays, layout: layout(), pointer: point,
                                 modifier: DragSnapModifier(shifting: shifting),
                                 sampledShift: CGEventSource.flagsState(.combinedSessionState).contains(.maskShift))
        gesture = newGesture
        let token = newGesture.token
        windows.beginDrag(token, at: point, windowNumber: windowNumber) { [weak self] accepted in
            guard let self, self.gesture?.token == token else { return }
            guard let accepted else { self.cancel(); return }
            self.gesture?.accepted = accepted
            if let release = self.gesture?.release {
                self.finish(at: release.point, shifting: release.shifting)
            } else {
                self.confirmMovement()
            }
        }
        startTracking()
    }

    private func startTracking() {
        guard trackingTimer == nil else { return }
        let events: NSEvent.EventTypeMask = sessionTap == nil
            ? [.leftMouseDragged, .leftMouseUp, .flagsChanged] : [.leftMouseUp, .flagsChanged]
        trackingMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            self?.track(event)
        }
        escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.track(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: events.union(.keyDown)) { [weak self] event in
            self?.track(event)
            return event
        }
        // Native title-bar tracking can withhold AppKit drag or mouse-up events. Sample the
        // session pointer only while the mouse button is held, and keep event positions when available.
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.samplePointer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        trackingTimer = timer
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
        let sampledShift = CGEventSource.flagsState(.combinedSessionState).contains(.maskShift)
        let shifting = sampledShift == current.sampledShift ? current.modifier.shifting : sampledShift
        gesture?.sampledShift = sampledShift
        if sessionTap.map({ CGEvent.tapIsEnabled(tap: $0) }) == true {
            updatePointer(point, shifting: shifting)
            return
        }
        if CGEventSource.buttonState(.combinedSessionState, button: .left)
            || NSEvent.pressedMouseButtons & 1 != 0 {
            gesture?.buttonReleasedAt = nil
        } else if let releasedAt = current.buttonReleasedAt {
            if now - releasedAt >= 0.09 {
                finish(at: point, shifting: shifting)
                return
            }
        } else {
            gesture?.buttonReleasedAt = now
        }
        updatePointer(point, shifting: shifting)
    }

    private func dragged(to point: CGPoint, shifting: Bool) {
        gesture?.buttonReleasedAt = nil
        updatePointer(point, shifting: shifting)
    }

    private func updatePointer(_ point: CGPoint, shifting: Bool) {
        guard let gesture, gesture.release == nil else { return }
        self.gesture?.pointer = point
        self.gesture?.modifier.update(shifting: shifting)
        if gesture.sharedEdge {
            let now = ProcessInfo.processInfo.systemUptime
            guard let current = self.gesture, !current.checking, now >= current.nextCheck else { return }
            self.gesture?.checking = true
            self.gesture?.nextCheck = now + 1.0 / 30.0
            edgeFeedback(current.start, point)
            windows.trackEdgeResize(current.token) { [weak self] in
                guard self?.gesture?.token == current.token else { return }
                self?.gesture?.checking = false
            }
            return
        }
        updatePreview()
        confirmMovement()
    }

    private func finish(at point: CGPoint, shifting: Bool) {
        guard var current = gesture else { return }
        if current.accepted == nil {
            if current.release == nil { gesture?.release = (point, shifting) }
            return
        }
        current.modifier.update(shifting: shifting)
        endTracking()
        if current.sharedEdge {
            windows.trackEdgeResize(current.token, finished: true, completion: edgeFinished)
            return
        }
        guard current.modifier.wasEngaged else {
            windows.cancelDrag(current.token)
            return
        }
        let destination = current.displays.first { $0.bounds.contains(point) } ?? current.display
        windows.finishDrag(current.token, at: point, display: destination, layout: current.layout,
                           snapping: current.modifier.shifting, movementConfirmed: current.confirmed)
    }

    private func track(_ event: NSEvent) {
        guard gesture != nil else { return }
        switch event.type {
        case .keyDown:
            if Int(event.keyCode) == kVK_Escape { cancel() }
        case .flagsChanged:
            if let point = gesture?.pointer {
                updatePointer(point, shifting: event.modifierFlags.contains(.shift))
            }
        case .leftMouseDragged:
            dragged(to: pointer(for: event), shifting: event.modifierFlags.contains(.shift))
        case .leftMouseUp:
            finish(at: pointer(for: event), shifting: event.modifierFlags.contains(.shift))
        default:
            break
        }
    }

    private func confirmMovement() {
        guard var current = gesture, current.accepted == .titleBar, current.modifier.shifting,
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
            if moved { self.log.info("Native title-bar movement confirmed") }
            self.updatePreview()
        }
    }

    private func updatePreview() {
        guard let current = gesture, current.confirmed, current.modifier.shifting,
              let display = current.displays.first(where: { $0.usableBounds.contains(current.pointer) }),
              let zone = current.layout.layout(for: display.id).zone(at: current.pointer, in: display.usableBounds) else {
            preview(nil, nil)
            return
        }
        preview(zone, display.id)
    }

    private func endTracking() {
        if gesture?.sharedEdge == true { edgeFeedback(nil, nil) }
        gesture = nil
        trackingTimer?.invalidate()
        trackingTimer = nil
        if let trackingMonitor { NSEvent.removeMonitor(trackingMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        trackingMonitor = nil
        localMonitor = nil
        escapeMonitor = nil
        preview(nil, nil)
    }
}
