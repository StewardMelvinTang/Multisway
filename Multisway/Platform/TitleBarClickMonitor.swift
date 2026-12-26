import AppKit
import OSLog

/// Green button maximizes (Settings → Window Stacks → Maximized Windows).
///
/// A filtering session event tap, installed only while the setting is on and Accessibility is granted, whatever other
/// window tools are running. It needs no permission beyond Accessibility, like the move-from-anywhere tap. It stays
/// first in line among the session's filtering taps (`EventTapOrder`): a tool that installs its own later would see
/// the clicks first and could keep them. For each left press it:
/// 1. finds the window under the pointer from the window server (`pressedWindow`, as title-bar drags
///    do) and asks `TitleBarClick.isCandidate` whether the press could be on the green button: near the top left
///    of a window. Any other press passes at once, with no Accessibility call.
/// 2. holds a candidate press back and asks the app, on a queue of its own, what is under it (`titleBarHit`).
///    Nothing waits on Accessibility inside the tap.
/// 3. if it is the green button (`TitleBarClick.verdict`), keeps the press and its release from the app and
///    maximizes or restores the window on release (or native full screen for ⌥-click). Otherwise, or after
///    `holdLimit`, it posts the held press, and whatever followed it, to the app unchanged. A double-click on
///    the title bar is never taken: it stays macOS's (Zoom or Fill, Desktop & Dock).
/// Moving the pointer is never touched, so the green button's hover menu keeps working; only its press-and-hold
/// menu is gone while Green button maximizes is on (the press is taken).
/// A press where the green button usually is that isn't taken over logs one line with the reason.
@MainActor
final class TitleBarClickMonitor {
    private struct Pending {
        let token = UUID()
        let down: CGEvent
        var following: [CGEvent] = []
        var released = false
        let point: CGPoint
        let pid: pid_t
        let clickState: Int64
        let option: Bool
        let likely: Bool
    }

    private struct Owned {
        let verdict: TitleBarClick.Verdict
        let point: CGPoint
        let pid: pid_t
    }

    /// How long a press may be held while the app is asked what is under it. A slow app gets its click back.
    static let holdLimit = 150
    private static let replayTag: Int64 = 0x4d53_5442_4331
    private let log = Logger(subsystem: "com.multisway.app", category: "TitleBarClick")
    private let windows: WindowController
    private let layout: () -> DisplayLayouts
    private var tap: CFMachPort?
    private var tapNumber: UInt32?
    private var source: CFRunLoopSource?
    private var greenButton = false
    private var pending: Pending?
    private var owned: Owned?
    private static let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    private static let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
    private let watch = EventTapWatch()
    private var order = EventTapOrder()
    /// The tap should move to the front, but a press is being handled: done once it ends.
    private var orderCheckWaiting = false
    /// A press just handed back to the app, so it isn't held again when another tap posts it anew.
    private var handedBack: (point: CGPoint, time: TimeInterval)?

    init(windows: WindowController, layout: @escaping () -> DisplayLayouts) {
        self.windows = windows
        self.layout = layout
    }

