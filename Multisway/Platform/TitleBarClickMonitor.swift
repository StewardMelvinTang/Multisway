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
///    maximizes or restores the window on release (or native full screen for ⌥-click). Otherwise, or when the app
///    doesn't answer in time, it posts the held press, and whatever followed it, to the app unchanged. A double-click
///    on the title bar is never taken: it stays macOS's (Zoom or Fill, Desktop & Dock).
/// What is clicked in the same app before it has answered waits behind the held press, so nothing changes places. Another
/// click on the same button goes with the first: nothing seemed to happen, and once is enough.
/// Moving the pointer is never touched, so the green button's hover menu keeps working; only its press-and-hold
/// menu is gone while Green button maximizes is on (the press is taken).
/// A press where the green button usually is that isn't taken over logs one line with the reason.
@MainActor
final class TitleBarClickMonitor {
    /// A press the app hasn't got yet, and what belongs to it.
    private struct Held {
        let token = UUID()
        let since = ProcessInfo.processInfo.systemUptime
        let down: CGEvent
        /// Its moves and its release.
        var following: [CGEvent] = []
        var released = false
        /// The window that is pressed, and its app.
        let window: CGWindowID?
        let pid: pid_t
        /// How long it may be held.
        let patience: TimeInterval
        /// Whether it could be on the green button, and whether it is where that usually is.
        var isCandidate: Bool
        let likely: Bool

        var timeLeft: TimeInterval { since + patience - ProcessInfo.processInfo.systemUptime }
    }

    private struct Owned {
        let verdict: TitleBarClick.Verdict
        let window: WindowController.Window
        let point: CGPoint
    }

    /// How long a press may be held, while the app is asked what is under it or behind another one. Where the green button
    /// usually is, it is `FilterTap.patience`: given back too soon, the click would take the window to full screen.
    private static let holdLimit: TimeInterval = 0.15
    private static let overtaken = "something else was clicked before the app said what is under the pointer"
    private static let replayTag: Int64 = 0x4d53_5442_4331
    private let log = Logger(subsystem: "com.multisway.app", category: "TitleBarClick")
    private let windows: WindowController
    private let layout: () -> DisplayLayouts
    private var tap: FilterTap?
    private var tapNumber: UInt32?
    /// The presses that wait, all in one app. It is being asked about the first.
    private var line: [Held] = [] { didSet { checkOrderWhenFree() } }
    private var owned: Owned? { didSet { checkOrderWhenFree() } }
    /// Clicks on green buttons, to be carried out as soon as nothing waits any more.
    private var ready: [Owned] = []
    /// The last press was dropped, and the button is still down. Nobody gets what still belongs to it.
    private var dropped = false
    private static let clicks: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    private static let mask = clicks.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
    private let watch = EventTapWatch()
    private var order = EventTapOrder()
    /// The tap should move to the front, but a press is being handled: done once it ends.
    private var orderCheckWaiting = false
    /// Presses just handed back to the app, so they aren't held again when another tap posts them anew.
    private var handedBack: [(point: CGPoint, time: TimeInterval)] = []

    init(windows: WindowController, layout: @escaping () -> DisplayLayouts) {
        self.windows = windows
        self.layout = layout
    }

