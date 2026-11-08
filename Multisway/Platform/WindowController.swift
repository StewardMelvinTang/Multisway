import AppKit
@preconcurrency import ApplicationServices
import os

struct WindowDisplay: Sendable {
    let id: UInt32
    let bounds: CGRect
    let usableBounds: CGRect

    @MainActor
    static var connected: [Self] {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return [] }
        func accessibilityFrame(_ frame: CGRect) -> CGRect {
            CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
        return screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            return Self(id: number.uint32Value, bounds: accessibilityFrame(screen.frame),
                        usableBounds: accessibilityFrame(screen.visibleFrame))
        }
    }
}

enum WindowCommand: Sendable {
    case snap(ZoneSide)
    case cycle(StackDirection)
    case layout(WindowLayout)
}

// The serial queue owns the AX handles, menu snapshot and stack state. AX observer sources
// run on the main run loop, and their callbacks hand work back to the queue.
final class WindowController: @unchecked Sendable {
    private struct Window {
        let pid: pid_t
        let element: AXUIElement

        func matches(_ other: Self) -> Bool {
            pid == other.pid && CFEqual(element, other.element)
        }
    }

    private enum FrameRead {
        case frame(CGRect)
        case closed
        case unavailable
    }

    private let queue = DispatchQueue(label: "com.multisway.windows", qos: .userInitiated)
    private var stacks = WindowStacks()
    private var windows: [WindowID: Window] = [:]
    private var observers: [pid_t: AXObserver] = [:]
    private var dirtyWindows: Set<WindowID> = []
    private var reconcileScheduled = false
    private var menuTarget: (token: UUID, window: Window?)?
    private var focusGeneration = 0
    private let displayRevision = OSAllocatedUnfairLock(initialState: 0)
    private var commandDisplayRevision = 0
    private let status: @MainActor @Sendable (String?) -> Void

    init(status: @escaping @MainActor @Sendable (String?) -> Void) {
        self.status = status
    }

    func captureMenuTarget(_ token: UUID, pid: pid_t?) {
        queue.async {
            self.menuTarget = (token, self.permissionAvailable() ? self.focusedWindow(pid: pid) : nil)
        }
    }

