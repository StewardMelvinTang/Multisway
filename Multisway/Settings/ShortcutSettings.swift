import SwiftUI

/// The user's global shortcuts: next / previous in stack, the window commands, and one for each zone number. Settings
/// shows them all, the layout editor those of the zones. Persisted as JSON in UserDefaults.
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
        /// Every zone number has been given a shortcut (`zoneKeys`). That happens once: one cleared later stays cleared.
        var hasZoneKeys: Bool?
    }

    private static let storageKey = "shortcuts.v2"

    private(set) var next: KeyCombo?
    private(set) var previous: KeyCombo?
    /// Zone number (1 to 8, as shown in the layout editor) → shortcut. A number always means the zone with that number.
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
        let stored = UserDefaults.standard.data(forKey: Self.storageKey).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        next = stored?.next
        previous = stored?.previous
        zones = Dictionary(uniqueKeysWithValues: (stored?.zones ?? [:]).compactMap { key, combo in Int(key).map { ($0, combo) } })
        if stored == nil {
            next = .nextInStack
            previous = .previousInStack
        }
        if let saved = stored?.commands {
            commands = Dictionary(uniqueKeysWithValues: HotKeyAction.commands.compactMap { action in
                action.storageKey.flatMap { saved[$0] }.map { (action, $0) }
            })
        } else {
            commands = Self.defaultCommands(avoiding: Set(bindings.values))
        }
        if stored?.hasZoneKeys != true {
            zones = Self.zoneKeys(zones, avoiding: Set(commandBindings.values))
            persist()
        }
    }

    /// ⌃⌥1 to ⌃⌥8 for zones 1 to 8, as far as nothing else uses them (`taken`). If the user has recorded other shortcuts
    /// for zones, the stored ones stay, and only a zone without one gets its number. Numbers alone start over, because
    /// versions before 1.0 moved them to other zones when a zone was split.
    static func zoneKeys(_ stored: [Int: KeyCombo], avoiding taken: Set<KeyCombo> = []) -> [Int: KeyCombo] {
        let numbers = Set((1...9).compactMap(KeyCombo.controlOption(digit:)))
        var zones = numbers.isSuperset(of: stored.values) ? [:] : stored
        for zone in 1...WindowLayout.maximumZones where zones[zone] == nil {
            guard let combo = KeyCombo.controlOption(digit: zone), !taken.contains(combo), !zones.values.contains(combo) else { continue }
            zones[zone] = combo
        }
        return zones
    }

    private static func defaultCommands(avoiding taken: Set<KeyCombo>) -> [HotKeyAction: KeyCombo] {
        var result: [HotKeyAction: KeyCombo] = [:]
        for action in HotKeyAction.commands where action.storageKey != nil {
            if let combo = action.defaultCombo, !taken.contains(combo) { result[action] = combo }
        }
        return result
    }

    /// Every shortcut but those of the zones.
    private var commandBindings: [HotKeyAction: KeyCombo] {
        var result = commands
        if let next { result[.next] = next }
        if let previous { result[.previous] = previous }
        return result
    }

    var bindings: [HotKeyAction: KeyCombo] {
        var result = commandBindings
        for (zone, combo) in zones { result[.snapZone(zone)] = combo }
        return result
    }

    func combo(for action: HotKeyAction) -> KeyCombo? {
        bindings[action]
    }

    /// The shortcut as the menu and the zone highlight show it: none when macOS or another app has taken it.
    func working(_ action: HotKeyAction) -> KeyCombo? {
        unavailable.contains(action) ? nil : bindings[action]
    }

    /// The action that already uses `combo`, if any (ignoring `action` itself).
    func owner(of combo: KeyCombo, excluding action: HotKeyAction? = nil,
               zones zoneDraft: [Int: KeyCombo]? = nil) -> HotKeyAction? {
        var all = commandBindings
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

    /// Back to ⌃⌥Q / ⌃⌥E for the stack and ⌃⌥1 to ⌃⌥8 for the zones.
    func restoreDefaults() {
        next = .nextInStack
        previous = .previousInStack
        zones = Self.zoneKeys([:])
        commands = Self.defaultCommands(avoiding: [])
        persist()
        onChange?()
    }

    private func persist() {
        #if DEBUG
        if DebugSnapshots.persistenceDisabled { return }
        #endif
        let stored = Stored(next: next, previous: previous,
                            zones: Dictionary(uniqueKeysWithValues: zones.map { (String($0.key), $0.value) }),
                            commands: Dictionary(uniqueKeysWithValues: commands.compactMap { action, combo in
                                action.storageKey.map { ($0, combo) }
                            }), hasZoneKeys: true)
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