    /// Reads the setting and the permission again, and installs or removes the tap.
    /// `active`: the session is in use (not asleep, no layout editor), as for moving from anywhere.
    func refresh(active: Bool) {
        if active && MaximizedWindowsPreference.greenButton && AccessibilityPermission.isGranted {
            if tap?.isOn != true {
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
        guard line.isEmpty, owned == nil else { orderCheckWaiting = true; return }
        orderCheckWaiting = false
        func names(_ pids: [Int32]) -> String {
            pids.map { NSRunningApplication(processIdentifier: $0)?.localizedName ?? "pid \($0)" }.joined(separator: ", ")
        }
        switch order.decide(EventTapWatch.taps(clicks: Self.mask), ours: tapNumber, at: ProcessInfo.processInfo.systemUptime) {
        case .none:
            break
        case .move(let ahead):
            // The new tap first, then the old one goes: no click falls between them.
            let previous = tap
            guard install() else { return }
            previous?.end()
            log.notice("Title bar: \(names(ahead), privacy: .public) would see clicks first; Multisway's tap is in front again")
        case .standDown(let ahead):
            log.notice("Title bar: \(names(ahead), privacy: .public) keeps putting its tap in front; looked at again in \(Int(EventTapOrder.pause), privacy: .public) s, and it may keep green-button clicks until then")
            // Once, not a poll: nothing else may happen by then to look again.
            MainLoop.run(after: EventTapOrder.pause + 0.1) { [weak self] in self?.keepInFront() }
        }
    }

    private func checkOrderWhenFree() {
        guard orderCheckWaiting, line.isEmpty, owned == nil else { return }
        MainLoop.run { [weak self] in if self?.orderCheckWaiting == true { self?.keepInFront() } }
    }

    func stop() {
        watch.stop()
        letGo()
        orderCheckWaiting = false
        removeTap()
    }

    @discardableResult
    private func install() -> Bool {
        let others = EventTapWatch.own()
        // A right-click must not overtake a left one that waits. The moves of the right button may come before its press:
        // without it they mean nothing to an app, and here each of them would have to wait for Multisway.
        guard let created = FilterTap("TitleBarClick", Self.clicks + [.rightMouseDown, .rightMouseUp],
                                      replayTag: Self.replayTag, keeps: { [weak self] type, event in
            self?.consume(type, event: event) ?? false
        }) else { return false }
        tap = created
        tapNumber = EventTapWatch.own().subtracting(others).first
        return true
    }

    private func removeTap() {
        tap?.end()
        tap = nil
        tapNumber = nil
    }

    /// True to keep the event from the app.
    private func consume(_ type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            letGo()
            tap?.turnOn()
            return false
        }
        // Stopped. The tap still asks for a moment while it ends.
        guard tap != nil else { return false }
        // The mouse-up of an early release goes through untouched. Any other tag is a real press that came by another
        // app's tap, which held it first.
        if event.getIntegerValueField(.eventSourceUserData) == TouchReleaseWatcher.releaseTag { return false }
        switch type {
        case .leftMouseDown:
            owned = nil
            // Only after `hold`, which may drop an older press.
            defer { dropped = false }
            return hold(event)
        case .rightMouseDown:
            // It must not overtake a click that waits: the menu it opens would be closed again.
            giveUp(because: Self.overtaken)
            return false
        case .rightMouseUp:
            return false
        default:
            let isRelease = type == .leftMouseUp
            if let index = line.lastIndex(where: { !$0.released }) { return follow(index, event, isRelease: isRelease) }
            if dropped {
                dropped = !isRelease
                return true
            }
            guard let taken = owned else { return false }
            if isRelease {
                owned = nil
                perform(taken)
            }
            return true
        }
    }

    /// Keeps a press that could be on a green button and asks the app, or any press in an app that is still being asked.
    private func hold(_ event: CGEvent) -> Bool {
        let point = event.location
        let hit = pressedWindow(at: point)
        let target = windows.windowServerHit(at: point, hint: hit)
        // On to another app. What waits goes first, so the order stays.
        if let first = line.first, first.pid != target?.1 { giveUp(because: "another app was clicked") }
        guard let (_, pid, frame) = target else {
            windows.coveredGreenButton(at: point, by: hit) { [weak self] pid, cover in self?.notTaken(pid, cover) }
            return false
        }
        let likely = TitleBarClick.isLikelyGreenButton(at: point, frame: frame)
        let isCandidate = couldBeGreenButton(event, pid: pid, frame: frame, likely: likely)
        guard isCandidate || !line.isEmpty, let down = event.copy() else { return false }
        let limit = isCandidate && likely ? FilterTap.patience : Self.holdLimit
        let held = Held(down: down, window: hit, pid: pid, patience: min(limit, FilterTap.patience(for: event)),
                        isCandidate: isCandidate, likely: likely)
        guard held.patience > 0.05 else {
            if likely, isCandidate { notTaken(pid, "it was held for long enough already") }
            giveUp(because: Self.overtaken)
            return false
        }
        line.append(held)
        MainLoop.run(after: held.patience) { [weak self] in
            guard let self, let index = self.line.firstIndex(where: { $0.token == held.token }) else { return }
            self.giveUp(because: index == 0 ? "the app didn't say in time what is under the pointer" : Self.overtaken)
        }
        if line.count == 1 { askAboutFirst() }
        return true
    }

    /// Whether the app has to be asked about a press.
    private func couldBeGreenButton(_ event: CGEvent, pid: pid_t, frame: CGRect, likely: Bool) -> Bool {
        func no(_ reason: String) -> Bool {
            if likely { notTaken(pid, reason) }
            return false
        }
        let point = event.location, now = ProcessInfo.processInfo.systemUptime
        handedBack.removeAll { now - $0.time >= 0.5 }
        guard !handedBack.contains(where: { hypot(point.x - $0.point.x, point.y - $0.point.y) < 1 }) else {
            return no("this press was just handed back to the app")
        }
        let flags = event.flags
        let modifiers = TitleBarClick.Modifiers(option: flags.contains(.maskAlternate), command: flags.contains(.maskCommand),
                                                control: flags.contains(.maskControl), shift: flags.contains(.maskShift))
        guard TitleBarClick.isCandidate(at: point, frame: frame, modifiers: modifiers) else {
            return no("a modifier key other than ⌥ is held")
        }
        guard !AppExceptions.excludes(pid: pid, .snapping) else { return no("the app is in App Exceptions") }
        // In full screen the green button is macOS's own, and a tab can be where it usually is. (On a display with a notch,
        // or where the menu bar and the Dock are hidden, a maximized window looks the same. Then the app is asked.)
        return !WindowDisplay.connected.contains {
            frame.matchesWindowFrame($0.bounds) && !$0.usableBounds.matchesWindowFrame($0.bounds)
        }
    }

    /// Keeps a move or the release of a press that waits.
    private func follow(_ index: Int, _ event: CGEvent, isRelease: Bool) -> Bool {
        guard let copy = event.copy() else { return false }
        line[index].following.append(copy)
        line[index].released = isRelease
        let start = line[index].down.location
        if hypot(event.location.x - start.x, event.location.y - start.y) > 8 {
            // Dragged away: not a click on the green button, but maybe the beginning of a drag by the title bar. That can't wait.
            line[index].isCandidate = false
            giveUp(because: Self.overtaken)
        }
        return true
    }

    /// Gives the app what can't be on a green button. It is asked about the first that could be.
    private func askAboutFirst() {
        while let first = line.first, !first.isCandidate { giveBack(line.removeFirst()) }
        guard let first = line.first else {
            // What else was clicked was meant for the windows as they still are. Only now they may change.
            let clicks = ready
            ready = []
            return clicks.forEach(perform)
        }
        windows.titleBarHit(at: first.down.location, pid: first.pid, patience: first.timeLeft) { [weak self] hit, window in
            self?.resolve(first.token, hit: hit, window: window)
        }
    }

    private func resolve(_ token: UUID, hit: TitleBarClick.Hit?, window: WindowController.Window?) {
        guard let held = line.first, held.token == token else { return }
        guard let hit else { return giveUp(because: "the app didn't say what is under the pointer") }
        line.removeFirst()
        let verdict = TitleBarClick.verdict(hit: hit, clickState: held.down.getIntegerValueField(.mouseEventClickState),
                                            option: held.down.flags.contains(.maskAlternate))
        guard verdict != .pass, let window else {
            if let reason = TitleBarClick.passReason(hit) { notTaken(held.pid, reason) }
            giveBack(held)
            return askAboutFirst()
        }
        guard isStillThere(held) else {
            drop(held)
            return askAboutFirst()
        }
        let point = held.down.location
        let button = hit.frame?.insetBy(dx: -2, dy: -2) ?? CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)
        // Clicked again on the same button. (What follows the second press of a double-click is a click of its own.)
        let again = verdict == .swallow ? [] : line.filter { $0.window == held.window && button.contains($0.down.location) }
        line.removeAll { press in again.contains { $0.token == press.token } }
        let click = Owned(verdict: verdict, window: window, point: point)
        if held.released || !again.isEmpty { ready.append(click) }
        if !(again.last ?? held).released {
            owned = again.isEmpty ? click : Owned(verdict: .swallow, window: window, point: point)
        }
        askAboutFirst()
    }

