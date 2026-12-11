import AppKit
import SwiftUI

// User preferences stored in UserDefaults. Each type owns its key and default so the app,
// overlays and Settings read the same value.

enum StackAppearance {
    static let sizeKey = "stackPillSize"
    static let opacityKey = "stackPillOpacity"
    static let sizeRange = 0.8...1.35
    static let opacityRange = 0.20...1.0
    static let defaultOpacity = 0.85
    /// The tab bar has its own opacity (`tabBarOpacityKey`). Before it had, the tab bar was this much more
    /// opaque than the pill's setting; its value is seeded from that once, so nothing changes on upgrade.
    static let tabBarExtraOpacity = 0.2
    static let tabBarOpacityKey = "tabBarOpacity"

    static var pillOpacity: Double {
        limit(UserDefaults.standard.object(forKey: opacityKey) as? Double ?? defaultOpacity, to: opacityRange)
    }

    static var tabBarOpacity: Double {
        let stored = UserDefaults.standard.object(forKey: tabBarOpacityKey) as? Double
        return limit(stored ?? min(1, pillOpacity + tabBarExtraOpacity), to: opacityRange)
    }

    /// Stores the tab bar's opacity the first time this version runs: the pill's setting plus 20 points,
    /// as the tab bar looked before it had its own.
    static func seedTabBarOpacity() {
        guard UserDefaults.standard.object(forKey: tabBarOpacityKey) == nil else { return }
        UserDefaults.standard.set(tabBarOpacity, forKey: tabBarOpacityKey)
    }
    /// Multiplies the pill's hover animation time: below 1 is quicker.
    static let hoverSpeedKey = "stackPillHoverSpeed"

    static var hoverTimeScale: Double {
        let stored = UserDefaults.standard.object(forKey: hoverSpeedKey) as? Double ?? 1
        return min(max(stored, 0.4), 2)
    }

