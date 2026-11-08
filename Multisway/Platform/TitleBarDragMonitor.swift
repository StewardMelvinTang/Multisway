import AppKit
import Carbon
import OSLog

@MainActor
final class TitleBarDragMonitor {
    private struct Gesture {
        let token = UUID()
        let start: CGPoint
        let display: WindowDisplay
        let layout: WindowLayout
        var pointer: CGPoint
        var modifier: DragSnapModifier
        var confirmed = false
        var checking = false
        var remainingChecks = 8
        var nextCheck = 0.0
        var nextPermissionCheck = 0.0
    }

    private let log = Logger(subsystem: "com.multisway.app", category: "Drag")
    private let windows: WindowController
    private let layout: () -> WindowLayout
    private let preview: (ZoneSide?, CGRect?) -> Void
    private var mouseDownMonitor: Any?
    private var trackingMonitor: Any?
    private var localMonitor: Any?
    private var escapeMonitor: Any?
    private var trackingTimer: Timer?
    private var gesture: Gesture?

    init(windows: WindowController, layout: @escaping () -> WindowLayout,
         preview: @escaping (ZoneSide?, CGRect?) -> Void) {
        self.windows = windows
        self.layout = layout
        self.preview = preview
    }

    func refreshPermission() {
        guard AccessibilityPermission.isGranted else {
            if mouseDownMonitor != nil { stop() }
            return
        }
        guard mouseDownMonitor == nil else { return }
        mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.mouseDown(event)
        }
        if mouseDownMonitor != nil {
            log.info("Title-bar mouse listener installed")
        } else {
            log.error("Could not install title-bar mouse listener")
        }
    }

    func stop() {
        cancel()
        if let mouseDownMonitor { NSEvent.removeMonitor(mouseDownMonitor) }
        mouseDownMonitor = nil
    }

    func cancel() {
        guard let token = gesture?.token else { return }
        endTracking()
        windows.cancelDrag(token)
    }

    private func mouseDown(_ event: NSEvent) {
        cancel()
        guard AccessibilityPermission.isGranted else { return }
        let point = pointer(for: event)
        guard let display = WindowDisplay.connected.first(where: { $0.usableBounds.contains(point) }) else { return }

        let shifting = event.modifierFlags.contains(.shift)
        let newGesture = Gesture(start: point, display: display, layout: layout(), pointer: point,
                                 modifier: DragSnapModifier(shifting: shifting))
        gesture = newGesture
        let screenPoint = CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
        let windowNumber = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
        let token = newGesture.token
        windows.beginDrag(token, at: point, windowNumber: CGWindowID(exactly: windowNumber)) { [weak self] accepted in
            guard let self, self.gesture?.token == token else { return }
            if accepted { self.startTracking() }
            else { self.cancel() }
        }
        if shifting { startTracking() }
    }

    private func startTracking() {
        guard trackingTimer == nil else { return }
        let events: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp, .flagsChanged]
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
        let shifting = NSEvent.modifierFlags.contains(.shift)
        if NSEvent.pressedMouseButtons & 1 == 0 {
            finish(at: point, shifting: shifting)
        } else {
            updatePointer(point, shifting: shifting)
        }
    }

    private func updatePointer(_ point: CGPoint, shifting: Bool) {
        gesture?.pointer = point
        gesture?.modifier.update(shifting: shifting)
        updatePreview()
        confirmMovement()
    }

    private func finish(at point: CGPoint, shifting: Bool) {
        guard var current = gesture else { return }
        current.modifier.update(shifting: shifting)
        endTracking()
        guard current.modifier.wasEngaged else {
            windows.cancelDrag(current.token)
            return
        }
        windows.finishDrag(current.token, at: point, display: current.display, layout: current.layout,
                           snapping: current.modifier.shifting)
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
            updatePointer(pointer(for: event), shifting: event.modifierFlags.contains(.shift))
        case .leftMouseUp:
            finish(at: pointer(for: event), shifting: event.modifierFlags.contains(.shift))
        default:
            break
        }
    }

    private func confirmMovement() {
        guard var current = gesture, current.modifier.shifting, !current.confirmed, !current.checking, current.remainingChecks > 0,
              hypot(current.pointer.x - current.start.x, current.pointer.y - current.start.y) >= 6,
              ProcessInfo.processInfo.systemUptime >= current.nextCheck else { return }
        current.checking = true
        current.remainingChecks -= 1
        current.nextCheck = ProcessInfo.processInfo.systemUptime + 0.06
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
              let side = current.layout.side(at: current.pointer, in: current.display.usableBounds) else {
            preview(nil, nil)
            return
        }
        preview(side, current.layout.frame(for: side, in: current.display.usableBounds))
    }

    private func endTracking() {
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
