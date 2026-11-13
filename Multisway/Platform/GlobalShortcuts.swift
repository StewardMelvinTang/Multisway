import Carbon

/// Registers system-wide hotkeys with Carbon's `RegisterEventHotKey` and reports presses.
@MainActor
final class GlobalShortcuts {
    private static let signature: OSType = 0x4D535759 // "MSWY"
    private let onPress: (HotKeyAction) -> Void
    private var handler: EventHandlerRef?
    private var registrations: [HotKeyAction: (combo: KeyCombo, ref: EventHotKeyRef)] = [:]
    private var desired: [HotKeyAction: KeyCombo] = [:]
    private var suspended = false

    init(onPress: @escaping (HotKeyAction) -> Void) {
        self.onPress = onPress
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            guard result == noErr, hotKey.signature == GlobalShortcuts.signature,
                  let action = HotKeyAction(id: hotKey.id) else {
                return OSStatus(eventNotHandledErr)
            }
            MainActor.assumeIsolated {
                let shortcuts = Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue()
                if shortcuts.registrations[action] != nil { shortcuts.onPress(action) }
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Registers `bindings`, replacing only what changed. Returns the actions macOS refused,
    /// usually because another app already owns that combination.
    @discardableResult
    func update(_ bindings: [HotKeyAction: KeyCombo]) -> Set<HotKeyAction> {
        desired = bindings
        guard !suspended else { return [] }
        for (action, registration) in registrations where bindings[action] != registration.combo {
            UnregisterEventHotKey(registration.ref)
            registrations[action] = nil
        }
        var unavailable: Set<HotKeyAction> = []
        for (action, combo) in bindings where registrations[action] == nil {
            let hotKey = EventHotKeyID(signature: Self.signature, id: action.id)
            var ref: EventHotKeyRef?
            if handler != nil,
               RegisterEventHotKey(combo.keyCode, combo.modifiers, hotKey, GetApplicationEventTarget(),
                                   UInt32(kEventHotKeyExclusive), &ref) == noErr, let ref {
                registrations[action] = (combo, ref)
            } else {
                unavailable.insert(action)
            }
        }
        return unavailable
    }

    /// Releases every hotkey while the user records a new shortcut, so the combination reaches
    /// the recorder instead of triggering its current action.
    func setSuspended(_ suspend: Bool) {
        guard suspend != suspended else { return }
        suspended = suspend
        if suspend {
            for registration in registrations.values { UnregisterEventHotKey(registration.ref) }
            registrations.removeAll()
        } else {
            update(desired)
        }
    }

    func stop() {
        for registration in registrations.values { UnregisterEventHotKey(registration.ref) }
        registrations.removeAll()
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }
}
