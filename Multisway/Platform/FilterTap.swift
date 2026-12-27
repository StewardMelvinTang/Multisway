import AppKit
import OSLog

/// An event tap for the whole session that can keep events from the apps, on the main run loop.
///
/// macOS passes events through such a tap one by one and waits for each answer. So it must not simply be taken away:
/// an event that waits in it at that moment is lost, and if it is only switched off, the next event overtakes the
/// waiting one (measured on macOS 27.3). `end` waits for a quiet moment.
///
/// What an answer about an event waits for has to come by the run loop, as the events do: see `MainLoop`.
@MainActor
final class FilterTap {
    /// How long an event may be kept while the app under it is asked about it. Then the app gets it, unchanged.
    ///
    /// Waiting costs nothing where the event is almost certainly for Multisway: an app that is too busy to answer is
    /// also too busy to use the event, because its main thread does both.
    nonisolated static let patience: TimeInterval = 1
    /// The presses that were held lately, since when, and when each was given back.
    private static var heldLately: [(type: CGEventType, point: CGPoint, since: TimeInterval, givenBack: TimeInterval?)] = []
    /// All there are. macOS has only a pointer to each, so it has to stay until `remove`.
    private static var all: [FilterTap] = []
    /// When each kind of event last came to any of these taps, from where it may still be on its way to the next.
    private static var last: [UInt32: TimeInterval] = [:]
    /// How many events were given back.
    private static var givenBack: Int64 = 0
    /// Where the pointer was before events were given back that are still on their way.
    private static var restingPointer: CGPoint?
    private let name: String
    private let types: [CGEventType]
    private let replayTag: Int64?
    private let keeps: (CGEventType, CGEvent) -> Bool
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var ending: Timer?
    /// Switched off by `end`, not by macOS.
    private var isOff = false
    /// Switched off by `rest`.
    private var isResting = false
    /// When this tap last had an answer for macOS. The next event waits here since then at the longest.
    private var answeredAt: TimeInterval = 0
    /// Events given back that have not come through this tap yet, and when the last of them was sent.
    private var returning: [(type: CGEventType, mark: Int64, point: CGPoint, clickState: Int64)] = []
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
        ending?.invalidate()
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

    /// How long `press` may be held by the monitor that gets it now: `patience`, less what another monitor has already taken.
    /// One that was given back comes to the next monitor as a press of its own, or again to the same one by another tool.
    static func patience(for press: CGEvent) -> TimeInterval {
        heldLately.removeAll { now - $0.since > 2 * patience }
        for last in heldLately where last.type == press.type && hypot(last.point.x - press.location.x, last.point.y - press.location.y) < 1 {
            if let givenBack = last.givenBack, now - givenBack < 0.5 { return max(0, patience - (givenBack - last.since)) }
        }
        heldLately.append((press.type, press.location, now, nil))
        return patience
    }

    /// Whether a press held `since` then has nothing to do with what is on screen by now: another window is where it was made
    /// than the one it was for (`window`), or `isOvertaken`. Given back, it would hit the wrong thing.
    static func isOutdated(_ press: CGEvent, window: CGWindowID?, since: TimeInterval) -> Bool {
        pressedWindow(at: press.location) != window || isOvertaken(press, since: since)
    }

    /// Whether another button has been pressed since, or `isTooLate`.
    static func isOvertaken(_ press: CGEvent, since: TimeInterval) -> Bool {
        let others: [CGEventType] = [press.type == .rightMouseDown ? .leftMouseDown : .rightMouseDown, .otherMouseDown]
        return isTooLate(since: since) || others.contains {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < now - since
        }
    }

    /// Nothing is held for longer than `patience`. So Multisway was frozen meanwhile, and newer clicks may have gone past.
    static func isTooLate(since: TimeInterval) -> Bool { now - since > patience + 0.3 }