    /// Reads the setting and the permission again, and installs or removes the tap.
    /// `active`: the session is in use (not asleep, no layout editor), as for moving from anywhere.
    func refresh(active: Bool) {
        greenButton = MaximizedWindowsPreference.greenButton
        if active && greenButton && AccessibilityPermission.isGranted {
            if tap.map({ CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) }) != true {
                removeTap()
                install()
            }
            watch.start { [weak self] in self?.keepInFront() }
            keepInFront()
        } else {
            stop()
        }
    }

    /// Creates the tap again at the head when a tap that could keep clicks from it is ahead. Called when an app adds a
    /// tap, and with `refresh` (an app came forward, wake, the menu).
    private func keepInFront() {
        guard tap != nil, let tapNumber else { return }
        guard pending == nil, owned == nil else { orderCheckWaiting = true; return }
        orderCheckWaiting = false
        func names(_ pids: [Int32]) -> String {
            pids.map { NSRunningApplication(processIdentifier: $0)?.localizedName ?? "pid \($0)" }.joined(separator: ", ")
        }
        switch order.decide(EventTapWatch.taps(clicks: Self.mask), ours: tapNumber, at: ProcessInfo.processInfo.systemUptime) {
        case .none:
            break
        case .move(let ahead):
            // The new tap first, then the old one goes: no click falls between them.
            let previous = (tap, source)
            guard install() else { return }
            if let source = previous.1 { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            if let tap = previous.0 { CFMachPortInvalidate(tap) }
            log.notice("Title bar: \(names(ahead), privacy: .public) would see clicks first; Multisway's tap is in front again")
        case .standDown(let ahead):
            log.notice("Title bar: \(names(ahead), privacy: .public) keeps putting its tap in front; looked at again in \(Int(EventTapOrder.pause), privacy: .public) s, and it may keep green-button clicks until then")
            // Once, not a poll: nothing else may happen by then to look again.
            DispatchQueue.main.asyncAfter(deadline: .now() + EventTapOrder.pause + 0.1) { [weak self] in self?.keepInFront() }
        }
    }

    func stop() {
        watch.stop()
        flush()
        owned = nil
        orderCheckWaiting = false
        removeTap()
    }

    @discardableResult
    private func install() -> Bool {
        let others = EventTapWatch.own()
        let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: Self.mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated {
                EventAccess.received("TitleBarClick", type)
                EventAccess.answered("TitleBarClick", type, event)
                let monitor = Unmanaged<TitleBarClickMonitor>.fromOpaque(context).takeUnretainedValue()
                return monitor.consume(type, event: event)
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        EventAccess.tapCreated("TitleBarClick", listenOnly: false, tap: created)
        guard let tap = created, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            log.error("Could not install the title-bar click event tap")
            return false
        }
        self.tap = tap
        tapNumber = EventTapWatch.own().subtracting(others).first
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return true
    }

    private func removeTap() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        tapNumber = nil
    }

    /// True to keep the event from the app.
    private func consume(_ type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if type == .tapDisabledByTimeout { EventAccess.timedOut("TitleBarClick") }
            flush()
            owned = nil
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        default:
            break
        }
        // What this tap gave back, and the mouse-up of an early release, go through untouched. Any other tag is a real
        // press that came by another tap: Multisway's own move-from-anywhere tap, or another app's, held it first.
        let tag = event.getIntegerValueField(.eventSourceUserData)
        if tag == Self.replayTag || tag == TouchReleaseWatcher.releaseTag { return false }
        defer {
            if type == .leftMouseUp, orderCheckWaiting, pending == nil {
                DispatchQueue.main.async { [weak self] in self?.keepInFront() }
            }
        }
        switch type {
        case .leftMouseDown:
            flush()
            owned = nil
            return hold(event)
        case .leftMouseDragged:
            if pending != nil, let copy = event.copy() {
                pending?.following.append(copy)
                return true
            }
            return owned != nil
        case .leftMouseUp:
            if pending != nil, let copy = event.copy() {
                pending?.following.append(copy)
                pending?.released = true
                return true
            }
            guard let taken = owned else { return false }
            owned = nil
            perform(taken)
            return true
        default:
            return false
        }
    }

    /// Holds a press that could be on a green button, and asks the app.
    private func hold(_ event: CGEvent) -> Bool {
        guard greenButton else { return false }
        let point = event.location
        let hit = pressedWindow(at: point)
        guard let (_, pid, frame) = windows.windowServerHit(at: point, hint: hit) else {
            windows.coveredGreenButton(at: point, by: hit) { [weak self] pid, cover in
                self?.notTaken(pid, cover)
            }
            return false
        }
        let likely = TitleBarClick.isLikelyGreenButton(at: point, frame: frame)
        func leave(_ reason: String) -> Bool {
            if likely { notTaken(pid, reason) }
            return false
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let handedBack, now - handedBack.time < 0.5, hypot(point.x - handedBack.point.x, point.y - handedBack.point.y) < 1 {
            return leave("this press was just handed back to the app")
        }
        let flags = event.flags
        let modifiers = TitleBarClick.Modifiers(option: flags.contains(.maskAlternate), command: flags.contains(.maskCommand),
                                                control: flags.contains(.maskControl), shift: flags.contains(.maskShift))
        guard TitleBarClick.isCandidate(at: point, frame: frame, modifiers: modifiers) else {
            return leave("a modifier key other than ⌥ is held")
        }
        guard !AppExceptions.excludes(pid: pid, .snapping) else { return leave("the app is in App Exceptions") }
        guard let down = event.copy() else { return leave("the press couldn't be held") }
        let held = Pending(down: down, point: point, pid: pid, clickState: event.getIntegerValueField(.mouseEventClickState),
                           option: modifiers.option, likely: likely)
        pending = held
        let token = held.token
        windows.titleBarHit(at: point, pid: pid) { [weak self] hit in
            self?.resolve(token, hit: hit)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Self.holdLimit)) { [weak self] in
            guard let self, self.pending?.token == token else { return }
            if likely { self.notTaken(pid, "the app didn't say in time what is under the pointer") }
            self.flush()
        }
        return true
    }

    private func resolve(_ token: UUID, hit: TitleBarClick.Hit?) {
        guard let held = pending, held.token == token else { return }
        let verdict = hit.map { TitleBarClick.verdict(hit: $0, clickState: held.clickState, option: held.option) } ?? .pass
        guard verdict != .pass else {
            if let reason = TitleBarClick.passReason(hit, likely: held.likely) { notTaken(held.pid, reason) }
            flush()
            return
        }
        pending = nil
        let taken = Owned(verdict: verdict, point: held.point, pid: held.pid)
        if held.released { perform(taken) } else { owned = taken }
    }

    private func perform(_ taken: Owned) {
        guard taken.verdict == .maximize || taken.verdict == .fullScreen else {
            notTaken(taken.pid, "second click of a double-click, kept from the app")
            return
        }
        windows.performTitleBarClick(taken.verdict, at: taken.point, pid: taken.pid, layout: layout(),
                                     displays: WindowDisplay.connected, fps: WindowController.refreshRate(at: taken.point))
    }

    private func notTaken(_ pid: pid_t, _ reason: String) {
        log.notice("Title bar: press by the green button of pid \(pid, privacy: .public)'s window not taken over: \(reason, privacy: .public)")
    }

    /// Gives a held press, and what followed it, back to the app as it was.
    private func flush() {
        guard let held = pending else { return }
        pending = nil
        handedBack = (held.point, ProcessInfo.processInfo.systemUptime)
        for event in [held.down] + held.following {
            event.setIntegerValueField(.eventSourceUserData, value: Self.replayTag)
            event.post(tap: .cgSessionEventTap)
        }
    }
}
