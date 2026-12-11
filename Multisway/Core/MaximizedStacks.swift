import CoreGraphics

// Maximized windows: the whole-screen stack (Settings → Window Stacks → Maximized Windows → Stack maximized
// windows), the green button and the title-bar double-click. Everything here is a plain value or a pure
// decision, so it can be checked without real windows (Tests/CoreChecks.swift).

extension ZoneID {
    /// The key of a display's whole-screen stack. It is never a layout zone's key (those are UUIDs or the
    /// built-in layouts' short ids), so the stack belongs to the display, not to its layout: layout changes,
    /// workspace switches, splits and merges don't touch it. `WindowLayout.region` resolves it to the
    /// display's usable area.
    static let screenKey = "multisway.whole-screen"

    /// The whole-screen stack of `display` (its stable display ID).
    static func screen(_ display: String) -> ZoneID { ZoneID(display: display, key: screenKey) }

    var isScreen: Bool { keys == [Self.screenKey] }
}

enum MaximizedStacks {
    /// How far a maximized window's top-left corner, and its right and bottom edges past the usable area,
    /// may be off and still count as filling the screen.
    static let edgeTolerance: CGFloat = 4
    /// How far short of the usable area's right and bottom edges a window may stop and still fill it: apps that
    /// size their windows in steps (a terminal's rows) round down when they are maximized.
    static let stepTolerance: CGFloat = 24

    /// True when a window at `frame` fills the display's usable area (`usable`: the visible frame, without the
    /// menu bar and the Dock), or the space below the tab bar strip at its top, as a whole-screen stack of two or
    /// more puts its windows. A window a little short (`stepTolerance`) counts; one clearly smaller, or one
    /// that covers the menu bar too (native full screen, own Space), doesn't.
    static func fillsScreen(_ frame: CGRect, usable: CGRect) -> Bool {
        guard !usable.isEmpty else { return false }
        let below = StackFrames.windowFrame(zone: usable, style: .tabBar, members: 2)
        return covers(frame, usable) || (below != usable && covers(frame, below))
    }

    private static func covers(_ frame: CGRect, _ target: CGRect) -> Bool {
        abs(frame.minX - target.minX) <= edgeTolerance && abs(frame.minY - target.minY) <= edgeTolerance
            && frame.maxX <= target.maxX + edgeTolerance && frame.maxX >= target.maxX - stepTolerance
            && frame.maxY <= target.maxY + edgeTolerance && frame.maxY >= target.maxY - stepTolerance
    }

    /// Whether a window that isn't in any stack joins its display's whole-screen stack: the setting is on, the
    /// window isn't in native full screen (`isFullScreen`, from Accessibility), it fills the usable area, and no
    /// zone of the display's layout already is the whole screen (the Full Screen layout's one zone, `zones`):
    /// a window filling such a zone joins that zone's stack, as it always has.
    static func joins(_ frame: CGRect, usable: CGRect, isFullScreen: Bool, zones: [CGRect], enabled: Bool) -> Bool {
        enabled && !isFullScreen && fillsScreen(frame, usable: usable)
            && !zones.contains { StackFrames.fills(frame, zone: $0) }
    }

    /// Whether a member of a zone's stack (`zone`: that zone's whole frame), now seen at `observed`, moves to the
    /// whole-screen stack: something maximized it (the green button, macOS Fill, another window tool, a
    /// title-bar double-click). Not while it answers Multisway's own move (`answered`), not in native full screen,
    /// and not when its zone already is the whole screen.
    static func movesToScreen(_ observed: CGRect, zone: CGRect, usable: CGRect, isFullScreen: Bool,
                              answered: Bool, enabled: Bool) -> Bool {
        enabled && !answered && !isFullScreen && fillsScreen(observed, usable: usable)
            && !fillsScreen(zone, usable: usable)
    }

    /// Whether a member of a whole-screen stack, now seen at `observed`, leaves it: it no longer fills the screen
    /// (un-maximized, resized smaller, dragged away). A window still answering Multisway's own move
    /// (`answered`) stays, as a zone's member does; so does one in native full screen (it comes back).
    static func leaves(_ observed: CGRect, usable: CGRect, answered: Bool, isFullScreen: Bool) -> Bool {
        !answered && !isFullScreen && !fillsScreen(observed, usable: usable)
    }

