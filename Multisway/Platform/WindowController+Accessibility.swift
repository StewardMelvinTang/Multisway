import AppKit
@preconcurrency import ApplicationServices
import os

/// One round of questions to an app. Tells one that is too busy to answer from one that says no: both leave a question
/// without a value.
final class AppAnswers {
    /// How long the app may take for each answer.
    let timeout: Float
    /// After this, nothing is asked any more.
    private let deadline: DispatchTime
    private let began = ProcessInfo.processInfo.systemUptime
    private var failed = false
    private var ranOut = false

    init(timeout: Float, until deadline: DispatchTime = .distantFuture) {
        self.timeout = timeout
        self.deadline = deadline
    }

    /// True when there is no time for another question.
    var isOver: Bool {
        if DispatchTime.now() >= deadline { ranOut = true }
        return ranOut
    }

    /// An answer didn't come in time. The same error without any waiting comes from an app that never answers such
    /// questions, a game for example.
    var isMissing: Bool { ranOut || failed && ProcessInfo.processInfo.systemUptime - began >= Double(timeout) * 0.9 }

    func note(_ error: AXError) {
        if error == .cannotComplete { failed = true }
    }
}

// Low-level Accessibility I/O: window lookup, frame reads and bounded, verified frame writes.
// Every write re-checks `displaysAreCurrent` so a display change cancels in-flight placement.
extension WindowController {
    func report(_ message: String?) {
        DispatchQueue.main.async { self.status(message) }
    }

    func permissionAvailable() -> Bool {
        WindowAccess.current == .all
    }

    func focusedWindow(pid: pid_t?) -> Window? {
        guard let pid, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        let app = application(pid)
        guard let element = attribute(app, kAXFocusedWindowAttribute, as: AXUIElement.self) else { return nil }
        return standardWindow(element, pid: pid)
    }

    func mainWindow(pid: pid_t) -> Window? {
        guard pid != ProcessInfo.processInfo.processIdentifier,
              let element = attribute(application(pid), kAXMainWindowAttribute, as: AXUIElement.self) else { return nil }
        return standardWindow(element, pid: pid)
    }

    func standardWindow(_ element: AXUIElement, pid: pid_t, answers: AppAnswers? = nil) -> Window? {
        guard pid != ProcessInfo.processInfo.processIdentifier,
              attribute(element, kAXRoleAttribute, as: String.self, answers: answers) == kAXWindowRole,
              attribute(element, kAXSubroleAttribute, as: String.self, answers: answers) == kAXStandardWindowSubrole,
              attribute(element, "AXFullScreen", as: Bool.self, answers: answers) != true,
              attribute(element, kAXMinimizedAttribute, as: Bool.self, answers: answers) != true else { return nil }
        return Window(pid: pid, element: element)
    }

    func readFrame(of window: Window, timeout: Float = 0.075, answers: AppAnswers? = nil) -> CGRect? {
        guard case .frame(let frame) = frame(of: window, timeout: timeout, answers: answers) else { return nil }
        return frame
    }

    func windowForDrag(server: (pid: pid_t, frame: CGRect), deadline: DispatchTime = .now() + .milliseconds(150),
                       answers: AppAnswers = AppAnswers(timeout: 0.045)) -> (Window, CGRect)? {
        let app = application(server.pid)
        let timeout = answers.timeout
        _ = AXUIElementSetMessagingTimeout(app, timeout)
        func match(_ element: AXUIElement) -> (Window, CGRect)? {
            let candidate = Window(pid: server.pid, element: element)
            guard let frame = readFrame(of: candidate, timeout: timeout, answers: answers),
                  frame.matchesWindowFrame(server.frame, tolerance: 6), DispatchTime.now() < deadline,
                  let window = standardWindow(element, pid: server.pid, answers: answers) else { return nil }
            return (window, frame)
        }
        // Native window attributes avoid descending into a browser's renderer AX tree.
        if let focused = attribute(app, kAXFocusedWindowAttribute, as: AXUIElement.self, answers: answers),
           let candidate = match(focused) { return candidate }
        if DispatchTime.now() < deadline,
           let elements = attribute(app, kAXWindowsAttribute, as: [AXUIElement].self, answers: answers) {
            var found: (Window, CGRect)?
            for element in elements {
                guard DispatchTime.now() < deadline else { return nil }
                guard let candidate = match(element) else { continue }
                if found != nil {
                    found = nil
                    break
                }
                found = candidate
            }
            if let found { return found }
        }
        return nil
    }

