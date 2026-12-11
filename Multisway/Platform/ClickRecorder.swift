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
        /// The app window the click was on (its app and frame): the front-most window at the normal level
        /// under it, when nothing lies over that window there, or only the Dock's own window. While the Dock
        /// shows, its window spans its whole display, clear everywhere but the Dock itself, so the front-most
        /// window of any level reads as the Dock's for every click on that display. Nil for a click on the
        /// Dock, the menu bar or anything else above the apps' windows.
        var window: (pid: pid_t, frame: CGRect)? = nil
    }

    private static let lock = OSAllocatedUnfairLock<Click?>(initialState: nil)
    @MainActor private static var monitor: Any?

    static var last: Click? { lock.withLock { $0 } }

    /// The app window under `point` for `Click.window`: `top` is the front-most window of any level there.
    @MainActor
    private static func appWindow(at point: CGPoint, top: Click, in list: [[String: Any]], screenTop: CGFloat)
        -> (pid: pid_t, frame: CGRect)? {
        if top.layer != 0 {
            // Only the Dock's display-wide window may lie over it, and only away from the Dock and the menu bar.
            guard let pid = top.pid, NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock",
                  let screen = NSScreen.screens.first(where: { screen in
                      CGRect(x: screen.frame.minX, y: screenTop - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
                          .matchesWindowFrame(top.frame, tolerance: 1)
                  }), screen.visibleFrame.contains(CGPoint(x: point.x, y: screenTop - point.y)) else { return nil }
        }
        let window = list.first { info in
            (info[kCGWindowLayer as String] as? Int) == 0 && (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05
                && (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?
                    .contains(point) == true
        }
        guard let pid = window?[kCGWindowOwnerPID as String] as? pid_t, pid != ProcessInfo.processInfo.processIdentifier,
              let frame = (window?[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
        else { return nil }
        return (pid, frame)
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
            click.window = appWindow(at: point, top: click, in: list, screenTop: top)
            let recorded = click
            lock.withLock { $0 = recorded }
        }
    }
}