    /// The stack a snap into `region` (a zone or a span on `display`) joins. With the setting on, a span over every
    /// zone of the layout (`layoutKeys`), which is the whole usable area, is the whole-screen stack: one stack per
    /// display for that rectangle, whose identity survives layout changes. A single zone is always itself, also
    /// the Full Screen layout's one zone.
    static func stackZone(for region: ZoneID, layoutKeys: [String], enabled: Bool) -> ZoneID {
        guard enabled, region.keys.count > 1, Set(region.keys) == Set(layoutKeys) else { return region }
        return .screen(region.display)
    }

    /// What ⌃⌥↩ (Maximize / Return to Zone, the green button, a title-bar double-click) does with the setting on.
    enum Toggle: Equatable, Sendable {
        /// Fill the screen and join the whole-screen stack.
        case joinScreenStack
        /// Back into this zone's stack (the one it was maximized from).
        case returnToZone(ZoneID)
        /// Back to the frame it had before (a window that wasn't in a zone), leaving the whole-screen stack.
        case returnToFrame
        /// A whole-screen member with nothing remembered to go back to (it was already maximized when it joined, or
        /// Multisway relaunched since): it leaves the stack at a frame of its own (`leaveFrame`), so the command,
        /// and the green button, never dead-end on a maximized window.
        case leaveStack
        /// In a zone that already is the whole screen (the Full Screen layout): nothing to do.
        case alreadyFull
    }

    /// - `inScreenStack`: the window is a member of a whole-screen stack.
    /// - `returnZone`: the zone it was maximized from, when that zone still exists on its display.
    /// - `hasReturnFrame`: the frame it had before Multisway maximized it, when it wasn't in a zone.
    /// - `zoneFillsScreen`: it is in a zone that already is the whole screen (the Full Screen layout).
    static func toggle(inScreenStack: Bool, returnZone: ZoneID?, hasReturnFrame: Bool, zoneFillsScreen: Bool) -> Toggle {
        if inScreenStack {
            if let returnZone { return .returnToZone(returnZone) }
            return hasReturnFrame ? .returnToFrame : .leaveStack
        }
        return zoneFillsScreen ? .alreadyFull : .joinScreenStack
    }

    /// Where a maximized window goes when it leaves with nothing to return to: its remembered size (`restoreSize`)
    /// centred on the usable area, when that is clearly smaller than the screen; otherwise three quarters of the
    /// usable area, centred.
    static func leaveFrame(restoreSize: CGSize?, usable: CGRect) -> CGRect {
        var size = CGSize(width: (usable.width * 0.75).rounded(), height: (usable.height * 0.75).rounded())
        if let restoreSize, restoreSize.width >= 120, restoreSize.height >= 80,
           restoreSize.width <= usable.width, restoreSize.height <= usable.height,
           !fillsScreen(CGRect(origin: usable.origin, size: restoreSize), usable: usable) {
            size = restoreSize
        }
        return CGRect(x: (usable.midX - size.width / 2).rounded(), y: (usable.midY - size.height / 2).rounded(),
                      width: size.width, height: size.height)
    }
}

/// A click on a window's title bar that Multisway may take over: the green button (Green button maximizes) or a
/// double-click (Double-click title bar to maximize). The event tap only holds a press back when `candidate`
/// says it could be one; Accessibility then says what is under the pointer (`Hit`) and `verdict` decides.
enum TitleBarClick {
    /// The top part of a window where its title bar and toolbar are. Unified toolbars are about 52 pt tall.
    static let band: CGFloat = 64
    /// The traffic-light buttons sit within this of the window's left edge.
    static let buttonReach: CGFloat = 100

    struct Candidate: Equatable, Sendable {
        var greenButton = false
        var doubleClick = false
        var isEmpty: Bool { !greenButton && !doubleClick }
    }

    struct Modifiers: Equatable, Sendable {
        var option = false
        var command = false
        var control = false
        var shift = false
        var none: Bool { !option && !command && !control && !shift }
    }

    /// What a left press at `point` on a window at `frame` (the window server's frame, top-left origin) could be.
    /// Cheap: no Accessibility. `clickState`: 1 for a single click, 2 for the second press of a double-click.
    static func candidate(at point: CGPoint, frame: CGRect, clickState: Int64, modifiers: Modifiers,
                          greenButton: Bool, doubleClick: Bool) -> Candidate {
        var result = Candidate()
        guard frame.contains(point) else { return result }
        let down = point.y - frame.minY, across = point.x - frame.minX
        guard down >= 0, down < band else { return result }
        // Plain click, or ⌥-click for native full screen.
        let greenModifiers = modifiers.none || (modifiers.option && !modifiers.command && !modifiers.control && !modifiers.shift)
        result.greenButton = greenButton && across < buttonReach && greenModifiers
        result.doubleClick = doubleClick && clickState == 2 && modifiers.none
        return result
    }

