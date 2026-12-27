import AppKit
import Carbon

/// Resize from anywhere: with the move-from-anywhere keys held (`PointerMoveChord`), a right-button
/// drag inside a window resizes it from the edge or corner nearest the grab (`PointerResize`).
/// Escape puts the window back (`DragKeys`). The tap is installed only while the setting is on.
///
/// The right-button events of a claimed gesture are held back while the window is looked up. If no
/// window can be resized there (an app the user left alone, a fixed-size window, Multisway's own
/// panels), they are replayed unchanged, so the app still gets its right-click.
@MainActor
final class PointerResizeMonitor {
    private struct Pending {
        let token: UUID
        let window: CGWindowID?
        let since = ProcessInfo.processInfo.systemUptime
        var events: [CGEvent]
        var latest: CGPoint?
        var released = false
    }

    private static let replayTag: Int64 = 0x4d535741595253
    private let windows: WindowController
    private let onEnd: () -> Void
    private var tap: FilterTap?
    private var chord = PointerMoveChord.defaultChord
    private var allowed = false
    private var pending: Pending? { didSet { listenForKeys() } }
    private var active: UUID? { didSet { listenForKeys() } }
    private var ownsButton = false
    private var latestPoint: CGPoint?
    private var resizeInFlight = false
    private lazy var keys = DragKeys("PointerResize keys") { [weak self] key, _ in
        guard key == kVK_Escape, let self else { return false }
        if let pending = self.pending { self.drop(pending, because: "Escape") }
        self.cancel()
        return true
    }

    init(windows: WindowController, onEnd: @escaping () -> Void) {
        self.windows = windows
        self.onEnd = onEnd
    }

    var isResizing: Bool { active != nil }

    func refresh(active: Bool) {
        let newChord = UserDefaults.standard.string(forKey: PointerMoveChord.chordKey)
            .flatMap(PointerMoveChord.init(rawValue:)) ?? .defaultChord
        allowed = active && PointerResizePreference.enabled && AccessibilityPermission.isGranted
        if !allowed || newChord != chord { cancel() }
        chord = newChord
        if allowed {
            if tap?.isOn != true {
                removeTap()
                install()
            }
        } else if !ownsButton {
            removeTap()
        }
    }

    /// Stops any resize in progress and puts the window back.
    func cancel() {
        if let pending { reject(pending.token, because: "another press came first, or it was cancelled") }
        if let active {
            windows.finishPointerResize(active, cancelled: true)
            self.active = nil
            latestPoint = nil
            onEnd()
        }
    }

    func stop() {
        allowed = false
        cancel()
        ownsButton = false
        removeTap()
    }

    /// The keyboard matters only while a window is grabbed.
    private func listenForKeys() {
        keys.isOn = pending != nil || active != nil
    }

    private func install() {
        tap = FilterTap("PointerResize", [.rightMouseDown, .rightMouseDragged, .rightMouseUp],
                        replayTag: Self.replayTag) { [weak self] type, event in
            self?.consume(type, event: event) ?? false
        }
    }

    private func removeTap() {
        tap?.end()
        tap = nil
    }

    private func consume(_ type: CGEventType, event: CGEvent) -> Bool {
        let point = event.location
        switch type {
        case .tapDisabledByTimeout:
            cancel()
            if allowed || ownsButton { tap?.turnOn() }
            return false
        case .tapDisabledByUserInput:
            stop()
            return false
        case .rightMouseDown:
            if pending != nil || active != nil { cancel() }
            ownsButton = false
            guard allowed, chord.matches(event.flags), AccessibilityPermission.isGranted, let sample = event.copy(),
                  WindowDisplay.connected.contains(where: { $0.usableBounds.contains(point) }) else { return false }
            let window = pressedWindow(at: point)
            // The desktop, a menu, or an app that is left alone: known without asking, so nothing has to wait.
            guard let (_, pid, _) = windows.windowServerHit(at: point, hint: window),
                  !AppExceptions.excludes(pid: pid, .pointer) else { return false }
            let patience = FilterTap.patience(for: event)
            guard patience > 0.05 else { return false }
            begin(sample, at: point, windowNumber: window, patience: patience)
            return true
        case .rightMouseDragged:
            guard ownsButton else { return false }
            if pending != nil {
                if let copy = event.copy() { pending?.events.append(copy) }
                pending?.latest = point
            } else if active != nil {
                latestPoint = point
                flush()
            }
            return true
        case .rightMouseUp:
            guard ownsButton else { return false }
            if pending != nil {
                if let copy = event.copy() { pending?.events.append(copy) }
                pending?.released = true
                return true
            }
            ownsButton = false
            finish(at: point)
            if !allowed { removeTap() }
            return true
        default:
            return false
        }
    }

    private func begin(_ sample: CGEvent, at point: CGPoint, windowNumber: CGWindowID?, patience: TimeInterval) {
        let token = UUID()
        pending = Pending(token: token, window: windowNumber, events: [sample])
        ownsButton = true
        windows.beginPointerResize(token, at: point, windowNumber: windowNumber, patience: patience) { [weak self] accepted in
            guard let self, let current = self.pending, current.token == token else { return }
            guard accepted else { self.reject(token, because: "nothing to resize there"); return }
            // A drag with the left button that began meanwhile must not be cut off by this one.
            guard !FilterTap.isOvertaken(sample, since: current.since) else {
                self.drop(current, because: "by now another button is used")
                return
            }
            // Before `pending` goes, so the keys stay on.
            self.active = token
            self.pending = nil
            if let latest = current.latest {
                self.latestPoint = latest
                self.flush()
            }
            if current.released {
                self.ownsButton = false
                self.finish(at: current.latest ?? point)
            }
        }
        MainLoop.run(after: patience) { [weak self] in
            self?.reject(token, because: "the app didn't answer in time")
        }
    }

    /// Nobody gets the press any more, nor what still belongs to it.
    private func drop(_ current: Pending, because reason: String) {
        EventAccess.dropping("PointerResize", because: reason)
        pending = nil
        windows.finishPointerResize(current.token, cancelled: false)
        ownsButton = !current.released
    }

    /// Gives the held-back events to the app, as if Multisway had not been there.
    private func reject(_ token: UUID, because reason: String) {
        guard let current = pending, current.token == token else { return }
        if let down = current.events.first, FilterTap.isOutdated(down, window: current.window, since: current.since) {
            return drop(current, because: "\(reason), and by now something else is there")
        }
        pending = nil
        // A late acceptance on the worker is cleared by this, which is queued after it.
        windows.finishPointerResize(token, cancelled: false)
        // If the button is still down, its remaining events now pass through untouched.
        ownsButton = false
        EventAccess.givingBack("PointerResize", current.events, because: reason)
        FilterTap.giveBack(current.events, replayTag: Self.replayTag)
    }

    private func flush() {
        guard !resizeInFlight, let token = active, let point = latestPoint else { return }
        latestPoint = nil
        resizeInFlight = true
        windows.resizePointerWindow(token, to: point) { [weak self] _ in
            guard let self else { return }
            self.resizeInFlight = false
            self.flush()
        }
    }

    private func finish(at point: CGPoint) {
        guard let token = active else { return }
        // Write the final position, then end the resize. The worker runs both in order, after any
        // write still in flight.
        windows.resizePointerWindow(token, to: point) { _ in }
        latestPoint = nil
        active = nil
        windows.finishPointerResize(token, cancelled: false)
        onEnd()
    }
}
