import AppKit
import Carbon

/// A global keyboard shortcut: a virtual key code plus Carbon modifier flags, as used by
/// `RegisterEventHotKey`. Codable so it can be stored in UserDefaults.
struct KeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let digitKeys: [Int] = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                                   kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    static let controlOption = UInt32(controlKey | optionKey)

    /// ⌃⌥ plus the number key for `digit` (1–9).
    static func controlOption(digit: Int) -> Self? {
        guard digitKeys.indices.contains(digit - 1) else { return nil }
        return Self(keyCode: UInt32(digitKeys[digit - 1]), modifiers: controlOption)
    }

    static let previousInStack = Self(keyCode: UInt32(kVK_ANSI_Q), modifiers: controlOption)
    static let nextInStack = Self(keyCode: UInt32(kVK_ANSI_E), modifiers: controlOption)

    /// Builds a combo from a recorded key event. Requires ⌃ or ⌘ unless the key is a function key, so
    /// ordinary typing can never become a global shortcut. ⌥ and ⌥⇧ on their own are refused because
    /// macOS 15 and later will not register them as global hotkeys (`RegisterEventHotKey` fails).
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbon: UInt32 = 0
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        let code = UInt32(event.keyCode)
        let primary = carbon & UInt32(controlKey | cmdKey) != 0
        guard primary || Self.functionKeys.contains(Int(code)) else { return nil }
        self.init(keyCode: code, modifiers: carbon)
    }

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    var displayString: String { parts.joined() }

    /// The keys one by one: ⌃, ⌥, E.
    var parts: [String] {
        let held = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { modifiers & UInt32($0.0) != 0 }
        return held.map(\.1) + [Self.keyName(Int(keyCode))]
    }

    private static let functionKeys: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8,
                                                 kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15,
                                                 kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]

    private static let specialNames: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        kVK_F20: "F20",
    ]

    /// The character the key produces on the current keyboard layout (so AZERTY shows its own letters). A number key is
    /// always its number, also where that takes Shift.
    private static func keyName(_ code: Int) -> String {
        if let special = specialNames[code] { return special }
        if let digit = digitKeys.firstIndex(of: code) { return String(digit + 1) }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return "Key \(code)"
        }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "Key \(code)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

/// Everything a global hotkey can trigger.
enum HotKeyAction: Hashable, Sendable {
    case snapZone(Int)   // 1-based zone number in the focused display's layout
    case next
    case previous
    case move(MoveDirection)
    case maximize
    case restore
    case stackPicker

    /// Every action except those of the zones.
    static let commands: [HotKeyAction] = [.previous, .next, .stackPicker,
                                           .move(.left), .move(.right), .move(.up), .move(.down), .maximize, .restore]

    var id: UInt32 {
        switch self {
        case .next: 1
        case .previous: 2
        case .move(let direction): 10 + UInt32(MoveDirection.allCases.firstIndex(of: direction) ?? 0)
        case .maximize: 14
        case .restore: 15
        case .stackPicker: 16
        case .snapZone(let number): 100 + UInt32(number)
        }
    }

    init?(id: UInt32) {
        switch id {
        case 1: self = .next
        case 2: self = .previous
        case 10...13: self = .move(MoveDirection.allCases[Int(id - 10)])
        case 14: self = .maximize
        case 15: self = .restore
        case 16: self = .stackPicker
        case 101...199: self = .snapZone(Int(id - 100))
        default: return nil
        }
    }

    /// Key used to store the shortcut (`ShortcutSettings`).
    var storageKey: String? {
        switch self {
        case .move(let direction): "move.\(direction.rawValue)"
        case .maximize: "maximize"
        case .restore: "restore"
        case .stackPicker: "stackPicker"
        case .next, .previous, .snapZone: nil
        }
    }

    var title: String {
        switch self {
        case .next: "Next Window in Stack"
        case .previous: "Previous Window in Stack"
        case .snapZone(let number): "Snap to Zone \(number)"
        case .move(let direction):
            switch direction {
            case .left: "Move to Zone on the Left"
            case .right: "Move to Zone on the Right"
            case .up: "Move to Zone Above"
            case .down: "Move to Zone Below"
            }
        case .maximize: "Maximize / Return to Zone"
        case .restore: "Restore Size and Leave Stack"
        case .stackPicker: "Choose Window in Stack…"
        }
    }

    /// The window command this action runs. The stack picker is UI and is handled by the app.
    var command: WindowCommand {
        switch self {
        case .next: .cycle(.next)
        case .previous: .cycle(.previous)
        case .snapZone(let number): .snapSlot(number - 1)
        case .move(let direction): .move(direction)
        case .maximize: .maximize
        case .restore: .restore
        case .stackPicker: .cycle(.next)
        }
    }

    /// Defaults follow Rectangle and Windows habits but avoid what macOS reserves: ⌃-arrows switch
    /// Spaces, Fn-⌃-arrows tile windows, and ⌥ / ⌥⇧ alone can't be registered on macOS 15+.
    var defaultCombo: KeyCombo? {
        let controlOption = KeyCombo.controlOption
        switch self {
        case .next: return .nextInStack
        case .previous: return .previousInStack
        case .stackPicker: return KeyCombo(keyCode: UInt32(kVK_ANSI_W), modifiers: controlOption)
        case .move(let direction):
            let key = [MoveDirection.left: kVK_LeftArrow, .right: kVK_RightArrow, .up: kVK_UpArrow, .down: kVK_DownArrow][direction]!
            return KeyCombo(keyCode: UInt32(key), modifiers: controlOption)
        case .maximize: return KeyCombo(keyCode: UInt32(kVK_Return), modifiers: controlOption)
        case .restore: return KeyCombo(keyCode: UInt32(kVK_Delete), modifiers: controlOption)
        case .snapZone(let number): return KeyCombo.controlOption(digit: number)
        }
    }
}
