import SwiftUI

/// The user's global shortcuts: next / previous in stack (edited in Settings) and one optional
/// shortcut per zone number (edited in the layout editor). Persisted as JSON in UserDefaults.
@MainActor
@Observable
final class ShortcutSettings {
    private struct Stored: Codable {
        var next: KeyCombo?
        var previous: KeyCombo?
        var zones: [String: KeyCombo]
        /// Shortcuts for the move, maximize, restore and picker commands. Missing in files written before
        /// these commands existed; then their defaults apply once.
        var commands: [String: KeyCombo]?
    }

    private static let storageKey = "shortcuts.v2"

    private(set) var next: KeyCombo?
    private(set) var previous: KeyCombo?
    /// Zone number (1-based, as shown in the layout editor) → shortcut.
    private(set) var zones: [Int: KeyCombo]
    /// Move, maximize, restore and stack-picker shortcuts.
    private(set) var commands: [HotKeyAction: KeyCombo] = [:]
    var unavailable: Set<HotKeyAction> = []
    /// True while any shortcut recorder is listening; global hotkeys are released meanwhile.
    var isRecording = false {
        didSet { if isRecording != oldValue { onRecordingChange?(isRecording) } }
    }
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onRecordingChange: ((Bool) -> Void)?

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            next = stored.next
            previous = stored.previous
            zones = Dictionary(uniqueKeysWithValues: stored.zones.compactMap { key, combo in
                Int(key).map { ($0, combo) }
            })
            if let saved = stored.commands {
                commands = Dictionary(uniqueKeysWithValues: HotKeyAction.commands.compactMap { action in
                    action.storageKey.flatMap { saved[$0] }.map { (action, $0) }
                })
            } else {
                commands = Self.defaultCommands(avoiding: Set(bindings.values))
                persist()
            }
        } else {
            // First run of this version: Q / E for the stack, and keep the earlier ⌃⌥digit choices
            // for zones 1 and 2 ("shortcut.snapLeft" / "shortcut.snapRight"; 0 meant Off).
            next = .nextInStack
            previous = .previousInStack
            var migrated: [Int: KeyCombo] = [:]
            for (zone, key) in [(1, "shortcut.snapLeft"), (2, "shortcut.snapRight")] {
                let digit = defaults.object(forKey: key) as? Int ?? zone
                if let combo = KeyCombo.controlOption(digit: digit) { migrated[zone] = combo }
            }
            zones = migrated
            commands = Self.defaultCommands(avoiding: Set(bindings.values))
            persist()
        }
    }

    private static func defaultCommands(avoiding taken: Set<KeyCombo>) -> [HotKeyAction: KeyCombo] {
        var result: [HotKeyAction: KeyCombo] = [:]
        for action in HotKeyAction.commands where action.storageKey != nil {
            if let combo = action.defaultCombo, !taken.contains(combo) { result[action] = combo }
        }
        return result
    }

    var bindings: [HotKeyAction: KeyCombo] {
        var result: [HotKeyAction: KeyCombo] = [:]
        if let next { result[.next] = next }
        if let previous { result[.previous] = previous }
        for (zone, combo) in zones { result[.snapZone(zone)] = combo }
        for (action, combo) in commands { result[action] = combo }
        return result
    }

    func combo(for action: HotKeyAction) -> KeyCombo? {
        bindings[action]
    }

    /// The action that already uses `combo`, if any (ignoring `action` itself).
    func owner(of combo: KeyCombo, excluding action: HotKeyAction? = nil,
               zones zoneDraft: [Int: KeyCombo]? = nil) -> HotKeyAction? {
        var all = bindings.filter { if case .snapZone = $0.key { return false } else { return true } }
        for (zone, value) in zoneDraft ?? zones { all[.snapZone(zone)] = value }
        return all.first { $0.key != action && $0.value == combo }?.key
    }

    /// Assigns or clears a shortcut. Returns the conflicting action instead of assigning a duplicate.
    @discardableResult
    func set(_ combo: KeyCombo?, for action: HotKeyAction) -> HotKeyAction? {
        if let combo, let conflict = owner(of: combo, excluding: action) { return conflict }
        switch action {
        case .next: next = combo
        case .previous: previous = combo
        case .snapZone(let zone): zones[zone] = combo
        case .move, .maximize, .restore, .stackPicker: commands[action] = combo
        }
        persist()
        onChange?()
        return nil
    }

    /// Commits the zone shortcuts edited in the layout editor.
    func replaceZones(_ updated: [Int: KeyCombo]) {
        guard updated != zones else { return }
        zones = updated
        persist()
        onChange?()
    }

    /// Back to ⌃⌥Q / ⌃⌥E for the stack and ⌃⌥1 / ⌃⌥2 for the first two zones.
    func restoreDefaults() {
        next = .nextInStack
        previous = .previousInStack
        zones = [:]
        for zone in 1...2 { zones[zone] = KeyCombo.controlOption(digit: zone) }
        commands = Self.defaultCommands(avoiding: [])
        persist()
        onChange?()
    }

    /// ⌃⌥<zone number> when that is free, otherwise the first free ⌃⌥digit.
    func defaultCombo(forZone zone: Int, zones zoneDraft: [Int: KeyCombo]) -> KeyCombo? {
        let candidates = ([zone] + Array(1...9)).compactMap(KeyCombo.controlOption(digit:))
        return candidates.first { owner(of: $0, excluding: .snapZone(zone), zones: zoneDraft) == nil }
    }

    private func persist() {
        let stored = Stored(next: next, previous: previous,
                            zones: Dictionary(uniqueKeysWithValues: zones.map { (String($0.key), $0.value) }),
                            commands: Dictionary(uniqueKeysWithValues: commands.compactMap { action, combo in
                                action.storageKey.map { ($0, combo) }
                            }))
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
