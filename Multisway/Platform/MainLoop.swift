import Foundation

/// The way to the main thread that stays open while an alert or a menu is.
///
/// `NSAlert.runModal` and `NSMenu.popUp` have a loop of their own until they are closed. Started from a block on the
/// main queue, they stop that queue for as long: every other block waits, also each `asyncAfter` and each task on the
/// main actor. The run loop goes on meanwhile, and with it the event taps (measured on macOS 27.3). An update alert
/// that stayed open behind other windows left every held click without an answer that way (December 27, 2026).
///
/// So what a held click waits for comes by the run loop (`run`), and nothing with a loop of its own is started from the
/// main queue (`openAlert`, `openMenu`).
enum MainLoop {
    /// Runs `work` on the main thread, soon and in the order asked.
    static func run(_ work: @escaping @MainActor @Sendable () -> Void) {
        let loop = CFRunLoopGetMain()
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { MainActor.assumeIsolated(work) }
        CFRunLoopWakeUp(loop)
    }

    /// The same after `delay` seconds, unless the timer is invalidated.
    @MainActor @discardableResult
    static func run(after delay: TimeInterval, in modes: [RunLoop.Mode] = [.common],
                    _ work: @escaping @MainActor @Sendable () -> Void) -> Timer {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated(work) }
        for mode in modes { RunLoop.main.add(timer, forMode: mode) }
        return timer
    }

    // By a timer, because blocks sent to the run loop together with this one would wait until the alert or menu is closed.

    /// For `runModal` of an alert or an open panel. It waits until no menu and no other alert is open.
    @MainActor static func openAlert(_ work: @escaping @MainActor @Sendable () -> Void) { run(after: 0, in: [.default], work) }

    /// For `popUp` of a menu, and for what else has to wait until a menu has closed. Goes on while an alert is open.
    @MainActor static func openMenu(_ work: @escaping @MainActor @Sendable () -> Void) {
        run(after: 0, in: [.default, .modalPanel], work)
    }
}
