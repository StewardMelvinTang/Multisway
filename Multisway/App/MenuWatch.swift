import AppKit
import os

/// While one of Multisway's menus is open (a tab's or a divider's menu, the menu bar menu), checks every
/// 50 ms how promptly the main thread answers, and logs when the menu closes: how long it was open and the
/// longest wait. A menu that doesn't follow the pointer with a prompt main thread is waiting on something
/// else (the event taps log their own late answers, `EventAccess.answered`). Nothing runs while no menu is open.
@MainActor
final class MenuWatch {
    static let shared = MenuWatch()
    private let log = Logger(subsystem: "com.multisway.app", category: "Menus")
    private var opened: Double?
    private var timer: DispatchSourceTimer?
    private let worst = OSAllocatedUnfairLock(initialState: 0.0)

    func start() {
        let center = NotificationCenter.default
        center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { MenuWatch.shared.began() }
        }
        center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { MenuWatch.shared.ended() }
        }
    }

    private func began() {
        guard opened == nil else { return }
        opened = ProcessInfo.processInfo.systemUptime
        worst.withLock { $0 = 0 }
        timer = Self.probe(into: worst)
    }

    /// A timer on a background queue that asks the main queue every 50 ms and keeps the longest wait. Made
    /// outside the main actor: its handler runs on the background queue.
    private nonisolated static func probe(into worst: OSAllocatedUnfairLock<Double>) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + .milliseconds(50), repeating: .milliseconds(50))
        timer.setEventHandler {
            let posted = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async {
                let late = (ProcessInfo.processInfo.systemUptime - posted) * 1000
                worst.withLock { $0 = max($0, late) }
            }
        }
        timer.resume()
        return timer
    }

    private func ended() {
        guard let opened else { return }
        timer?.cancel()
        timer = nil
        self.opened = nil
        let open = ProcessInfo.processInfo.systemUptime - opened
        let late = worst.withLock { $0 }
        log.notice("Menu: open \(Int(open * 1000), privacy: .public) ms; the main thread answered within \(Int(late), privacy: .public) ms at worst")
    }
}