    /// What Accessibility found at the press: the element hit, its parent, and its window.
    struct Hit: Equatable, Sendable {
        var role: String?
        var subrole: String?
        var parentRole: String?
        var windowSubrole: String?
        var windowIsFullScreen = false
        /// The element's AXEnabled (a disabled green button: a window that can't be resized).
        var enabled = true
    }

    enum Verdict: Equatable, Sendable {
        /// Not ours: the press goes to the app as it was.
        case pass
        /// Maximize the window (the same command as ⌃⌥↩), and keep the click from the app.
        case maximize
        /// ⌥-click on the green button: native full screen.
        case fullScreen
        /// The green button pressed again in a double-click: kept from the app, nothing done (the first click
        /// already maximized; passing it on would take the window to full screen).
        case swallow
    }

    static let greenButtonSubroles: Set<String> = ["AXFullScreenButton", "AXZoomButton"]

    /// Whether the element under a double-click is the window's own title bar: the window itself (the bare title
    /// bar), its title text, or the empty part of a standard toolbar. Anything else — a button, a text field, a
    /// tab, a group or web area (custom title bars: Chrome's tab strip, Electron and web apps) — isn't, and the
    /// double-click goes to the app.
    static func isTitleBar(_ hit: Hit) -> Bool {
        switch hit.role {
        case "AXWindow": return true
        case "AXToolbar": return true
        case "AXStaticText": return hit.parentRole == "AXWindow"
        default: return false
        }
    }

    static func verdict(_ candidate: Candidate, hit: Hit, clickState: Int64, option: Bool) -> Verdict {
        guard hit.windowSubrole == "AXStandardWindow" else { return .pass }
        if let subrole = hit.subrole, greenButtonSubroles.contains(subrole) {
            // In full screen the green button takes the window out of it: that stays macOS's.
            guard candidate.greenButton, hit.enabled, !hit.windowIsFullScreen else { return .pass }
            if clickState > 1 { return .swallow }
            return option ? .fullScreen : .maximize
        }
        if candidate.doubleClick, !hit.windowIsFullScreen, isTitleBar(hit) { return .maximize }
        return .pass
    }
}

/// Other apps that take over the green button or the title-bar double-click. While one runs, Multisway doesn't
/// intercept either and says why in Settings. Found by bundle ID among running apps; their settings are never read.
enum TitleBarTakeovers {
    struct Tool: Equatable, Sendable {
        let name: String
        /// A bundle ID, or its start (Moom's App Store copy has its own ID).
        let bundleID: String
        let prefix: Bool
    }

    static let tools: [Tool] = [
        Tool(name: "Vorssaint", bundleID: "com.vorssaint.utils", prefix: false),
        Tool(name: "Supercharge", bundleID: "com.sindresorhus.Supercharge", prefix: false),
        Tool(name: "BetterTouchTool", bundleID: "com.hegenberg.BetterTouchTool", prefix: false),
        Tool(name: "Moom", bundleID: "com.manytricks.Moom", prefix: true),
    ]

    /// The names of the tools among `running` (bundle IDs), in `tools` order, each once.
    static func running(_ running: [String]) -> [String] {
        tools.filter { tool in
            running.contains { tool.prefix ? $0.hasPrefix(tool.bundleID) : $0 == tool.bundleID }
        }.map(\.name)
    }
}

/// macOS's own "Double-click a window's title bar to" (Desktop & Dock), read only.
enum MacDoubleClickAction: Equatable, Sendable {
    case fill, zoom, minimize, doNothing
    /// Never changed: macOS uses its default.
    case macOSDefault

    /// From `AppleActionOnDoubleClick` (global domain: "Fill", "Maximize", "Minimize", "None") and the older
    /// `AppleMiniaturizeOnDoubleClick`.
    init(action: String?, legacyMinimize: Bool?) {
        switch action {
        case "Fill": self = .fill
        case "Maximize": self = .zoom
        case "Minimize": self = .minimize
        case "None": self = .doNothing
        default: self = legacyMinimize == true ? .minimize : .macOSDefault
        }
    }

    var label: String {
        switch self {
        case .fill: "Fill"
        case .zoom: "Zoom"
        case .minimize: "Minimize"
        case .doNothing: "Do Nothing"
        case .macOSDefault: "macOS default"
        }
    }
}