    func display(for frame: CGRect, in displays: [WindowDisplay]) -> WindowDisplay? {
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

    func id(for window: Window) -> WindowID? {
        windows.first { $0.value.matches(window) }?.key
    }

    func recordOwnWrite(_ window: Window, size: CGSize?, isStep: Bool = true) {
        let now = ProcessInfo.processInfo.systemUptime, key = key(window)
        ownWrites.withLock { writes in
            writes[key, default: AskedSizes(at: now)].note(size, isStep: isStep, at: now)
            if writes.count > 64 { writes = writes.filter { now - $0.value.time < AskedSizes.memory } }
        }
    }

    /// When the window was last moved or resized by Multisway, and what it was asked for lately.
    func ownWrite(_ window: Window) -> AskedSizes? {
        let key = key(window)
        return ownWrites.withLock { $0[key] }
    }

    private func updateOwnWrite(_ window: Window, _ change: @Sendable (inout AskedSizes) -> Void) {
        let key = key(window)
        ownWrites.withLock { if $0[key] != nil { change(&$0[key]!) } }
    }

    /// The window has given its answer to the size it was asked for last (`AskedSizes.arrived`).
    func noteArrival(_ window: Window) {
        updateOwnWrite(window) { $0.arrived() }
    }

    /// How long after Multisway moved or resized a window a smaller frame still counts as its answer.
    static let ownWriteGrace = 1.0

    /// Whether `observed` may be the window's answer to Multisway: at the size Multisway last asked for, give
    /// or take an app's size steps, however late; at one of the sizes it asked for lately (a slow app works through the
    /// steps of a drag, and shows an old one while the zone is back at its full size); or written a moment ago and not
    /// clearly smaller than what Multisway asked (a late answer goes toward the size asked, a tile in that moment goes
    /// well below it).
    func answersOwnWrite(_ id: WindowID, observed: CGRect, zone: CGRect?) -> Bool {
        guard let window = windows[id], let write = ownWrite(window) else { return false }
        if let size = write.size, abs(observed.width - size.width) <= Self.stepTolerance,
           abs(observed.height - size.height) <= Self.stepTolerance { return true }
        let now = ProcessInfo.processInfo.systemUptime
        if write.covers(observed.size, at: now, tolerance: Self.stepTolerance) { return true }
        guard now - write.time < Self.ownWriteGrace else { return false }
        guard let zone else { return true }
        let asked = write.size ?? stacks.member(id)?.placed.size ?? observed.size
        return !StackFrames.leavesByShrinking(observed, placed: CGRect(origin: observed.origin, size: asked), zone: zone,
                                              maximum: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
    }


    /// Whether another size than this one was asked for last, and may still be on its way. A window that has `size` gets that one then.
    func mayStillLeave(_ size: CGSize, _ window: Window) -> Bool {
        ownWrite(window)?.isAnswering(besides: size, at: ProcessInfo.processInfo.systemUptime) == true
    }

    /// Whether `size` is the window's answer to something it was asked before `target`.
    func isEarlierAnswer(_ size: CGSize, of window: Window, than target: CGSize) -> Bool {
        ownWrite(window)?.isEarlier(size, than: target, at: ProcessInfo.processInfo.systemUptime) == true
    }

    /// When a window of a smaller zone was asked to fill the screen, if that is the last size it was asked for. It has been maximized then,
    /// and what its zone has for it doesn't count until something else is wanted of it.
    func maximizedAt(_ window: Window, zone: CGRect, on display: WindowDisplay) -> TimeInterval? {
        func isFull(_ size: CGSize) -> Bool {
            abs(size.width - display.usableBounds.width) <= 2 && abs(size.height - display.usableBounds.height) <= 2
        }
        guard let write = ownWrite(window), let asked = write.size, isFull(asked), !isFull(zone.size) else { return nil }
        return write.sized
    }

    func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.25)
        return app
    }