    private func perform(_ click: Owned) {
        guard click.verdict == .maximize || click.verdict == .fullScreen else {
            notTaken(click.window.pid, "clicked again, kept from the app")
            return
        }
        windows.performTitleBarClick(click.verdict, on: click.window, layout: layout(), displays: WindowDisplay.connected,
                                     fps: WindowController.refreshRate(at: click.point))
    }

    private func notTaken(_ pid: pid_t, _ reason: String) {
        log.notice("Title bar: press by the green button of pid \(pid, privacy: .public)'s window not taken over: \(reason, privacy: .public)")
    }

    /// Whether the window of a press that is on the green button is still the one there. What an app shows above its windows
    /// doesn't count: the green button opens a menu itself.
    private func isStillThere(_ held: Held) -> Bool {
        guard !FilterTap.isTooLate(since: held.since) else { return false }
        let window = pressedWindow(at: held.down.location)
        if window == held.window { return true }
        return window.flatMap(windows.windowServerInfo).map { $0.layer != 0 || $0.pid == held.pid } ?? false
    }

    /// Gives a press, and what followed it, to the app as it was. Unless something else is there by now.
    private func giveBack(_ held: Held) {
        guard pressedWindow(at: held.down.location) == held.window, !FilterTap.isTooLate(since: held.since) else {
            return drop(held)
        }
        handedBack.append((held.down.location, ProcessInfo.processInfo.systemUptime))
        FilterTap.giveBack([held.down] + held.following, replayTag: Self.replayTag)
    }

    /// Nobody gets a press any more, nor what still belongs to it.
    private func drop(_ held: Held) {
        EventAccess.dropping("TitleBarClick", because: "by now something else is there")
        if !held.released, line.isEmpty { dropped = true }
    }

    /// Gives the app everything that waits, in its order and without an answer.
    private func giveUp(because reason: String) {
        while !line.isEmpty {
            let held = line.removeFirst()
            if held.isCandidate, held.likely { notTaken(held.pid, reason) }
            giveBack(held)
        }
        askAboutFirst()
    }

    /// The same when the tap goes, or was off: nothing is Multisway's any more.
    private func letGo() {
        giveUp(because: "Multisway stopped listening")
        owned = nil
        dropped = false
    }
}
