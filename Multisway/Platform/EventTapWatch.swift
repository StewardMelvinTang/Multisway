import CoreGraphics
import Foundation
import notify

/// Tells when any app adds an event tap (CoreGraphics' own notification, nothing polls), and reads the taps in the
/// order macOS hands them events, for `EventTapOrder`.
@MainActor
final class EventTapWatch {
    private var token: Int32 = NOTIFY_TOKEN_INVALID
    private var scheduled = false

    /// Calls `added` on the main queue a moment after taps were added; several at once give one call.
    func start(_ added: @escaping @MainActor () -> Void) {
        guard token == NOTIFY_TOKEN_INVALID else { return }
        let status = notify_register_dispatch(kCGNotifyEventTapAdded, &token, .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.scheduled else { return }
                self.scheduled = true
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300)) { [weak self] in
                    self?.scheduled = false
                    guard self?.token != NOTIFY_TOKEN_INVALID else { return }
                    added()
                }
            }
        }
        if status != NOTIFY_STATUS_OK { token = NOTIFY_TOKEN_INVALID }
    }

    func stop() {
        guard token != NOTIFY_TOKEN_INVALID else { return }
        notify_cancel(token)
        token = NOTIFY_TOKEN_INVALID
    }

    /// The taps now installed, first in line first. Ours is this process's filtering session tap for exactly `mask`.
    /// `clicks`: the events that make another tap matter.
    static func taps(mask: CGEventMask, clicks: CGEventMask) -> [EventTapOrder.Tap] {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return [] }
        var list = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count) + 8)
        guard CGGetEventTapList(UInt32(list.count), &list, &count) == .success else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        return list.prefix(Int(count)).map { tap in
            let filters = tap.tapPoint == .cgSessionEventTap && tap.options == .defaultTap && tap.enabled
            return EventTapOrder.Tap(pid: tap.tappingProcess, canKeepClicks: filters && tap.eventsOfInterest & clicks != 0,
                                     isOurs: filters && tap.tappingProcess == own && tap.eventsOfInterest == mask)
        }
    }
}
