import CoreGraphics
import Foundation
import notify

extension CFMachPort {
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

    /// The taps now installed, first in line first. `clicks`: the events that make a tap matter.
    static func taps(clicks: CGEventMask) -> [EventTapOrder.Tap] {
        list().map { tap in
            let filters = tap.tapPoint == .cgSessionEventTap && tap.options == .defaultTap && tap.enabled
            return EventTapOrder.Tap(id: tap.eventTapID, pid: tap.tappingProcess,
                                     canKeepClicks: filters && tap.eventsOfInterest & clicks != 0)
        }
    }

    /// The numbers of this process's taps. A new tap doesn't tell its own: it is the one that wasn't there before.
    static func own() -> Set<UInt32> {
        Set(list().filter { $0.tappingProcess == ProcessInfo.processInfo.processIdentifier }.map(\.eventTapID))
    }

    private static func list() -> [CGEventTapInformation] {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return [] }
        var list = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count) + 8)
        guard CGGetEventTapList(UInt32(list.count), &list, &count) == .success else { return [] }
        return Array(list.prefix(Int(count)))
    }
}
