import AppKit
import OSLog

/// An event tap for the whole session that can keep events from the apps, on the main run loop.
///
/// macOS passes events through such a tap one by one and waits for each answer. So it must not simply be taken away:
/// an event that waits in it at that moment is lost, and if it is only switched off, the next event overtakes the
/// waiting one (measured on macOS 27.3). `end` waits for a quiet moment.
@MainActor
final class FilterTap {
    /// All there are. macOS has only a pointer to each, so it has to stay until `remove`.
    private static var all: [FilterTap] = []
    /// When each kind of event last came to any of these taps, from where it may still be on its way to the next.
    private static var last: [UInt32: TimeInterval] = [:]
    /// How many events were given back.
    private static var givenBack: Int64 = 0
    private let name: String
    private let types: [CGEventType]
    private let replayTag: Int64?
    private let keeps: (CGEventType, CGEvent) -> Bool
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var ending: DispatchWorkItem?
    /// Switched off by `end`, not by macOS.
    private var isOff = false
    /// When this tap last had an answer for macOS. The next event waits here since then at the longest.
    private var answeredAt: TimeInterval = 0
    /// Events given back that have not come through this tap yet, and when the last of them was sent.
    private var returning: [(type: CGEventType, mark: Int64, point: CGPoint)] = []
    private var givenBackAt: TimeInterval = 0

    /// `keeps` is asked about each event of `types`, before any app gets it: true keeps it from them. It is not asked
    /// again about what it gave back with this `replayTag`. It is also told what macOS says when it switches the tap off
    /// (`.tapDisabledByTimeout`, `.tapDisabledByUserInput`). After a freeze `receive` mostly notices it first. Nil if
    /// macOS refuses.
    init?(_ name: String, _ types: [CGEventType], replayTag: Int64? = nil,
          keeps: @escaping (CGEventType, CGEvent) -> Bool) {
        self.name = name
        self.types = types
        self.replayTag = replayTag
        self.keeps = keeps
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            // This callback runs on the main run loop installed below.
            nonisolated(unsafe) let event = event
            let kept = MainActor.assumeIsolated {
                Unmanaged<FilterTap>.fromOpaque(context).takeUnretainedValue().receive(type, event)
            }
            return kept ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        EventAccess.tapCreated(name, listenOnly: false, tap: created)
        guard let created, let source = CFMachPortCreateRunLoopSource(nil, created, 0) else {
            if let created { CFMachPortInvalidate(created) }
            Logger(subsystem: "com.multisway.app", category: "EventAccess").error("Could not install the event tap \(name, privacy: .public)")
            return nil
        }
        port = created
        self.source = source
        Self.all.append(self)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    /// Asked of macOS, which can switch a tap off by itself.
    var isOn: Bool { port.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /// Switches it on again, also while it is ending. False if it is gone.
    @discardableResult
    func turnOn() -> Bool {
        ending?.cancel()
        ending = nil
        isOff = false
        guard let port, CFMachPortIsValid(port) else { return false }
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    /// Switches the tap off in a quiet moment, and removes it in the next one. Until then `keeps` is still asked about
    /// what comes.
    func end() {
        guard ending == nil else { return }
        whenQuiet { [self] in
            isOff = true
            if let port { CGEvent.tapEnable(tap: port, enable: false) }
            whenQuiet { [self] in remove() }
        }
    }

    /// Sends the apps an event that was kept from them. Until it has come through the taps with the same `replayTag`,
    /// what else they let through goes behind it: a release that already waits there must not come before its press.
    static func giveBack(_ event: CGEvent, replayTag: Int64) {
        givenBack += 1
        // The number tells them apart. An event keeps its first mark, for example another tool's: then this does nothing
        // (measured on macOS 27.3).
        event.setIntegerValueField(.eventSourceUserData, value: replayTag << 8 | givenBack & 0xff)
        let mark = event.getIntegerValueField(.eventSourceUserData)
        let taps = all.filter { $0.replayTag == replayTag }
        for tap in taps { tap.returning.append((event.type, mark, event.location)) }
        event.post(tap: .cgSessionEventTap)
        // Only now, so it is later than what is already on its way.
        for tap in taps { tap.givenBackAt = now }
    }

    /// When Multisway quits. There is no time to wait then.
    static func removeAll() {
        let taps = all
        for tap in taps { tap.remove() }
    }

    /// After 10 ms without an event of this tap's kinds, and with none waiting in it.
    private func whenQuiet(_ step: @escaping () -> Void) {
        let look = DispatchWorkItem { [self] in
            let quiet = types.allSatisfy { Self.now - Self.last[$0.rawValue, default: 0] >= 0.01 }
            if quiet, port?.hasWaitingEvent != true { step() } else { whenQuiet(step) }
        }
        ending = look
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10), execute: look)
    }

    private func remove() {
        guard let port else { return }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(port)
        source = nil
        self.port = nil
        ending = nil
        Self.all.removeAll { $0 === self }
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard type != .tapDisabledByTimeout, type != .tapDisabledByUserInput else {
            // `end` switches it off by itself. Nobody needs to know about that.
            return (ending == nil || type == .tapDisabledByTimeout) && keeps(type, event)
        }
        Self.last[type.rawValue] = Self.now
        defer { answeredAt = Self.now }
        EventAccess.received(name, type)
        EventAccess.answered(name, type, event)
        guard !isOff, Self.now - Self.time(of: event) > 0.2, !isOn else { return isKept(type, event) }

        // Multisway was frozen for a second, and macOS gave up on this tap. It would say so only with the next event.
        EventAccess.timedOut(name)
        if ending == nil { turnOn() }
        guard let (release, isOld) = lostRelease(type, event) else { return isKept(type, event) }
        if isOld {
            // It would only get in the way of what the apps have by now. But the monitor has to know that its drag is
            // over.
            if Self.isDrag(type), isKept(type, event) { _ = isKept(release.type, release) }
            return true
        }
        // Without the release a drag would go on, and an app would think the button is still down.
        let kept = isKept(type, event)
        if !(kept && isKept(release.type, release)) {
            EventAccess.posting("\(name) release", release.type, to: .cgSessionEventTap)
            let pointer = CGEvent(source: nil)?.location
            release.post(tap: .cgSessionEventTap)
            // The pointer may go along, but it has moved on since.
            if let pointer, pointer != release.location {
                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: pointer, mouseButton: .left)?
                    .post(tap: .cgSessionEventTap)
            }
        }
        return kept
    }