    func attribute<T>(_ element: AXUIElement, _ name: String, as type: T.Type, answers: AppAnswers? = nil) -> T? {
        if answers?.isOver == true { return nil }
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        answers?.note(error)
        guard error == .success else { return nil }
        // AXUIElement is a CF type and needs a type-ID check before conversion.
        if type == AXUIElement.self, let value, CFGetTypeID(value) != AXUIElementGetTypeID() { return nil }
        return value as? T
    }

    /// Where a button is, asked once. ("AXFrame" isn't in Apple's headers.)
    func frame(ofButton element: AXUIElement) -> CGRect? {
        guard let value = attribute(element, "AXFrame", as: AnyObject.self), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        return AXValueGetValue(value as! AXValue, .cgRect, &frame) ? frame : nil
    }

    /// The window queue has the window in hand from here on: its app's queue doesn't touch it any more, and what it was to get through that
    /// says nothing about it now.
    /// - Parameter waits: false when what is under way there may still end.
    func takeOver(_ window: Window, waits: Bool = true) {
        let key = key(window)
        if waits { appWork.stop(key) } else { appWork.drop(key) }
        askedFrames[key] = nil
    }

    /// Asks a window where it is, from the window queue.
    func frame(of window: Window, timeout: Float = 0.25, checkingParked: Bool = false, answers: AppAnswers? = nil) -> FrameRead {
        takeOver(window)
        if checkingParked, NSRunningApplication(processIdentifier: window.pid)?.isHidden == true { return .parked }
        if answers?.isOver == true { return .unavailable }
        return Self.frame(of: window.element, timeout: timeout, checkingParked: checkingParked, answers: answers)
    }

