import AppKit

/// The keyboard while Multisway itself moves or resizes a window (`PointerMoveMonitor`, `PointerResizeMonitor`).
///
/// Its event tap exists only from the press to the release, or until a kept key is let go. One that stayed would be
/// handed every key typed in any app, just to find Escape among them.
@MainActor
final class DragKeys {
    private let name: String
    private let pressed: (_ key: Int, _ flags: CGEventFlags) -> Bool
    private let modifiersChanged: ((CGEventFlags) -> Void)?
    private var tap: FilterTap?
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
        guard isOn || !taken.isEmpty else { tap?.end(); return }
        guard tap?.turnOn() != true else { return }
        tap = FilterTap(name, [.keyDown, .keyUp] + (modifiersChanged == nil ? [] : [.flagsChanged])) { [weak self] type, event in
            self?.receive(type, event) ?? false
        }
    }

    /// True to keep the event from the app in front.
    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if type == .tapDisabledByTimeout { EventAccess.timedOut(name) }
            // Switched on again by this, if it is still needed.
            forgetReleased()
            return false
        }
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