    private func isKept(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let mark = event.getIntegerValueField(.eventSourceUserData)
        if let index = returning.firstIndex(where: { $0.type == type && $0.mark == mark }) {
            // They come in their order. What is missing before this one won't come any more.
            returning.removeSubrange(...index)
            if returning.isEmpty { EventAccess.postArrived("\(name) replay", seenBy: name, type) }
            return false
        }
        if mark >> 8 == replayTag { return false }
        let time = Self.time(of: event)
        if let missing = returning.first, missing.type == type, (givenBackAt..<givenBackAt + 0.5).contains(time),
           hypot(missing.point.x - event.location.x, missing.point.y - event.location.y) < 1 {
            // Another tool kept the one that is missing, and sends this one instead.
            returning.removeFirst()
            return false
        }
        if keeps(type, event) { return true }
        // An event that a program sends gets its time only when macOS passes it on, so a bit later counts too. The limits
        // are for a tool that keeps what is given back, or sends it anew at another place: that has to end.
        guard let replayTag, !returning.isEmpty, returning.count < 500, time < givenBackAt + 0.1,
              let copy = event.copy() else { return false }
        Self.giveBack(copy, replayTag: replayTag)
        return true
    }

    /// The release that belongs to a press or a drag on which macOS gave up, if the button or the key was let go. Nil if
    /// it is still down. Then this one goes on, also in place of a press that got lost behind it.
    ///
    /// macOS gives up after a second. What came behind the event until then is gone, what came later went past this tap
    /// (measured on macOS 27.3). `isOld`: so the apps already have a newer press, or the release of this drag.
    private func lostRelease(_ type: CGEventType, _ event: CGEvent) -> (release: CGEvent, isOld: Bool)? {
        let press: CGEventType, release: CGEventType, isDown: Bool
        switch type {
        case .leftMouseDown, .leftMouseDragged:
            (press, release) = (.leftMouseDown, .leftMouseUp)
            isDown = CGEventSource.buttonState(.combinedSessionState, button: .left)
        case .rightMouseDown, .rightMouseDragged:
            (press, release) = (.rightMouseDown, .rightMouseUp)
            isDown = CGEventSource.buttonState(.combinedSessionState, button: .right)
        case .keyDown:
            let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            (press, release) = (.keyDown, .keyUp)
            isDown = CGEventSource.keyState(.combinedSessionState, key: key)
        default:
            return nil
        }
        let gaveUp = max(Self.time(of: event), answeredAt) + 1
        func wentPast(_ type: CGEventType) -> Bool {
            Self.now - CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type) > gaveUp
        }
        // Not for keys: macOS doesn't tell which one it was.
        let hasNewPress = type != .keyDown && wentPast(press)
        let isOld = hasNewPress || Self.isDrag(type) && wentPast(release)
        guard isOld || !isDown, let copy = event.copy() else { return nil }
        copy.type = release
        // A press ends where it was. A drag ends where the pointer is by now, that is closest to where it was let go.
        // After a new press the pointer is already at something else.
        if Self.isDrag(type), !hasNewPress, let pointer = CGEvent(source: nil)?.location { copy.location = pointer }
        return (copy, isOld)
    }

    private static func isDrag(_ type: CGEventType) -> Bool { type == .leftMouseDragged || type == .rightMouseDragged }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// When it happened, on the same clock as `now`.
    private static func time(of event: CGEvent) -> TimeInterval {
        event.timestamp > 0 ? TimeInterval(event.timestamp) / 1_000_000_000 : now
    }
}

private extension CFMachPort {
    /// Whether an event waits at this tap for Multisway's answer.
    var hasWaitingEvent: Bool {
        var status = mach_port_status_t()
        var count = mach_msg_type_number_t(MemoryLayout<mach_port_status_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &status) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                mach_port_get_attributes(mach_task_self_, CFMachPortGetPort(self), MACH_PORT_RECEIVE_STATUS, $0, &count)
            }
        }
        return result == KERN_SUCCESS && status.mps_msgcount > 0
    }
}
