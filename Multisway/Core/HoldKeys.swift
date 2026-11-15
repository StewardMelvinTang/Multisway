import CoreGraphics

/// The keys held while pressing the mouse button to move a window from anywhere (left button) or
/// resize it (right button). Any combination of ⌃ ⌥ ⇧ ⌘ the user picks, except those that would
/// fight with macOS, with common app gestures or with Multisway's own drag keys (`problem`).
///
/// Stored as a string: "option+command" and so on. The four fixed choices of earlier versions
/// ("optionCommand", "controlOption", "controlCommand", "option") still read back.
struct PointerMoveChord: RawRepresentable, Hashable, Sendable {
    struct Keys: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let control = Keys(rawValue: 1)
        static let option = Keys(rawValue: 2)
        static let shift = Keys(rawValue: 4)
        static let command = Keys(rawValue: 8)
    }

    /// One key, in the order macOS writes them (⌃⌥⇧⌘).
    enum Key: CaseIterable, Identifiable, Sendable {
        case control, option, shift, command

        var id: Self { self }
        var keys: Keys {
            switch self {
            case .control: .control
            case .option: .option
            case .shift: .shift
            case .command: .command
            }
        }
        var symbol: String {
            switch self {
            case .control: "⌃"
            case .option: "⌥"
            case .shift: "⇧"
            case .command: "⌘"
            }
        }
        var name: String {
            switch self {
            case .control: "Control"
            case .option: "Option"
            case .shift: "Shift"
            case .command: "Command"
            }
        }
        fileprivate var storedName: String { name.lowercased() }
    }

    static let enabledKey = "pointerMoveEnabled"
    static let chordKey = "pointerMoveChord"
    static let defaultChord = PointerMoveChord([.option, .command])

    let keys: Keys

    init(_ keys: Keys) {
        self.keys = keys
    }

    /// nil for an unknown string or a combination that isn't allowed (`problem`).
    init?(rawValue: String) {
        let legacy: [String: Keys] = ["optionCommand": [.option, .command], "controlOption": [.control, .option],
                                      "controlCommand": [.control, .command], "option": [.option]]
        var keys: Keys = []
        if let known = legacy[rawValue] {
            keys = known
        } else {
            for part in rawValue.split(separator: "+") {
                guard let key = Key.allCases.first(where: { $0.storedName == part }) else { return nil }
                keys.insert(key.keys)
            }
        }
        let chord = PointerMoveChord(keys)
        guard chord.problem == nil else { return nil }
        self = chord
    }

    var rawValue: String {
        Key.allCases.filter { keys.contains($0.keys) }.map(\.storedName).joined(separator: "+")
    }

    var symbols: String {
        Key.allCases.filter { keys.contains($0.keys) }.map(\.symbol).joined()
    }

    /// "Option + Command (⌥⌘)".
    var label: String {
        let names = Key.allCases.filter { keys.contains($0.keys) }.map(\.name).joined(separator: " + ")
        return "\(names) (\(symbols))"
    }

    /// Why this combination can't be used, or nil when it can.
    var problem: String? {
        if keys.isEmpty { return "Choose at least one key." }
        if keys == .command { return "Command-click and Command-drag belong to apps and to macOS, so Command can’t be used alone." }
        if keys == .shift { return "Shift-click extends a selection in most apps, so Shift can’t be used alone." }
        if keys == .control { return "Control-click is a right-click, so Control can’t be used alone." }
        if keys.contains([.shift, .command]) {
            return "Shift and Command together are how a drag spans several zones, so they can’t also start a move."
        }
        return nil
    }

    /// Something worth knowing about a combination that can be used, or nil.
    var caution: String? {
        var notes: [String] = []
        if keys == .option { notes.append("Option-drag also copies files in Finder and duplicates objects in many apps.") }
        if keys == [.option, .shift] { notes.append("Some text editors use ⌥⇧-drag to select a column of text.") }
        if keys.contains(.shift) {
            notes.append("Shift also shows the zones while you move, so they appear as soon as you start. Release ⇧ while dragging to move freely.")
        }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }

    /// True when the modifiers of a mouse-down are exactly these keys. A combination without Shift
    /// also matches with Shift held, because Shift shows the zones during the move.
    func matches(_ flags: CGEventFlags) -> Bool {
        var held: Keys = []
        if flags.contains(.maskControl) { held.insert(.control) }
        if flags.contains(.maskAlternate) { held.insert(.option) }
        if flags.contains(.maskShift) { held.insert(.shift) }
        if flags.contains(.maskCommand) { held.insert(.command) }
        return keys.contains(.shift) ? held == keys : held.subtracting(.shift) == keys
    }
}
