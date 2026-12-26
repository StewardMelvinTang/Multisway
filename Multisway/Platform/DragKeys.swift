import AppKit
import OSLog

/// The keyboard while Multisway itself moves or resizes a window (`PointerMoveMonitor`, `PointerResizeMonitor`).
///
/// Its event tap exists only from the press to the release, or until a kept key is let go. One that stayed would be
/// handed every key typed in any app, just to find Escape among them.
@MainActor
final class DragKeys {
    private let log = Logger(subsystem: "com.multisway.app", category: "DragKeys")
    private let name: String
    private let pressed: (_ key: Int, _ flags: CGEventFlags) -> Bool
    private let modifiersChanged: ((CGEventFlags) -> Void)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var ending: DispatchWorkItem?
    /// A key came since `end` last looked.
    private var heard = false
    /// Keys kept from the app in front. Their repeats and their release are kept from it too, even after the drag.
    private var taken: Set<Int64> = [] { didSet { update() } }

    /// On during a drag.
    var isOn = false { didSet { if isOn != oldValue { update() } } }

    /// `pressed` is told each key that goes down, and answers whether to keep it from the app in front.
    init(_ name: String, modifiersChanged: ((CGEventFlags) -> Void)? = nil,
         pressed: @escaping (_ key: Int, _ flags: CGEventFlags) -> Bool) {
        self.name = name
        self.modifiersChanged = modifiersChanged
        self.pressed = pressed
    }

    private func update() {
        ending?.cancel()
        ending = nil
        guard isOn || !taken.isEmpty else { end(); return }
        if let tap, CFMachPortIsValid(tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
        } else {
            remove()
            install()
        }
    }

    /// Switches the tap off, then removes it, each in a quiet moment: no key for 10 ms and none waiting. macOS passes
    /// keys through a tap one by one. Switched off too early, the next key overtakes one that still waits in it.
    /// Removed too early, the waiting key is lost.
    private func end() {
        guard let tap else { return }
        heard = false
        let look = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if !self.heard, !tap.hasWaitingEvent {
                guard CGEvent.tapIsEnabled(tap: tap) else { self.remove(); return }
                CGEvent.tapEnable(tap: tap, enable: false)
            }
            self.end()
        }
        ending = look
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10), execute: look)
    }

    private func install() {
        let types: [CGEventType] = [.keyDown, .keyUp] + (modifiersChanged == nil ? [] : [.flagsChanged])
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            // This callback runs on the main run loop installed below.
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated {
                Unmanaged<DragKeys>.fromOpaque(context).takeUnretainedValue().receive(type, event)
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        EventAccess.tapCreated(name, listenOnly: false, tap: created)
        guard let tap = created, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            log.error("Could not listen for Escape during a drag")
            return
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func remove() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
    }

    /// True to keep the event from the app in front.
    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Turned off by macOS, or by `end`. If it is still needed, this turns it on again.
            if type == .tapDisabledByTimeout { EventAccess.timedOut(name) }
            forgetReleased()
            return false
        }
        heard = true
        EventAccess.received(name, type)
        EventAccess.answered(name, type, event)
        guard type != .flagsChanged else {
            if isOn { modifiersChanged?(event.flags) }
            return false
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp { return taken.remove(key) != nil }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return taken.contains(key) }
        taken.remove(key)
        guard isOn else {
            // Typed after the drag, while a taken key is still held. Or its release got lost.
            forgetReleased()
            return false
        }
        // Taken before asking: the answer often ends the drag, and the release is still to come.
        taken.insert(key)
        if pressed(Int(key), event.flags) { return true }
        taken.remove(key)
        return false
    }

    /// Waits only for keys that are really still down.
    private func forgetReleased() {
        taken = taken.filter { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }
    }
}
