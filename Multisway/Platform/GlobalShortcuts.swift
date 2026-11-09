import Carbon

enum ShortcutAction: Int, CaseIterable, Identifiable {
    case snapLeft = 1
    case snapRight
    case next
    case previous
    case showStack

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .snapLeft: "Snap to Zone 1"
        case .snapRight: "Snap to Zone 2"
        case .next: "Next Window in Stack"
        case .previous: "Previous Window in Stack"
        case .showStack: "Show Stack Switcher…"
        }
    }

    var command: WindowCommand {
        switch self {
        case .snapLeft: .snapSlot(0)
        case .snapRight: .snapSlot(1)
        case .next: .cycle(.next)
        case .previous: .cycle(.previous)
        case .showStack: .showStack
        }
    }
}

@MainActor
final class GlobalShortcuts {
    private let onPress: (ShortcutAction) -> Void
    private var handler: EventHandlerRef?
    private var registrations: [ShortcutAction: EventHotKeyRef] = [:]
    private var registeredDigits: [ShortcutAction: Int] = [:]

    init(onPress: @escaping (ShortcutAction) -> Void) {
        self.onPress = onPress
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            guard result == noErr, hotKey.signature == 0x4D535759,
                  let action = ShortcutAction(rawValue: Int(hotKey.id)) else {
                return OSStatus(eventNotHandledErr)
            }
            MainActor.assumeIsolated {
                let shortcuts = Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue()
                if shortcuts.registrations[action] != nil { shortcuts.onPress(action) }
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func update(_ digits: [ShortcutAction: Int]) -> [ShortcutAction] {
        for action in ShortcutAction.allCases where registeredDigits[action] != digits[action] {
            if let registration = registrations.removeValue(forKey: action) {
                UnregisterEventHotKey(registration)
            }
            registeredDigits[action] = nil
        }

        let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                    kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        var unavailable: [ShortcutAction] = []
        for action in ShortcutAction.allCases {
            guard let digit = digits[action], keys.indices.contains(digit - 1),
                  registrations[action] == nil else { continue }
            let hotKey = EventHotKeyID(signature: 0x4D535759, id: UInt32(action.rawValue))
            var registration: EventHotKeyRef?
            if handler != nil,
               RegisterEventHotKey(UInt32(keys[digit - 1]), UInt32(controlKey | optionKey), hotKey,
                                   GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive),
                                   &registration) == noErr, let registration {
                registrations[action] = registration
                registeredDigits[action] = digit
            } else {
                unavailable.append(action)
            }
        }
        return unavailable
    }

    func stop() {
        for registration in registrations.values { UnregisterEventHotKey(registration) }
        registrations.removeAll()
        registeredDigits.removeAll()
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }
}
