import AppKit
import os

/// Where and when the left mouse button last went down anywhere (global coordinates, origin at the top
/// left of the main display), from a global event monitor the app starts at launch.
enum ClickRecorder {
    /// A left mouse-down: where (global coordinates, origin at the top left of the main display), when
    /// (uptime), and the front-most visible window under it at that moment (any level: Mission Control,
    /// App Exposé, the Dock and the menu bar are windows of their own, above the apps').
    struct Click: Sendable {
        let point: CGPoint
        let time: TimeInterval
        let pid: pid_t?
        let layer: Int
        let frame: CGRect
        /// The app window the click was on (its app and frame), when macOS says it landed on an ordinary window
        /// (`pressedWindow(at:)`): overlays that let clicks through, like the Dock's display-wide window, don't count.
        /// Nil for a click on the Dock, the menu bar, a menu or anything else above the apps' windows.
        var window: (pid: pid_t, frame: CGRect)? = nil
    }

    private static let lock = OSAllocatedUnfairLock<Click?>(initialState: nil)
    @MainActor private static var monitor: Any?

    static var last: Click? { lock.withLock { $0 } }

    /// The app window at `point` for `Click.window`.
    @MainActor
    private static func appWindow(at point: CGPoint, in list: [[String: Any]]) -> (pid: pid_t, frame: CGRect)? {
        guard let number = pressedWindow(at: point),
              let info = list.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == number }),
              let window = WindowController.serverWindow(info) else { return nil }
        return TitleBarDrag.pressTarget(hit: .init(number: number, pid: window.pid, frame: window.frame, layer: window.layer),
                                        own: ProcessInfo.processInfo.processIdentifier).map { ($0.pid, $0.frame) }
    }

    @MainActor
    static func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { event in
            // A global event's location is in screen coordinates (it has no window).
            let location = event.locationInWindow
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            let point = CGPoint(x: location.x, y: top - location.y)
            let time = ProcessInfo.processInfo.systemUptime
            // Read now: Mission Control is gone by the time focus arrives. Fully transparent windows don't count.
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] ?? []
            let under = list.first { info in
                    (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05
                        && (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?
                            .contains(point) == true
                }
            var click = Click(point: point, time: time, pid: under?[kCGWindowOwnerPID as String] as? pid_t,
                              layer: under?[kCGWindowLayer as String] as? Int ?? 0,
                              frame: (under?[kCGWindowBounds as String] as? NSDictionary)
                                  .flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero)
            click.window = appWindow(at: point, in: list)
            let recorded = click
            lock.withLock { $0 = recorded }
        }
    }
}
