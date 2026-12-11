import AppKit
import OSLog

/// Green button maximizes, and Double-click title bar to maximize (Settings → Window Stacks → Maximized Windows).
///
/// A filtering session event tap, installed only while one of the two is on, Accessibility is granted and no
/// other tool that takes over these clicks is running (`TitleBarTakeovers`). It needs no permission beyond
/// Accessibility, like the move-from-anywhere tap. For each left press it:
/// 1. finds the window under the pointer from the window server (`TitleBarDrag.pressTarget`, as title-bar drags
///    do) and asks `TitleBarClick.candidate` whether the press could be one of these clicks: near the top of a
///    window, by the traffic lights or the second press of a double-click. Any other press passes at once,
///    with no Accessibility call.
/// 2. holds a candidate press back and asks the app, on the worker queue, what is under it (`titleBarHit`).
///    Nothing waits on Accessibility inside the tap.
/// 3. if it is the green button or a standard title bar (`TitleBarClick.verdict`), keeps the press and its
///    release from the app and runs the same Maximize / Return to Zone command as ⌃⌥↩ on release (or native full
///    screen for ⌥-click). Otherwise, or after `holdLimit`, it posts the held press, and whatever followed it, to
///    the app unchanged.
/// Moving the pointer is never touched, so the green button's hover menu keeps working; only its press-and-hold
/// menu is gone while Green button maximizes is on (the press is taken).
@MainActor
final class TitleBarClickMonitor {
    private struct Pending {
        let token = UUID()
        let down: CGEvent
        var following: [CGEvent] = []
        var released = false
        let point: CGPoint
        let pid: pid_t
        let candidate: TitleBarClick.Candidate
        let clickState: Int64
        let option: Bool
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
    private var source: CFRunLoopSource?
    private var active = false
    private var greenButton = false
    private var doubleClick = false
    private var pending: Pending?
    private var owned: Owned?
    /// Running tools that take over these clicks and that the user hasn't marked as turned off there, by name.
    /// While any runs, Multisway doesn't intercept.
    private(set) var takeovers: [String] = []

    init(windows: WindowController, layout: @escaping () -> DisplayLayouts) {
        self.windows = windows
        self.layout = layout
        // A tool starting or quitting changes whether the tap may run: noticed as the list of running apps changes
        // (key-value observing, not polling). Those tools are menu-bar apps, for which NSWorkspace posts no launch
        // or quit notification.
        appsObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in self?.runningAppsChanged() }
        }
    }

    private var appsObservation: NSKeyValueObservation?

    private func runningAppsChanged() {
        let running = TitleBarTakeovers.blocking(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier),
                                                 overridden: MaximizedWindowsPreference.overriddenTools)
        guard running != takeovers else { return }
        refresh(active: active)
    }

    /// Reads the settings, the permission and the running tools again, and installs or removes the tap.
    /// `active`: the session is in use (not asleep, no layout editor), as for moving from anywhere.
    func refresh(active: Bool) {
        self.active = active
        greenButton = MaximizedWindowsPreference.greenButton
        doubleClick = MaximizedWindowsPreference.doubleClick
        let running = TitleBarTakeovers.blocking(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier),
                                                 overridden: MaximizedWindowsPreference.overriddenTools)
        if running != takeovers {
            takeovers = running
            if !running.isEmpty, greenButton || doubleClick {
                log.notice("Title bar: \(running.joined(separator: ", "), privacy: .public) is running; clicks on the green button and title bars are left to it")
            }
        }
        let allowed = active && (greenButton || doubleClick) && takeovers.isEmpty && AccessibilityPermission.isGranted
        if allowed {
            if tap.map({ CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) }) != true {
                removeTap()
                install()
            }
        } else {
            flush()
            owned = nil
            removeTap()
        }
    }

    func stop() {
        flush()
        owned = nil
        removeTap()
    }

    private func install() {
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: { _, type, event, context in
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
        // Events Multisway posts itself go through untouched.
        if event.getIntegerValueField(.eventSourceUserData) != 0 { return false }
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

    /// Holds a press that could be a green-button click or a title-bar double-click, and asks the app.
    private func hold(_ event: CGEvent) -> Bool {
        let clickState = event.getIntegerValueField(.mouseEventClickState)
        // Only a double-click's second press, or any press with the green button on, is looked at further.
        guard (greenButton || (doubleClick && clickState == 2)), takeovers.isEmpty else { return false }
        let point = event.location
        guard let (_, pid, frame) = windows.windowServerHit(at: point, hint: mouseWindowNumber(event)) else { return false }
        let flags = event.flags
        let modifiers = TitleBarClick.Modifiers(option: flags.contains(.maskAlternate), command: flags.contains(.maskCommand),
                                                control: flags.contains(.maskControl), shift: flags.contains(.maskShift))
        let candidate = TitleBarClick.candidate(at: point, frame: frame, clickState: clickState, modifiers: modifiers,
                                                greenButton: greenButton, doubleClick: doubleClick)
        guard !candidate.isEmpty, !AppExceptions.excludes(pid: pid, .snapping), let down = event.copy() else { return false }
        let held = Pending(down: down, point: point, pid: pid, candidate: candidate, clickState: clickState,
                           option: modifiers.option)
        pending = held
        let token = held.token
        windows.titleBarHit(at: point, pid: pid) { [weak self] hit in
            self?.resolve(token, hit: hit)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Self.holdLimit)) { [weak self] in
            guard let self, self.pending?.token == token else { return }
            self.log.notice("Title bar: pid \(pid, privacy: .public) didn't say what is under the pointer in time; the click goes to it")
            self.flush()
        }
        return true
    }

    private func resolve(_ token: UUID, hit: TitleBarClick.Hit?) {
        guard let held = pending, held.token == token else { return }
        let verdict = hit.map { TitleBarClick.verdict(held.candidate, hit: $0, clickState: held.clickState, option: held.option) } ?? .pass
        guard verdict != .pass else { flush(); return }
        pending = nil
        let taken = Owned(verdict: verdict, point: held.point, pid: held.pid)
        if held.released { perform(taken) } else { owned = taken }
    }

    private func perform(_ taken: Owned) {
        guard taken.verdict == .maximize || taken.verdict == .fullScreen else { return }
        windows.performTitleBarClick(taken.verdict, at: taken.point, pid: taken.pid, layout: layout(),
                                     displays: WindowDisplay.connected)
    }

    /// Gives a held press, and what followed it, back to the app as it was.
    private func flush() {
        guard let held = pending else { return }
        pending = nil
        for event in [held.down] + held.following {
            event.setIntegerValueField(.eventSourceUserData, value: Self.replayTag)
            event.post(tap: .cgSessionEventTap)
        }
    }
}