    func perform(_ command: WindowCommand, pid: pid_t?, menuToken: UUID?,
                 layout: WindowLayout, displays: [WindowDisplay]) {
        let revision = displayRevision.withLock { $0 }
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            self.report(nil)
            guard self.displaysAreCurrent else { return }
            guard self.permissionAvailable() else {
                self.report("Enable Accessibility in Settings to control windows.")
                return
            }

            if case .layout(let newLayout) = command {
                self.applyLayout(newLayout, displays: displays)
                return
            }

            let focused: Window?
            if let menuToken {
                focused = self.menuTarget?.token == menuToken ? self.menuTarget?.window : nil
                self.menuTarget = nil
            } else {
                focused = self.focusedWindow(pid: pid)
            }

            switch command {
            case .snap(let side):
                self.snap(focused, to: side, layout: layout, displays: displays)
            case .cycle(let direction):
                self.cycle(focused, direction: direction, displays: displays, origin: pid)
            case .layout:
                break
            }
        }
    }

    func screenParametersChanged() {
        displayRevision.withLock { $0 += 1 }
    }

    private var displaysAreCurrent: Bool {
        displayRevision.withLock { $0 == commandDisplayRevision }
    }

    func appTerminated(_ pid: pid_t) {
        queue.async {
            for id in self.windows.keys.filter({ self.windows[$0]?.pid == pid }) {
                self.remove(id)
            }
        }
    }

    private func report(_ message: String?) {
        DispatchQueue.main.async { self.status(message) }
    }

    private func permissionAvailable() -> Bool {
        guard AXIsProcessTrusted() else {
            for observer in observers.values {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            }
            observers.removeAll()
            windows.removeAll()
            stacks = WindowStacks()
            menuTarget = nil
            dirtyWindows.removeAll()
            return false
        }
        return true
    }

    private func focusedWindow(pid: pid_t?) -> Window? {
        guard let pid, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        let app = application(pid)
        guard let element = attribute(app, kAXFocusedWindowAttribute, as: AXUIElement.self),
              attribute(element, kAXRoleAttribute, as: String.self) == kAXWindowRole,
              attribute(element, kAXSubroleAttribute, as: String.self) == kAXStandardWindowSubrole,
              attribute(element, "AXFullScreen", as: Bool.self) != true,
              attribute(element, kAXMinimizedAttribute, as: Bool.self) != true else { return nil }
        return Window(pid: pid, element: element)
    }

    private func display(for frame: CGRect, in displays: [WindowDisplay]) -> WindowDisplay? {
        var best: WindowDisplay?
        var largestArea: CGFloat = 0
        for display in displays {
            let overlap = display.bounds.intersection(frame)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > largestArea {
                best = display
                largestArea = area
            }
        }
        return best
    }

    private func id(for window: Window) -> WindowID? {
        windows.first { $0.value.matches(window) }?.key
    }

    private func snap(_ focused: Window?, to side: ZoneSide, layout: WindowLayout,
                      displays: [WindowDisplay]) {
        guard let focused, case .frame(let original) = frame(of: focused),
              let display = display(for: original, in: displays) else {
            report("Focus a standard window on the desktop before snapping.")
            return
        }
        let zone = ZoneID(display: display.id, side: side)
        let target = layout.frame(for: side, in: display.usableBounds)
        let existingID = id(for: focused)
        let placedFrame = place(focused, from: original, at: target)
        guard displaysAreCurrent else { return }
        guard let actual = placedFrame else {
            if let existingID { _ = reconcile(existingID) }
            report("The window couldn’t fit in the \(side.rawValue.lowercased()) zone.")
            return
        }

        let id = existingID ?? WindowID()
        if existingID == nil {
            windows[id] = focused
            observe(focused)
        }
        stacks.place(id, in: zone, frame: actual)
    }

    private func applyLayout(_ layout: WindowLayout, displays: [WindowDisplay]) {
        var failed = false
        for display in displays {
            for side in ZoneSide.allCases {
                let zone = ZoneID(display: display.id, side: side)
                let target = layout.frame(for: side, in: display.usableBounds)
                for member in stacks.members(in: zone) {
                    guard displaysAreCurrent else { return }
                    guard let original = reconcile(member.id), let window = windows[member.id] else {
                        if windows[member.id] != nil {
                            remove(member.id)
                            failed = true
                        }
                        continue
                    }
                    let placedFrame = place(window, from: original, at: target)
                    guard displaysAreCurrent else { return }
                    if let actual = placedFrame {
                        stacks.updateFrame(of: member.id, in: zone, to: actual)
                    } else {
                        remove(member.id)
                        failed = true
                    }
                }
            }
        }
        if failed {
            report("Some windows couldn’t fit the new layout and left their stacks.")
        }
    }

    private func cycle(_ focused: Window?, direction: StackDirection,
                       displays: [WindowDisplay], origin: pid_t?) {
        let focusedID = focused.flatMap(id(for:))
        if let focusedID { _ = reconcile(focusedID) }
        let displayID: UInt32?
        if let focused, case .frame(let frame) = frame(of: focused) {
            displayID = display(for: frame, in: displays)?.id
        } else {
            displayID = nil
        }
        guard let zone = stacks.cycleZone(focused: focusedID, display: displayID),
              displays.contains(where: { $0.id == zone.display }) else {
            report("Snap windows into a zone before switching.")
            return
        }

        var unavailable: Set<WindowID> = []
        for member in stacks.members(in: zone) {
            guard reconcile(member.id) != nil, let window = windows[member.id],
                  attribute(window.element, kAXMinimizedAttribute, as: Bool.self) != true else {
                unavailable.insert(member.id)
                continue
            }
        }
        guard let candidate = stacks.candidate(in: zone, from: focusedID, direction: direction,
                                               skipping: unavailable),
              let window = windows[candidate] else {
            report("There’s no available window in this stack.")
            return
        }
        if candidate == focusedID && NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid {
            stacks.select(candidate, in: zone)
            return
        }
        focus(window, id: candidate, in: zone, generation: focusGeneration, origin: origin, attempt: 0)
    }

    private func focus(_ window: Window, id: WindowID, in zone: ZoneID, generation: Int,
                       origin: pid_t?, attempt: Int) {
        guard generation == focusGeneration, displaysAreCurrent,
              stacks.zone(of: id) == zone else { return }
        guard permissionAvailable() else {
            report("Enable Accessibility in Settings to control windows.")
            return
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // After the first request, a different foreground app means the user moved on.
        if attempt > 0 && frontPID != window.pid && frontPID != origin { return }

        let app = application(window.pid)
        if frontPID == window.pid,
           let actual = attribute(app, kAXFocusedWindowAttribute, as: AXUIElement.self),
           CFEqual(actual, window.element) {
            stacks.select(id, in: zone)
            return
        }
        guard attempt < 3 else {
            report("The app didn’t focus the selected window.")
            return
        }

        if frontPID != window.pid, attempt == 0 {
            // Set the intended main window before activation to avoid briefly raising a sibling.
            _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
            _ = NSRunningApplication(processIdentifier: window.pid)?.activate(options: [])
        }
        _ = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementSetAttributeValue(window.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        queue.asyncAfter(deadline: .now() + .milliseconds(90)) {
            self.focus(window, id: id, in: zone, generation: generation, origin: origin, attempt: attempt + 1)
        }
    }

    private func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.25)
        return app
    }

    private func attribute<T>(_ element: AXUIElement, _ name: String, as type: T.Type) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        // AXUIElement is a CF type and needs a type-ID check before conversion.
        if type == AXUIElement.self, let value, CFGetTypeID(value) != AXUIElementGetTypeID() { return nil }
        return value as? T
    }

    private func frame(of window: Window) -> FrameRead {
        let element = window.element
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        var position: CFTypeRef?
        var size: CFTypeRef?
        let positionResult = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position)
        let sizeResult = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size)
        if positionResult == .invalidUIElement || sizeResult == .invalidUIElement { return .closed }
        guard positionResult == .success, sizeResult == .success,
              let position, let size,
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return .unavailable }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return .unavailable }
        return .frame(CGRect(origin: point, size: dimensions))
    }

    private func place(_ window: Window, from original: CGRect, at target: CGRect) -> CGRect? {
        guard displaysAreCurrent else { return nil }
        if original.matchesWindowFrame(target) { return original }
        let element = window.element
        var canMove = DarwinBoolean(false)
        var canResize = DarwinBoolean(false)
        _ = AXUIElementIsAttributeSettable(element, kAXPositionAttribute as CFString, &canMove)
        _ = AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &canResize)
        guard (original.origin == target.origin || canMove.boolValue),
              (original.size == target.size || canResize.boolValue) else { return nil }

        let actual = setFrame(target, of: window, from: original,
                              canMove: canMove.boolValue, canResize: canResize.boolValue)
        if displaysAreCurrent, actual.matchesWindowFrame(target) { return actual }
        if displaysAreCurrent, AXIsProcessTrusted() {
            _ = setFrame(original, of: window, from: actual,
                         canMove: canMove.boolValue, canResize: canResize.boolValue)
        }
        return nil
    }

    private func setFrame(_ target: CGRect, of window: Window, from original: CGRect,
                          canMove: Bool, canResize: Bool) -> CGRect {
        var actual = original
        // macOS can clamp a position until a too-wide window has been resized. A second
        // pass uses the measured frame so it corrects only the dimensions still out of place.
        for _ in 0..<2 {
            guard displaysAreCurrent, AXIsProcessTrusted(), !actual.matchesWindowFrame(target),
                  let updated = setPositionAndSize(target, of: window, from: actual,
                                                   canMove: canMove, canResize: canResize) else { break }
            actual = updated
        }
        return actual
    }

    private func setPositionAndSize(_ target: CGRect, of window: Window, from original: CGRect,
                                    canMove: Bool, canResize: Bool) -> CGRect? {
        var actual = original
        // A wide window can be clamped when moving right. Narrow it first, keeping the
        // old height until it reaches the destination's top edge.
        if canResize, target.minX > original.minX, target.width + 2 < original.width {
            let narrowed = CGSize(width: target.width, height: min(target.height, original.height))
            actual = resize(window, to: narrowed, from: actual)
        }
        guard displaysAreCurrent else { return nil }
        if canMove, abs(actual.minX - target.minX) > 2 || abs(actual.minY - target.minY) > 2 {
            var origin = target.origin
            if let value = AXValueCreate(.cgPoint, &origin),
               AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, value) == .success {
                guard let moved = settledFrame(of: window, matching: {
                    abs($0.minX - target.minX) <= 2 && abs($0.minY - target.minY) <= 2
                }) else { return nil }
                actual = moved
            }
        }
        guard displaysAreCurrent else { return nil }
        if canResize, abs(actual.width - target.width) > 2 || abs(actual.height - target.height) > 2 {
            actual = resize(window, to: target.size, from: actual)
        }
        return actual
    }

    private func resize(_ window: Window, to target: CGSize, from original: CGRect) -> CGRect {
        var size = target
        guard let value = AXValueCreate(.cgSize, &size),
              AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, value) == .success
        else { return original }
        return settledFrame(of: window, matching: {
            abs($0.width - target.width) <= 2 && abs($0.height - target.height) <= 2
        }) ?? original
    }

    private func settledFrame(of window: Window, matching expected: (CGRect) -> Bool) -> CGRect? {
        guard case .frame(let actual) = frame(of: window) else { return nil }
        if expected(actual) { return actual }
        // AX can acknowledge a setter before the new frame is applied. Wait off the UI path
        // and read once more before issuing the next setter or attempting a correction.
        Thread.sleep(forTimeInterval: 0.12)
        guard case .frame(let settled) = frame(of: window) else { return nil }
        return settled
    }

    private static let windowNotifications = [kAXUIElementDestroyedNotification, kAXMovedNotification,
                                              kAXResizedNotification]

    private func observe(_ window: Window) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if observers[window.pid] == nil {
            var observer: AXObserver?
            let result = AXObserverCreate(window.pid, { _, element, notification, context in
                guard let context else { return }
                let controller = Unmanaged<WindowController>.fromOpaque(context).takeUnretainedValue()
                controller.receive(element, destroyed: notification as String == kAXUIElementDestroyedNotification)
            }, &observer)
            guard result == .success, let observer else { return }
            observers[window.pid] = observer
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            let app = application(window.pid)
            for notification in [kAXWindowMovedNotification, kAXWindowResizedNotification] {
                _ = AXObserverAddNotification(observer, app, notification as CFString, context)
            }
        }

        guard let observer = observers[window.pid] else { return }
        for notification in Self.windowNotifications {
            _ = AXObserverAddNotification(observer, window.element, notification as CFString, context)
        }
    }

    private func receive(_ element: AXUIElement, destroyed: Bool) {
        queue.async(execute: DispatchWorkItem {
            guard let id = self.windows.first(where: { CFEqual($0.value.element, element) })?.key else { return }
            if destroyed {
                self.remove(id)
                return
            }
            self.dirtyWindows.insert(id)
            guard !self.reconcileScheduled else { return }
            self.reconcileScheduled = true
            self.queue.asyncAfter(deadline: .now() + .milliseconds(120)) {
                let pending = self.dirtyWindows
                self.dirtyWindows.removeAll()
                self.reconcileScheduled = false
                guard self.permissionAvailable() else { return }
                for id in pending { _ = self.reconcile(id) }
            }
        })
    }

    private func reconcile(_ id: WindowID) -> CGRect? {
        guard let window = windows[id] else { return nil }
        switch frame(of: window) {
        case .frame(let observed):
            stacks.reconcile(id, observedFrame: observed)
            guard stacks.zone(of: id) != nil else {
                remove(id)
                return nil
            }
            return observed
        case .closed:
            remove(id)
            return nil
        case .unavailable:
            // An unresponsive app can still own its window. Try again on a future event or action.
            return nil
        }
    }

    private func remove(_ id: WindowID) {
        stacks.remove(id)
        dirtyWindows.remove(id)
        guard let window = windows.removeValue(forKey: id), let observer = observers[window.pid] else { return }
        if windows.values.contains(where: { $0.pid == window.pid }) {
            for notification in Self.windowNotifications {
                _ = AXObserverRemoveNotification(observer, window.element, notification as CFString)
            }
        } else {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            observers[window.pid] = nil
        }
    }
}
