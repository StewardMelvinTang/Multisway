import AppKit
import SwiftUI

// User preferences stored in UserDefaults. Each type owns its key and default so the app,
// overlays and Settings read the same value.

enum StackAppearance {
    static let sizeKey = "stackPillSize"
    static let opacityKey = "stackPillOpacity"
    static let sizeRange = 0.6...1.35
    static let opacityRange = 0.0...1.0
    static let defaultOpacity = 0.85
    /// The tab bar has its own opacity (`tabBarOpacityKey`). Before it had, the tab bar was this much more
    /// opaque than the pill's setting; its value is seeded from that once.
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

/// What the pill and the tab bar are made of. One choice for both.
enum StackBackground: String, CaseIterable {
    /// Liquid Glass: bends what is behind it, with the edge macOS draws around it.
    case glass
    /// A matte blur.
    case frosted
    /// The background colour alone.
    case plain

    static let key = "stackBackground"

    /// Liquid Glass needs macOS 26.
    static var available: [StackBackground] {
        if #available(macOS 26, *) { allCases } else { [.frosted, .plain] }
    }

    static var standard: StackBackground { available[0] }

    static var current: StackBackground { effective(UserDefaults.standard.string(forKey: key)) }

    /// The stored choice, or the standard one where it isn't available (settings brought from a newer macOS).
    static func effective(_ stored: String?) -> StackBackground {
        stored.flatMap(StackBackground.init(rawValue:)).flatMap { available.contains($0) ? $0 : nil } ?? standard
    }

    var label: String {
        switch self {
        case .glass: "Liquid Glass"
        case .frosted: "Frosted"
        case .plain: "Solid"
        }
    }

    /// How strongly the background colour covers it at an Opacity setting (0...1). At 0 the blur is bare, and glass has a
    /// little colour where it is clear, for titles over a window of the other kind (white ones over a white page). At 1 glass is strongly
    /// tinted but still clearly glass, and the blur is as dense as a menu. Only the plain one becomes solid, and it keeps a
    /// trace of colour at 0. `underGlass`: the colour lies under the glass, which takes some of it away again, so there is
    /// more of it.
    func tint(opacity: Double, underGlass: Bool) -> Double {
        switch self {
        case .glass: (underGlass ? 0.88 * opacity * (2 - opacity) : 0.76 * opacity) + 0.25 * Self.clarity(opacity: opacity)
        case .frosted: 0.92 * opacity
        case .plain: 0.2 + 0.8 * opacity
        }
    }

    /// How much of Liquid Glass is macOS's clear kind at an Opacity setting (0...1): most of it at 0, and none from half on,
    /// where it is regular glass alone. All clear, the text of a window behind would be as sharp as the titles.
    static func clarity(opacity: Double) -> Double {
        let share = min(max(opacity / 0.5, 0), 1)
        return clearest * (1 - share * share * (3 - 2 * share))
    }

    static let clearest = 0.7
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

/// Whether to cut animations: the macOS Reduce Motion setting (Accessibility → Display). Multisway has no
/// setting of its own for this any more.
enum MotionPreference {
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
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

/// Where a pill sits in its zone until it is dragged: at the top, or upright at a side. Changing it moves every pill there.
enum PillPositionPreference {
    static let key = "pillPosition"

    static var current: StackPillPlacement.Position {
        UserDefaults.standard.string(forKey: key).flatMap(StackPillPlacement.Position.init(rawValue:)) ?? .center
    }
}

/// How far a pill keeps from the top of its zone, or from the side it stands at, in points.
enum PillOffsetPreference {
    static let key = "pillOffset"
    static let range = Double(StackPillPlacement.offsets.lowerBound)...Double(StackPillPlacement.offsets.upperBound)
    static let standard = Double(StackPillPlacement.border)

    static var current: CGFloat {
        CGFloat(StackAppearance.limit(UserDefaults.standard.object(forKey: key) as? Double ?? standard, to: range))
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

    /// As the pill's place in its zone: the middle of its top, or upright at a side.
    var placeLabel: String { self == .center ? "Top" : label }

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

/// Shows a pill over every stack that is on top in its zone, not only over the one being used. On by default.
enum AlwaysShowPillsPreference {
    static let key = "showPillsForUnfocusedStacks"

    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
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

/// Multisway's own colors, in the permission guide and in the sidebar of Settings. The welcome screen has the website's
/// (`Sheet`).
enum Brand {
    static let accent = Color(red: 0.36, green: 0.56, blue: 0.92)
    static let accentDeep = Color(red: 0.24, green: 0.44, blue: 0.84)
    static let ink700 = Color(red: 0x26 / 255, green: 0x38 / 255, blue: 0x56 / 255)
}

/// Rebuild stacks after Multisway relaunches from the saved stacks (`SavedStacks`). On by default.
enum RestoreStacksPreference {
    static let key = "restoreStacks"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
    }
}

/// Apps Multisway leaves alone (`AppException`), as Settings → Snapping & Movement → App Exceptions lists them.
enum AppExceptions {
    static func load() -> [AppException] { AppExceptionStore.load(from: .standard) }

    static func save(_ entries: [AppException]) { AppExceptionStore.save(entries, to: .standard) }

    static func excludes(_ bundleID: String?, _ kind: AppException.Kind) -> Bool {
        guard let bundleID, let entry = load().first(where: { $0.bundleID == bundleID }) else { return false }
        return entry.excludes(kind)
    }

    static func excludes(pid: pid_t, _ kind: AppException.Kind) -> Bool {
        excludes(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, kind)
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

/// Stack maximized windows (Settings → Window Stacks → Behavior) and Green button maximizes (Settings → Snapping & Movement →
/// Maximizing), both off by default.
/// (An earlier build also had "doubleClickTitleBarMaximizes"; it is no longer read, and a stored value is left alone. So are the
/// "titleBarTakeoverOverride.…" keys, from when Multisway left the green button to other tools.)
enum MaximizedWindowsPreference {
    /// Windows that fill the screen form a whole-screen stack per display (`ZoneID.screen`).
    static let stackKey = "stackMaximizedWindows"
    /// A plain click on the green button maximizes (as ⌃⌥↩); ⌥-click takes the window to native full screen.
    static let greenButtonKey = "greenButtonMaximizes"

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

    /// Under Green button maximizes, on by default: the window grows and shrinks smoothly (not with Reduce Motion).
    static let animatesKey = "greenButtonAnimates"
    static var animates: Bool { UserDefaults.standard.object(forKey: animatesKey) as? Bool ?? true }
    /// Under Green button maximizes, on by default: dragging a maximized window by its title bar gives it its
    /// earlier size back.
    static let restoresOnDragKey = "greenButtonRestoresOnDrag"
    static var restoresOnDrag: Bool { UserDefaults.standard.object(forKey: restoresOnDragKey) as? Bool ?? true }
}

/// Settings → Layouts → Snap zones to common shapes, on by default: in the layout editor, a divider drag snaps so a
/// zone beside it takes a common shape (`ZoneShapes.snap`).
enum ZoneShapePreference {
    static let snapKey = "snapZonesToCommonShapes"
    static var snaps: Bool { UserDefaults.standard.object(forKey: snapKey) as? Bool ?? true }
}