    static func frame(of element: AXUIElement, timeout: Float, checkingParked: Bool = false, answers: AppAnswers? = nil) -> FrameRead {
        _ = AXUIElementSetMessagingTimeout(element, timeout)
        var attributes: CFArray?
        let geometry = [kAXPositionAttribute, kAXSizeAttribute]
        let keys = checkingParked ? geometry + [kAXMinimizedAttribute, "AXFullScreen"] : geometry
        let result = AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &attributes)
        answers?.note(result)
        if result == .invalidUIElement { return .closed }
        guard result == .success, let values = attributes as? [AnyObject], values.count == keys.count else { return .unavailable }
        if checkingParked, values.dropFirst(2).contains(where: { ($0 as? Bool) == true }) { return .parked }
        guard CFGetTypeID(values[0]) == AXValueGetTypeID(), CFGetTypeID(values[1]) == AXValueGetTypeID()
        else { return .unavailable }
        let position = values[0]
        let size = values[1]
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return .unavailable }
        return .frame(CGRect(origin: point, size: dimensions))
    }

    /// The window's frame, or the known one while its app is too busy to say: it does what it is asked as soon as it can.
    /// Nil for a window that is closed.
    func frame(of window: Window, orKnown known: CGRect?) -> CGRect? {
        switch frame(of: window) {
        case .frame(let frame): frame
        case .unavailable: known
        case .closed, .parked: nil
        }
    }

    /// Moves and resizes `window` to `target` and returns the frame it took, or nil when it isn't at exactly that frame
    /// yet: its app keeps a size of its own, or is only slow. It is never put back at `original`, which a slow app would do
    /// after it has taken the new frame.
    func place(_ window: Window, from original: CGRect, at target: CGRect,
                       motionRevision: Int? = nil, interactive: Bool = false,
                       knownMovable: Bool = false) -> CGRect? {
        guard displaysAreCurrent else { return nil }
        // Whoever places a window takes over from what it was asked before.
        following[key(window)] = nil
        // It has the size already, but another one asked for just before is still on its way and would come after this.
        let isUnsettled = mayStillLeave(target.size, window)
            && abs(original.width - target.width) <= 2 && abs(original.height - target.height) <= 2
        if isUnsettled { _ = setSize(target.size, of: window, isStep: false) }
        if original.matchesWindowFrame(target) { return isUnsettled ? nil : original }
        let element = window.element
        if interactive { _ = AXUIElementSetMessagingTimeout(element, 0.065) }
        var canMove = DarwinBoolean(true), canResize = DarwinBoolean(true)
        if !knownMovable {
            // An app that is too busy to say is asked all the same: it does it when it can.
            if AXUIElementIsAttributeSettable(element, kAXPositionAttribute as CFString, &canMove) == .cannotComplete { canMove = true }
            if AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &canResize) == .cannotComplete { canResize = true }
        }
        guard (original.origin == target.origin || canMove.boolValue),
              (original.size == target.size || canResize.boolValue) else { return nil }

        var current = original
        // Animate maximize and restore: this window's first move in the green button's action.
        var isAnimated = false
        if let animation, animation.window.matches(window), canMove.boolValue, canResize.boolValue {
            self.animation = nil
            isAnimated = true
            current = animateFrame(window, from: original, to: target, revision: animation.revision, fps: animation.fps)
        }
        if let motionRevision, canMove.boolValue {
            current = slide(window, from: original, toward: target.origin, revision: motionRevision,
                            timeout: interactive ? 0.065 : 0.25, interactive: interactive)
        }
        let actual = setFrame(target, of: window, from: current,
                              canMove: canMove.boolValue, canResize: canResize.boolValue, interactive: interactive)
        guard displaysAreCurrent, actual.matchesWindowFrame(target) else { return nil }
        // It shows the size of an earlier request. What it was asked last is still on its way, and would come after this.
        if mayStillLeave(target.size, window) {
            _ = setSize(target.size, of: window, isStep: false)
            return nil
        }
        if isAnimated {
            // It has been through every size of the animation. One of them shown again is no answer any more.
            updateOwnWrite(window) { $0.settled() }
        } else if abs(original.width - target.width) > 2 || abs(original.height - target.height) > 2 {
            noteArrival(window)
        }
        return actual
    }

    /// Asks a window for `target` once, without waiting for it, and returns the frame it has by then. Nil when its app doesn't
    /// answer. Whoever calls this follows a window that isn't there yet (`follow`).
    ///
    /// It takes a new size where it lies inside the usable area before and after (`StackFrames.insideOrigin`): macOS lets no
    /// window grow past the edge of the screen, and browser windows take no new size while they reach past the usable area.
    /// Mostly that is its new place. If not, it goes on there as soon as it has that size, or the smallest one its app allows.
    func ask(_ window: Window, from observed: CGRect, for target: CGRect, on display: WindowDisplay) -> CGRect? {
        // Whoever places a window takes over from what it was asked before.
        following[key(window)] = nil
        takeOver(window)
        return request(target, of: window, from: observed, on: display, patience: 0.1) { displaysAreCurrent }
    }

    /// The same from any queue, as long as `mayGoOn`.
    /// - Parameter patience: how long its app has to say what it made of that.
    func request(_ target: CGRect, of window: Window, from observed: CGRect, on display: WindowDisplay, patience: Float,
                 while mayGoOn: () -> Bool) -> CGRect? {
        func current() -> CGRect? {
            if mayGoOn(), case .frame(let frame) = Self.frame(of: window.element, timeout: patience) { frame } else { nil }
        }
        func differs(_ a: CGSize, _ b: CGSize) -> Bool { abs(a.width - b.width) > 2 || abs(a.height - b.height) > 2 }
        func isAt(_ place: CGPoint, _ frame: CGRect) -> Bool { abs(frame.minX - place.x) <= 2 && abs(frame.minY - place.y) <= 2 }
        // Also when it has the size: another one asked for just before may still be on its way, and would come after this.
        let needsSize = differs(observed.size, target.size)
            || mayStillLeave(target.size, window)
        let first = needsSize ? StackFrames.insideOrigin(from: observed.size, to: target, usable: display.usableBounds) : target.origin
        if !isAt(first, observed), mayGoOn() { _ = sendPosition(first, to: window) }
        if needsSize, mayGoOn() { _ = sendSize(target.size, to: window, isStep: false) }
        guard let shown = current() else { return nil }
        let hasTakenIt = !differs(shown.size, target.size)
        if hasTakenIt, differs(observed.size, target.size) { noteArrival(window) }
        let hasAnswered = hasTakenIt || differs(shown.size, observed.size) && !isEarlierAnswer(shown.size, of: window, than: target.size)
        let place = StackFrames.keptSizeFrame(size: shown.size, target: target, zone: target, on: display).origin
        guard hasAnswered, !isAt(place, shown), mayGoOn(), sendPosition(place, to: window) else { return shown }
        return current()
    }

    /// After a `place` that didn't land exactly: reads the window again for up to `patience` seconds and
    /// returns its frame once it is at `target` (give or take an app's size steps), else nil. Chromium and
    /// Electron apps can apply a size a few hundred milliseconds late; without this wait such a window
    /// read as refusing the size, and the old size was learned as its minimum (a window that then stayed
    /// under the Dock).
    /// `interrupted`: stops waiting (nil) as soon as it returns true.
    func awaitFrame(of window: Window, at target: CGRect, patience: TimeInterval = 0.35,
                    interrupted: (() -> Bool)? = nil) -> CGRect? {
        let started = ProcessInfo.processInfo.systemUptime
        while displaysAreCurrent, interrupted?() != true {
            if let frame = readFrame(of: window, timeout: 0.1), frame.approximates(target) || frame.matchesWindowFrame(target) {
                return frame
            }
            guard ProcessInfo.processInfo.systemUptime - started < patience else { return nil }
            Thread.sleep(forTimeInterval: 0.07)
        }
        return nil
    }

    /// `place` for a move that isn't part of a drag, with `awaitFrame`'s patience before a window counts as
    /// refusing. Returns the frame it took (nil when it didn't take `target`) and the frame it has now.
    /// A refusal is logged with the frame asked for and the frame obtained.
    ///
    /// `usable` is the usable area of the window's display. A window that would reach past it on its way
    /// takes its new size inside it first (`fitFromInside`), before and, once more, after the usual attempt;
    /// one that rounded its size up past it is asked once for a size that rounds down (`stepDown`). Only
    /// what the window does after that counts as refusing.
    /// `interrupted`: the wait ends as soon as it returns true, and nothing is concluded (nil, nil).
    func placeConfirmed(_ window: Window, from original: CGRect, at target: CGRect, usable: CGRect,
                        context: String, patience: TimeInterval = 0.35,
                        interrupted: (() -> Bool)? = nil) -> (placed: CGRect?, obtained: CGRect?) {
        var start = original
        if let fitted = fitFromInside(window, from: original, at: target, usable: usable) {
            if fitted.approximates(target) { return (fitted, fitted) }
            start = fitted
        }
        guard displaysAreCurrent else { return (nil, nil) }
        if let placed = place(window, from: start, at: target) { return (placed, placed) }
        guard displaysAreCurrent else { return (nil, nil) }
        // A window that answered at once with a size rounded to its steps isn't slow: no need to wait. (One that is
        // only passing through that size isn't standing still.)
        if let answered = readFrame(of: window, timeout: 0.1),
           StackFrames.steppedDown(asked: target.size, obtained: answered.size, before: original.size,
                                   stepTolerance: Self.stepTolerance) != nil,
           !isEarlierAnswer(answered.size, of: window, than: target.size), standsStill(window, at: answered),
           let stepped = stepDown(window, from: answered, asked: target, before: original.size, usable: usable) {
            return (stepped, stepped)
        }
        if let settled = awaitFrame(of: window, at: target, patience: patience, interrupted: interrupted) { return (settled, settled) }
        if interrupted?() == true { return (nil, nil) }
        var obtained = readFrame(of: window, timeout: 0.1)
        if var current = obtained {
            // The attempt itself may have left it reaching past (moved down before a slow shrink landed).
            if let fitted = fitFromInside(window, from: current, at: target, usable: usable) {
                if fitted.approximates(target) { return (fitted, fitted) }
                current = fitted
            }
            if !isEarlierAnswer(current.size, of: window, than: target.size), standsStill(window, at: current),
               let stepped = stepDown(window, from: current, asked: target, before: original.size, usable: usable) {
                return (stepped, stepped)
            }
            obtained = readFrame(of: window, timeout: 0.1) ?? current
        }
        if let obtained, !obtained.matchesWindowFrame(target) {
            log.notice("Fit (\(context, privacy: .public)): pid \(window.pid, privacy: .public) asked for \(Self.text(target), privacy: .public), has \(Self.text(obtained), privacy: .public) (last size write: AX result \(self.lastSizeWrite.rawValue, privacy: .public))")
        }
        return (nil, obtained)
    }

    /// Whether the window still has that frame a moment later.
    func standsStill(_ window: Window, at frame: CGRect) -> Bool {
        Thread.sleep(forTimeInterval: 0.05)
        return readFrame(of: window, timeout: 0.1)?.matchesWindowFrame(frame, tolerance: 0.5) == true
    }

    /// Takes `target` in three steps when taking it in place would leave the window reaching past `usable`
    /// for a while (`StackFrames.stagingOrigin`): moved inside, given the new size there (waited for, as a
    /// slow app applies it late), then moved to `target` once the size is in. A window that keeps its size
    /// even inside stays there; the caller decides what follows. Returns the frame it has, or nil when no
    /// such steps were needed.
    func fitFromInside(_ window: Window, from observed: CGRect, at target: CGRect, usable: CGRect) -> CGRect? {
        guard displaysAreCurrent, let stage = StackFrames.stagingOrigin(observed: observed, target: target, usable: usable)
        else { return nil }
        following[key(window)] = nil
        var current = observed
        if abs(stage.x - current.minX) > 2 || abs(stage.y - current.minY) > 2 {
            guard setPosition(stage, of: window) else { return nil }
            current = settledFrame(of: window, matching: { abs($0.minX - stage.x) <= 2 && abs($0.minY - stage.y) <= 2 })
                ?? current
        }
        guard displaysAreCurrent else { return nil }
        if abs(current.width - target.width) > 2 || abs(current.height - target.height) > 2 || mayStillLeave(target.size, window) {
            _ = setSize(target.size, of: window, isStep: false)
            current = awaitFrame(of: window, at: CGRect(origin: current.origin, size: target.size))
                ?? readFrame(of: window, timeout: 0.1) ?? current
        }
        guard displaysAreCurrent else { return nil }
        // Down to `target` only at a size that fits there; else it stays inside, at the size it kept.
        let landing = CGRect(origin: target.origin, size: current.size)
        if !StackFrames.overflows(landing, usable: usable),
           abs(current.minX - target.minX) > 2 || abs(current.minY - target.minY) > 2, setPosition(target.origin, of: window) {
            current = settledFrame(of: window, matching: { abs($0.minX - target.minX) <= 2 && abs($0.minY - target.minY) <= 2 })
                ?? current
        }
        trace("fit: pid \(window.pid) from \(observed) through \(stage) to \(target): has \(current)")
        return current
    }

    /// A window that sizes in steps and came out at `current`, a little larger than `asked` and past
    /// `usable`, is asked once for a size that rounds down (`StackFrames.steppedDown`; `before` is its size
    /// before it was asked). Returns its frame when it then lies inside `usable` at about `asked` (give or
    /// take its steps), else nil.
    func stepDown(_ window: Window, from current: CGRect, asked: CGRect, before: CGSize, usable: CGRect) -> CGRect? {
        guard displaysAreCurrent, StackFrames.overflows(current, usable: usable),
              let smaller = StackFrames.steppedDown(asked: asked.size, obtained: current.size, before: before,
                                                    stepTolerance: Self.stepTolerance) else { return nil }
        let ask = CGRect(origin: asked.origin, size: smaller)
        guard let stepped = place(window, from: current, at: ask) ?? readFrame(of: window, timeout: 0.1),
              !StackFrames.overflows(stepped, usable: usable), stepped.approximates(asked) else { return nil }
        trace("fit: pid \(window.pid) rounded \(asked.size) up to \(current.size); asked for \(smaller), has \(stepped.size)")
        return stepped
    }

    /// For a window whose app refuses a zone's size (a minimum, maximum or fixed window size): keeps
    /// the size the app allows and lines the window up with the zone's top-left corner, shifted only
    /// as far as needed to stay on the display. Returns its frame, or nil if it could not be put there.
    /// It is only moved: a size written here would undo one its app is still taking in.
    func settle(_ window: Window, inZone zone: CGRect, of zoneFrame: CGRect, on display: WindowDisplay) -> CGRect? {
        guard let current = readFrame(of: window) else { return nil }
        // Below a tab bar the window keeps its top under the strip (`StackFrames.keptSizeFrame`).
        let anchored = StackFrames.keptSizeFrame(size: current.size, target: zone, zone: zoneFrame, on: display)
        if current.matchesWindowFrame(anchored) { return current }
        func isThere(_ frame: CGRect) -> Bool { abs(frame.minX - anchored.minX) <= 2 && abs(frame.minY - anchored.minY) <= 2 }
        guard setPosition(anchored.origin, of: window), let moved = settledFrame(of: window, matching: isThere), isThere(moved),
              display.hasReachableTitleBar(moved) else { return nil }
        return moved
    }

    func slide(_ window: Window, from original: CGRect, toward target: CGPoint,
                       revision: Int, timeout: Float, interactive: Bool) -> CGRect {
        let dx = target.x - original.minX
        let dy = target.y - original.minY
        guard hypot(dx, dy) >= 32, !MotionPreference.reduce,
              displayState.withLock({ $0.inputRevision == revision }),
              AXUIElementSetMessagingTimeout(window.element, 0.045) == .success else { return original }

        // AX controls other apps' windows. Use a small, time-bounded sequence of position
        // writes on the worker, then let normal placement verify size and position.
        let started = ProcessInfo.processInfo.systemUptime
        var moved = false
        let steps = interactive ? 3 : 5
        let interval: TimeInterval = interactive ? 0.011 : 0.015
        for step in 1...steps {
            let deadline = started + Double(step - 1) * interval
            let delay = deadline - ProcessInfo.processInfo.systemUptime
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            guard displaysAreCurrent, displayState.withLock({ $0.inputRevision == revision }) else { break }
            if ProcessInfo.processInfo.systemUptime > deadline + 0.012 { continue }
            let t = CGFloat(step) / CGFloat(steps + 1)
            let eased = t * t * (3 - 2 * t)
            let point = CGPoint(x: original.minX + dx * eased, y: original.minY + dy * eased)
            guard setPosition(point, of: window) else { break }
            moved = true
        }

        _ = AXUIElementSetMessagingTimeout(window.element, timeout)
        if moved, displaysAreCurrent, let measured = readFrame(of: window, timeout: timeout) { return measured }
        return original
    }

    /// Moves a window from the window queue.
    func setPosition(_ point: CGPoint, of window: Window) -> Bool {
        takeOver(window)
        return sendPosition(point, to: window)
    }

    func sendPosition(_ point: CGPoint, to window: Window) -> Bool {
        stopGliding(window.pid)
        recordOwnWrite(window, size: nil)
        var origin = point
        guard let value = AXValueCreate(.cgPoint, &origin) else { return false }
        let answer = AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, value)
        updateOwnWrite(window) { $0.isUnanswered = answer == .cannotComplete }
        return answer == .success
    }

    /// Whether the window's app gave no answer to the last move or resize.
    func isUnanswered(_ window: Window) -> Bool {
        ownWrite(window)?.isUnanswered == true
    }

    /// Whether the window's app is still busy with what it was asked last. A step of a drag is left out then, and the next
    /// one that gets through is the newest: macOS keeps only a few requests for an app that doesn't answer, and each of
    /// them would hold up everything else.
    func isBusy(_ window: Window) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        guard let writes = ownWrite(window), writes.isUnanswered else { return false }
        guard now >= writes.nextQuestion else { return true }
        guard readFrame(of: window, timeout: 0.02) == nil else {
            updateOwnWrite(window) { $0.isUnanswered = false }
            _ = AXUIElementSetMessagingTimeout(window.element, 0.075)
            return false
        }
        updateOwnWrite(window) { $0.nextQuestion = now + 0.06 }
        return true
    }

    func setFrame(_ target: CGRect, of window: Window, from original: CGRect,
                          canMove: Bool, canResize: Bool, interactive: Bool) -> CGRect {
        var actual = original
        // macOS can clamp a position until the window has resized. Correct any
        // remaining difference using the measured frame rather than repeating every write.
        for _ in 0..<2 {
            guard displaysAreCurrent, permissionAvailable(), !actual.matchesWindowFrame(target) else { break }
            let updated: CGRect?
            if interactive {
                updated = writeInteractiveFrame(target, of: window, from: actual, canMove: canMove, canResize: canResize)
            } else {
                updated = setPositionAndSize(target, of: window, from: actual,
                                             canMove: canMove, canResize: canResize)
            }
            // Nothing has changed: asking again changes nothing either. A slow app is still taking it in.
            guard let updated, updated != actual else { break }
            actual = updated
        }
        return actual
    }

    func writeInteractiveFrame(_ target: CGRect, of window: Window, from original: CGRect,
                                       canMove: Bool, canResize: Bool) -> CGRect? {
        guard submitInteractiveFrame(target, of: window, from: original, canMove: canMove, canResize: canResize)
        else { return nil }
        return settledFrame(of: window, interactive: true, matching: { $0.matchesWindowFrame(target) })
    }

    func submitInteractiveFrame(_ target: CGRect, of window: Window, from original: CGRect,
                                        canMove: Bool, canResize: Bool) -> Bool {
        let moved = canMove && (abs(original.minX - target.minX) > 2 || abs(original.minY - target.minY) > 2)
        let resized = canResize && (abs(original.width - target.width) > 2 || abs(original.height - target.height) > 2)
        let reduced = CGSize(width: min(target.width, original.width), height: min(target.height, original.height))
        // Submit an ordered set of writes, then verify the resulting frame once.
        let shrinkFirst = moved && resized && reduced != original.size
        if shrinkFirst { _ = setSize(reduced, of: window) }
        guard displaysAreCurrent else { return false }
        if moved { _ = setPosition(target.origin, of: window) }
        guard displaysAreCurrent else { return false }
        if resized && (!shrinkFirst || reduced != target.size) { _ = setSize(target.size, of: window) }
        return true
    }

    func setPositionAndSize(_ target: CGRect, of window: Window, from original: CGRect,
                                    canMove: Bool, canResize: Bool) -> CGRect? {
        var actual = original
        // An oversized window can be clamped before it reaches the destination.
        // Shrink only the dimensions that need it before moving across the desktop.
        let reducedSize = CGSize(width: min(target.width, original.width), height: min(target.height, original.height))
        if canResize, target.origin != original.origin, reducedSize != original.size {
            actual = resize(window, to: reducedSize, from: actual, isStep: reducedSize != target.size)
        }
        guard displaysAreCurrent else { return nil }
        if canMove, abs(actual.minX - target.minX) > 2 || abs(actual.minY - target.minY) > 2 {
            if setPosition(target.origin, of: window) {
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

    /// Resizes a window from the window queue.
    func setSize(_ dimensions: CGSize, of window: Window, isStep: Bool = true) -> Bool {
        takeOver(window)
        lastSizeWrite = sendSize(dimensions, to: window, isStep: isStep)
        return lastSizeWrite == .success
    }

    func sendSize(_ dimensions: CGSize, to window: Window, isStep: Bool = true) -> AXError {
        stopGliding(window.pid)
        recordOwnWrite(window, size: dimensions, isStep: isStep)
        var size = dimensions
        guard let value = AXValueCreate(.cgSize, &size) else { return .failure }
        let answer = AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, value)
        updateOwnWrite(window) { $0.isUnanswered = answer == .cannotComplete }
        return answer
    }

    func resize(_ window: Window, to target: CGSize, from original: CGRect, isStep: Bool = false) -> CGRect {
        guard setSize(target, of: window, isStep: isStep) else { return original }
        return settledFrame(of: window, matching: {
            abs($0.width - target.width) <= 2 && abs($0.height - target.height) <= 2
        }) ?? original
    }

    func settledFrame(of window: Window, interactive: Bool = false,
                              matching expected: (CGRect) -> Bool) -> CGRect? {
        let timeout: Float = interactive ? 0.065 : 0.25
        guard var actual = readFrame(of: window, timeout: timeout) else { return nil }
        if expected(actual) { return actual }
        // An acknowledged AX write can take another display frame to become observable.
        let waits: [TimeInterval] = interactive ? [0.008, 0.014, 0.020] : [0.12]
        for wait in waits {
            Thread.sleep(forTimeInterval: wait)
            guard displaysAreCurrent, let measured = readFrame(of: window, timeout: timeout) else { return nil }
            actual = measured
            if expected(actual) { break }
        }
        return actual
    }
}