    /// Sends the apps the events that were kept from them, in their order. Until they have come through the taps with the
    /// same `replayTag`, what else those let through goes behind them: a release that already waits there must not come
    /// before its press.
    static func giveBack(_ held: [CGEvent], replayTag: Int64) {
        // Of moves in a row only the last counts: the others would send the pointer along the whole way once more.
        let events = held.indices.filter { !(isDrag(held[$0].type) && held.indices.contains($0 + 1) && held[$0 + 1].type == held[$0].type) }.map { held[$0] }
        let taps = all.filter { $0.replayTag == replayTag }
        let onTheirWay = taps.contains { !$0.returning.isEmpty && now < $0.givenBackAt + 0.1 }
        let pointer = onTheirWay ? restingPointer : CGEvent(source: nil)?.location
        restingPointer = pointer
        if let press = events.first, let index = heldLately.lastIndex(where: { $0.type == press.type && $0.point == press.location }) {
            heldLately[index].givenBack = now
        }
        for event in events {
            givenBack += 1
            // The number tells them apart. An event keeps its first mark, for example another tool's: then this does
            // nothing (measured on macOS 27.3).
            event.setIntegerValueField(.eventSourceUserData, value: replayTag << 8 | givenBack & 0xff)
            let mark = event.getIntegerValueField(.eventSourceUserData)
            for tap in taps { tap.returning.append((event.type, mark, event.location, event.getIntegerValueField(.mouseEventClickState))) }
            event.post(tap: .cgSessionEventTap)
        }
        // Only now, so it is later than what is already on its way.
        for tap in taps { tap.givenBackAt = now }
        if let last = events.last { putPointerBack(to: pointer, after: last) }
    }

    /// The pointer goes along with an event that is sent late. When the button is up again it has moved on since, and
    /// goes back to where it was a moment ago. While the button is down, each of its moves is an event of its own.
    private static func putPointerBack(to pointer: CGPoint?, after event: CGEvent) {
        guard event.type == .leftMouseUp || event.type == .rightMouseUp, let pointer, pointer != event.location else { return }
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: pointer, mouseButton: .left)?
            .post(tap: .cgSessionEventTap)
    }

    /// Switches all of them off for a moment, before the main thread waits for something that isn't in Multisway's hands.
    /// They come back after a second, or when the thread is free again. Until then every click would wait with it. A drag
    /// that is going on ends here, because its release goes past.
    static func rest() {
        for tap in all where tap.isOn && tap.ending == nil {
            if let event = CGEvent(source: nil) { _ = tap.keeps(.tapDisabledByTimeout, event) }
            tap.isResting = true
            if let port = tap.port { CGEvent.tapEnable(tap: port, enable: false) }
            // What it gave back just now goes past it too.
            tap.returning = []
            MainLoop.run(after: 1) {
                tap.isResting = false
                if tap.ending == nil { tap.turnOn() }
            }
        }
    }

    /// When Multisway quits. There is no time to wait then.
    static func removeAll() {
        let taps = all
        for tap in taps { tap.remove() }
    }

    /// After 10 ms without an event of this tap's kinds, and with none waiting in it.
    private func whenQuiet(_ step: @escaping () -> Void) {
        ending = MainLoop.run(after: 0.01) { [self] in
            let quiet = types.allSatisfy { Self.now - Self.last[$0.rawValue, default: 0] >= 0.01 }
            if quiet, port?.hasWaitingEvent != true { step() } else { whenQuiet(step) }
        }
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
            if type == .tapDisabledByTimeout { EventAccess.timedOut(name) }
            // `end` and `rest` switch it off by themselves. Nobody needs to know about that.
            return (ending == nil && !isResting || type == .tapDisabledByTimeout) && keeps(type, event)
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
            Self.putPointerBack(to: pointer, after: release)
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
        // Another tap of Multisway gave it back and still waits for it, so that one comes after this one, which has had it before.
        if Self.all.contains(where: { $0 !== self && $0.waits(for: type, mark, at: event.location) }) { return false }
        let time = Self.time(of: event)
        if let missing = returning.first, missing.type == type, (givenBackAt..<givenBackAt + 0.5).contains(time),
           hypot(missing.point.x - event.location.x, missing.point.y - event.location.y) < 1,
           event.getIntegerValueField(.mouseEventClickState) <= missing.clickState {
            // Another tool kept the one that is missing, and sends this one instead. Its time alone doesn't prove that: a
            // program's event gets one only when macOS comes to it. But the next click of a double-click has a higher number.
            returning.removeFirst()
            return false
        }
        if keeps(type, event) { return true }
        // An event that a program sends gets its time only when macOS passes it on, so a bit later counts too. The limits
        // are for a tool that keeps what is given back, or sends it anew at another place: that has to end.
        guard let replayTag, !returning.isEmpty, returning.count < 2_000, time < givenBackAt + 0.1,
              let copy = event.copy() else { return false }
        Self.giveBack([copy], replayTag: replayTag)
        return true
    }

    private func waits(for type: CGEventType, _ mark: Int64, at point: CGPoint) -> Bool {
        returning.contains { $0.type == type && $0.mark == mark && hypot($0.point.x - point.x, $0.point.y - point.y) < 1 }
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