    static func limit(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

enum AppAppearance: String, CaseIterable {
    case system, light, dark

    static let key = "appAppearance"

    static var current: Self {
        UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }

    var label: String {
        switch self {
        case .system: "Follow System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var native: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum MotionPreference {
    static let key = "reduceMotion"

    static var reduce: Bool {
        UserDefaults.standard.bool(forKey: key) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

/// Adds a standard window to a zone's stack, without moving it, when its frame already
/// matches that zone (for example after an app restores its last window position).
enum AutoStackPreference {
    static let key = "autoJoinMatchingWindows"

    static var enabled: Bool {
        #if DEBUG
        // The Debug command runner leaves the user's own windows alone: it stacks only what it snaps.
        if UserDefaults.standard.bool(forKey: "MultiswayDebugNoPersist")
            || UserDefaults.standard.string(forKey: "MultiswayDebugStackKey") != nil { return false }
        #endif
        return UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

/// Whether the status item is shown. When hidden, opening Multisway again shows Settings.
enum MenuBarPreference {
    static let key = "showMenuBarIcon"

    static var visible: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

/// Unread-badge dots on stack tabs. Reading them polls the Dock every few seconds while a pill
/// is visible, so turning this off removes that background work.
enum BadgePreference {
    static let key = "showStackBadges"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

/// The × on each tab (tab bar) or app icon (expanded pill) that closes that window: never, while the
/// pointer is over that tab, or always. Default: on hover.
enum CloseButtonsPreference {
    static let key = "stackCloseButtons"

    enum Mode: String, CaseIterable, Sendable {
        case off, hover, always

        var label: String {
            switch self {
            case .off: "Off"
            case .hover: "On hover"
            case .always: "Always"
            }
        }
    }

    static var current: Mode {
        get { UserDefaults.standard.string(forKey: key).flatMap(Mode.init(rawValue:)) ?? .hover }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

/// Where a pill sits along the top of its zone until it is dragged. Changing it moves every pill there.
enum PillPositionPreference {
    static let key = "pillPosition"

    static var current: StackPillPlacement.Position {
        UserDefaults.standard.string(forKey: key).flatMap(StackPillPlacement.Position.init(rawValue:)) ?? .center
    }
}

/// How the icon and title sit inside each tab of the tab bar. Default: centred.
enum TabLabelAlignmentPreference {
    static let key = "tabLabelAlignment"

    static var current: StackPillPlacement.Position {
        UserDefaults.standard.string(forKey: key).flatMap(StackPillPlacement.Position.init(rawValue:)) ?? .center
    }
}

extension StackPillPlacement.Position {
    var label: String {
        switch self {
        case .left: "Left"
        case .center: "Center"
        case .right: "Right"
        }
    }

    var alignment: Alignment {
        switch self {
        case .left: .leading
        case .center: .center
        case .right: .trailing
        }
    }
}

/// The speaker on the icons of apps playing sound. Off stops listening to Core Audio altogether.
enum SoundBadgePreference {
    static let key = "showSoundBadge"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
    }
}

/// Dragging a tab, or an app on the pill, to another zone. Off: tabs are only clicked, and the pill's
/// apps move the pill as the rest of it does.
enum TabDragPreference {
    static let key = "dragTabsToZones"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
    }
}

/// Gives a snapped window back the size it had before it was snapped when it is dragged out of its zone.
enum RestoreSizePreference {
    static let key = "restoreSizeOnDragOut"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

/// Shows a pill over every stack that is on top in its zone, not only the stack being used.
/// Costs a light check of the window list a little more than once a second while it is on.
enum AlwaysShowPillsPreference {
    static let key = "showPillsForUnfocusedStacks"

    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }
}

/// Pill (a floating pill near the top of the zone) or Tab bar (a strip of tabs along the top of the
/// zone, with the stack's windows below it). Default Pill. Settings and the pill's own button flip it.
enum StackStylePreference {
    static let key = "stackStyle"

    static var current: StackStyle {
        get { UserDefaults.standard.string(forKey: key).flatMap(StackStyle.init(rawValue:)) ?? .pill }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

extension StackStyle {
    var label: String { self == .pill ? "Pill" : "Tab bar" }
    /// The symbol of the button that switches *to* this style.
    var switchSymbol: String { self == .pill ? "capsule" : "menubar.rectangle" }
    var switchHelp: String { self == .pill ? "Show window stacks as pills" : "Show window stacks as a tab bar" }
}

/// Resizes a window by holding the move-from-anywhere keys and dragging inside it with the right
/// mouse button. Off by default; uses the same keys as `PointerMoveChord`.
enum PointerResizePreference {
    static let key = "pointerResizeEnabled"

    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }
}

enum OnboardingPreference {
    static let key = "hasCompletedOnboarding"

    static var completed: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// Colour and strength of the zone highlight shown while dragging, and of the shared-edge line.
enum HighlightPreference {
    enum Style: String, CaseIterable, Identifiable {
        case accent, graphite

        var id: String { rawValue }
        var label: String { self == .accent ? "System Accent" : "Graphite" }
    }

    static let styleKey = "highlightStyle"
    static let fillKey = "zonePreviewFill"
    static let labelKey = "zonePreviewLabel"
    static let fillRange = 0.05...0.40
    static let defaultFill = 0.14

    static var style: Style {
        UserDefaults.standard.string(forKey: styleKey).flatMap(Style.init(rawValue:)) ?? .accent
    }

    static var fillOpacity: Double {
        let stored = UserDefaults.standard.object(forKey: fillKey) as? Double ?? defaultFill
        return min(max(stored, fillRange.lowerBound), fillRange.upperBound)
    }

    static var showsLabel: Bool {
        UserDefaults.standard.object(forKey: labelKey) as? Bool ?? true
    }

    static var nsColor: NSColor {
        style == .accent ? .controlAccentColor : .systemGray
    }

    static var color: Color { Color(nsColor: nsColor) }
}

/// Colours for Multisway's own screens (the welcome screen): deep ink with a calm blue accent and
/// slate greys. The app icon keeps its own artwork; see Multisway-Icon-Pack/README.md.
enum Brand {
    static let accent = Color(red: 0.36, green: 0.56, blue: 0.92)
    static let accentBright = Color(red: 0.56, green: 0.72, blue: 0.98)
    static let accentDeep = Color(red: 0.24, green: 0.44, blue: 0.84)
    static let slate = Color(red: 0.36, green: 0.44, blue: 0.58)
    static let slateDeep = Color(red: 0.20, green: 0.26, blue: 0.38)
    static let ink950 = Color(red: 0x0A / 255, green: 0x11 / 255, blue: 0x1E / 255)
    static let ink900 = Color(red: 0x10 / 255, green: 0x1B / 255, blue: 0x2D / 255)
    static let ink800 = Color(red: 0x1A / 255, green: 0x29 / 255, blue: 0x42 / 255)
    static let ink700 = Color(red: 0x26 / 255, green: 0x38 / 255, blue: 0x56 / 255)
    static let mist = Color(red: 0xF4 / 255, green: 0xF7 / 255, blue: 0xFB / 255)
}

/// Rebuild stacks after Multisway relaunches from the saved stacks (`SavedStacks`). On by default.
enum RestoreStacksPreference {
    static let key = "restoreStacks"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
    }
}

/// Apps Multisway's snapping and stacks leave alone, by bundle identifier. Stored as JSON in UserDefaults.
/// Moving and resizing from anywhere has its own list (`PointerExclusions`).
enum AppExclusions {
    enum Rule: String, Codable, CaseIterable, Sendable {
        /// Never snapped, moved into zones or stacked, by any command or drag.
        case snapping
        /// Can be snapped by hand, but never added to a stack automatically.
        case autoJoin

        var label: String {
            switch self {
            case .snapping: "Ignore completely"
            case .autoJoin: "No automatic stacking"
            }
        }
    }

    struct Entry: Codable, Hashable, Identifiable, Sendable {
        var bundleID: String
        var name: String
        var rule: Rule
        var id: String { bundleID }
    }

    /// One stored entry. Before the lists were separated, this list also held
    /// "Don’t move or resize from anywhere"; `PointerExclusions` takes those over.
    private struct StoredEntry: Codable {
        var bundleID: String
        var name: String
        var rule: String
    }

    static let key = "appExclusions"
    static let legacyPointerRule = "pointerGestures"

    static func load() -> [Entry] {
        PointerExclusions.migrateIfNeeded()
        return stored().compactMap { entry in
            Rule(rawValue: entry.rule).map { Entry(bundleID: entry.bundleID, name: entry.name, rule: $0) }
        }
    }

    static func save(_ entries: [Entry]) {
        let stored = entries.map { StoredEntry(bundleID: $0.bundleID, name: $0.name, rule: $0.rule.rawValue) }
        if let data = try? JSONEncoder().encode(stored) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Entries from the earlier format that belong to the move-from-anywhere list, removed from this one.
    fileprivate static func takeLegacyPointerEntries() -> [PointerExclusions.Entry] {
        let entries = stored()
        let legacy = entries.filter { $0.rule == legacyPointerRule }
        guard !legacy.isEmpty else { return [] }
        let kept = entries.filter { $0.rule != legacyPointerRule }
        if let data = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(data, forKey: key) }
        return legacy.map { PointerExclusions.Entry(bundleID: $0.bundleID, name: $0.name) }
    }

    private static func stored() -> [StoredEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let entries = try? JSONDecoder().decode([StoredEntry].self, from: data) else { return [] }
        return entries
    }

    /// True when the app is excluded from `rule`. An app that is never snapped is never auto-joined either.
    static func excludes(_ bundleID: String?, _ rule: Rule) -> Bool {
        guard let bundleID, let entry = load().first(where: { $0.bundleID == bundleID }) else { return false }
        return entry.rule == rule || entry.rule == .snapping
    }

    static func excludes(pid: pid_t, _ rule: Rule) -> Bool {
        excludes(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, rule)
    }
}

/// Apps whose windows are not moved or resized from anywhere (the hold keys plus a drag inside the
/// window), for apps that use those keys and clicks themselves. Separate from `AppExclusions`: an app
/// can be left out of one, the other, or both.
enum PointerExclusions {
    struct Entry: Codable, Hashable, Identifiable, Sendable {
        var bundleID: String
        var name: String
        var id: String { bundleID }
    }

    static let key = "pointerExclusions"

    static func load() -> [Entry] {
        migrateIfNeeded()
        guard let data = UserDefaults.standard.data(forKey: key),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries
    }

    static func save(_ entries: [Entry]) {
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Moves "Don’t move or resize from anywhere" entries out of the older combined list, once.
    static func migrateIfNeeded() {
        guard UserDefaults.standard.object(forKey: key) == nil else { return }
        save(AppExclusions.takeLegacyPointerEntries())
    }

    static func excludes(pid: pid_t) -> Bool {
        guard let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
        return load().contains { $0.bundleID == bundleID }
    }
}

/// macOS's own window tiling (macOS 15 and later), read from its preferences. Read only: Multisway
/// never changes these settings, it only explains how they interact and links to them.
enum MacTiling {
    struct State: Equatable {
        /// nil means the setting has never been changed, so macOS uses its default.
        var edgeDrag: Bool?
        var menuBarDrag: Bool?
        var optionDrag: Bool?
        var margins: Bool?

        /// macOS defaults: edge and menu-bar tiling on; ⌥ tiling and margins as macOS ships them.
        var tilesAtEdges: Bool { edgeDrag ?? true }
        var tilesAtMenuBar: Bool { menuBarDrag ?? true }
    }

    static var available: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 15 }

    static func read() -> State {
        func value(_ key: String) -> Bool? {
            (CFPreferencesCopyAppValue(key as CFString, "com.apple.WindowManager" as CFString) as? NSNumber)?.boolValue
        }
        return State(edgeDrag: value("EnableTilingByEdgeDrag"), menuBarDrag: value("EnableTopTilingByEdgeDrag"),
                     optionDrag: value("EnableTilingOptionAccelerator"), margins: value("EnableTiledWindowMargins"))
    }

    /// System Settings ▸ Desktop & Dock, where the tiling options live.
    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Settings → Window Stacks → Maximized Windows. All three are off by default.
enum MaximizedWindowsPreference {
    /// Windows that fill the screen form a whole-screen stack per display (`ZoneID.screen`).
    static let stackKey = "stackMaximizedWindows"
    /// A plain click on the green button maximizes (as ⌃⌥↩); ⌥-click takes the window to native full screen.
    static let greenButtonKey = "greenButtonMaximizes"
    /// A double-click on a standard title bar maximizes (as ⌃⌥↩).
    static let doubleClickKey = "doubleClickTitleBarMaximizes"

    static var stacksMaximized: Bool {
        #if DEBUG
        // The Debug command runner turns it on only with `-MultiswayDebugMaximizedStacks YES`, and then only
        // for its test apps (`WindowController.debugExcludes`).
        if UserDefaults.standard.bool(forKey: "MultiswayDebugNoPersist")
            || UserDefaults.standard.string(forKey: "MultiswayDebugStackKey") != nil {
            return UserDefaults.standard.bool(forKey: "MultiswayDebugMaximizedStacks")
        }
        #endif
        return UserDefaults.standard.bool(forKey: stackKey)
    }

    static var greenButton: Bool { UserDefaults.standard.bool(forKey: greenButtonKey) }
    static var doubleClick: Bool { UserDefaults.standard.bool(forKey: doubleClickKey) }
}

/// macOS's "Double-click a window's title bar to" (System Settings → Desktop & Dock), read only.
enum MacDoubleClick {
    static func read() -> MacDoubleClickAction {
        let action = CFPreferencesCopyAppValue("AppleActionOnDoubleClick" as CFString, kCFPreferencesAnyApplication) as? String
        let legacy = (CFPreferencesCopyAppValue("AppleMiniaturizeOnDoubleClick" as CFString, kCFPreferencesAnyApplication) as? NSNumber)?.boolValue
        return MacDoubleClickAction(action: action, legacyMinimize: legacy)
    }
}
