import CoreGraphics

// Maximized windows: the whole-screen stack (Settings → Window Stacks → Maximized Windows → Stack maximized
// windows) and the green button. Everything here is a plain value or a pure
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
    /// a title-bar double-click through macOS). Not while it answers Multisway's own move (`answered`), not in native full screen,
    /// and not when its zone already is the whole screen.
    static func movesToScreen(_ observed: CGRect, zone: CGRect, usable: CGRect, isFullScreen: Bool,
                              answered: Bool, enabled: Bool) -> Bool {
        enabled && !answered && !isFullScreen && fillsScreen(observed, usable: usable)
            && !fillsScreen(zone, usable: usable)
    }

    /// A display as `screenJoined` sees it: its stable ID, its usable area and its layout's zones.
    struct Screen: Equatable, Sendable {
        let id: String
        let usable: CGRect
        let zones: [CGRect]
    }

    /// The display whose whole-screen stack a member of a zone's stack (`zone`, on display `home`), now seen at
    /// `observed`, moves to; nil when it stays where it is. On its own display `movesToScreen` decides. A window
    /// that was taken to another display and maximized there belongs to that display's whole-screen stack, by the
    /// rule for a window that isn't in a stack (`joins`).
    static func screenJoined(_ observed: CGRect, home: String, zone: CGRect, screens: [Screen], isFullScreen: Bool,
                             answered: Bool, enabled: Bool) -> String? {
        guard enabled, !answered, !isFullScreen else { return nil }
        return screens.first { screen in
            screen.id == home
                ? movesToScreen(observed, zone: zone, usable: screen.usable, isFullScreen: false, answered: false, enabled: true)
                : joins(observed, usable: screen.usable, isFullScreen: false, zones: screen.zones, enabled: true)
        }?.id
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

    /// What ⌃⌥↩ (Maximize / Return to Zone, and the green button) does with the setting on.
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

    /// What a green-button click that Multisway took over does: it toggles. A window in a whole-screen stack, or one
    /// that fills the screen anyway (maximized by another tool, macOS Zoom or Fill, or before Multisway saw it), is
    /// restored; any other window is maximized. ⌥-click is native full screen.
    enum Click: Equatable, Sendable {
        case maximize
        case restore
        case fullScreen
    }

    static func click(inScreenStack: Bool, fillsScreen: Bool, option: Bool) -> Click {
        if option { return .fullScreen }
        return inScreenStack || fillsScreen ? .restore : .maximize
    }

    /// Where a window that is un-maximized goes, when it isn't going back into a zone: the frame it had just before
    /// Multisway maximized it (`remembered`), else its last normal frame seen (`lastNormal`, `LastNormalFrames`), else
    /// `leaveFrame`. A remembered frame that itself fills the screen, or lies off `usable`'s display, is no use.
    static func returnFrame(remembered: CGRect?, lastNormal: CGRect?, restoreSize: CGSize?, usable: CGRect) -> CGRect {
        for candidate in [remembered, lastNormal].compactMap({ $0 })
        where !fillsScreen(candidate, usable: usable) && candidate.intersects(usable) && candidate.width >= 120 && candidate.height >= 80 {
            return candidate
        }
        return leaveFrame(restoreSize: restoreSize, usable: usable)
    }

    /// A whole-screen member that Multisway placed below the tab bar strip (`placed`, a little shorter than the
    /// screen) and that something else now makes fill the whole usable area: that is another toggle's maximize
    /// (macOS Zoom or Fill from a title-bar double-click, Vorssaint, Supercharge). Those judge "maximized" by the
    /// window filling the visible frame, so a window below the strip looks un-maximized to them, and their click
    /// meant "restore" for a window the user sees maximized. Multisway takes it as that: the window is restored
    /// (back to its zone or previous frame) and leaves the stack. Fitting it back below the strip would loop with
    /// the tool, and leaving it at the full size would put the tab bar over its title bar and green button.
    /// Not a frame Multisway asked for itself (`answered`), and not a member that was already at the full size.
    static func restoresOnFullFrame(_ observed: CGRect, placed: CGRect, usable: CGRect, answered: Bool) -> Bool {
        !answered && covers(observed, usable) && !covers(placed, usable)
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

/// A click on a window's green button that Multisway may take over (Green button maximizes). The event tap only
/// holds a press back when `isCandidate` says it could be one; Accessibility then says what is under the pointer
/// (`Hit`) and `verdict` decides.
enum TitleBarClick {
    /// The top part of a window where its title bar and toolbar are. Unified toolbars are about 52 pt tall.
    static let band: CGFloat = 64
    /// The traffic-light buttons sit within this of the window's left edge.
    static let buttonReach: CGFloat = 100

    struct Modifiers: Equatable, Sendable {
        var option = false
        var command = false
        var control = false
        var shift = false
        var none: Bool { !option && !command && !control && !shift }
    }

    /// Whether a left press at `point` on a window at `frame` (the window server's frame, top-left origin) could be on
    /// its green button: near the top left, with no modifier or ⌥ alone. Cheap: no Accessibility.
    static func isCandidate(at point: CGPoint, frame: CGRect, modifiers: Modifiers) -> Bool {
        guard frame.contains(point) else { return false }
        let down = point.y - frame.minY, across = point.x - frame.minX
        guard down >= 0, down < band, across < buttonReach else { return false }
        return modifiers.none || (modifiers.option && !modifiers.command && !modifiers.control && !modifiers.shift)
    }

    /// Whether a press is so close to where the green button usually is that it is worth a log line when Multisway
    /// doesn't take it over. Wider than the button, narrower than `isCandidate`.
    static func isLikelyGreenButton(at point: CGPoint, frame: CGRect) -> Bool {
        let down = point.y - frame.minY, across = point.x - frame.minX
        return down >= 2 && down <= 42 && across >= 38 && across <= 90
    }

    /// What Accessibility found at the press: the element hit and its window.
    struct Hit: Equatable, Sendable {
        var role: String?
        var subrole: String?
        var windowSubrole: String?
        var windowIsFullScreen = false
        /// The element's AXEnabled (a disabled green button: a window that can't be resized).
        var enabled = true
    }

    enum Verdict: Equatable, Sendable {
        /// Not ours: the press goes to the app as it was.
        case pass
        /// Maximize or restore the window, and keep the click from the app.
        case maximize
        /// ⌥-click on the green button: native full screen.
        case fullScreen
        /// The green button pressed again in a double-click: kept from the app, nothing done (passing it on would take
        /// the window to full screen).
        case swallow
    }

    static let greenButtonSubroles: Set<String> = ["AXFullScreenButton", "AXZoomButton"]

    static func verdict(hit: Hit, clickState: Int64, option: Bool) -> Verdict {
        guard hit.windowSubrole == "AXStandardWindow", let subrole = hit.subrole, greenButtonSubroles.contains(subrole),
              // In full screen the green button takes the window out of it: that stays macOS's.
              hit.enabled, !hit.windowIsFullScreen else { return .pass }
        if clickState > 1 { return .swallow }
        return option ? .fullScreen : .maximize
    }

    /// Why a press that `verdict` passes on wasn't taken over, for the log. Nil when there is nothing to explain: it
    /// was on something else (the close button, a toolbar). `likely`: `isLikelyGreenButton`.
    static func passReason(_ hit: Hit?, likely: Bool) -> String? {
        guard let hit else { return likely ? "the app didn't say what is under the pointer" : nil }
        guard let subrole = hit.subrole, greenButtonSubroles.contains(subrole) else { return nil }
        if hit.windowIsFullScreen { return "the window is in full screen" }
        if !hit.enabled { return "the green button is disabled" }
        return "not a standard window (\(hit.windowSubrole ?? "unknown"))"
    }
}

/// Other apps that can use the green button too. Multisway handles the green button whatever else is running; when
/// the user turns Green button maximizes on while one of these runs, Settings asks first. Found by bundle ID among
/// running apps; their settings are never read or changed.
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

    /// What Settings asks before turning Green button maximizes on while `names` run. Nil with none running.
    static func question(_ names: [String]) -> (title: String, text: String)? {
        guard let last = names.last else { return nil }
        guard names.count > 1 else {
            return ("\(last) is running",
                    "It may also use the green button. If a click does two things, turn that option off in \(last).")
        }
        return (names.dropLast().joined(separator: ", ") + " and \(last) are running",
                "They may also use the green button. If a click does two things, turn that option off in those apps.")
    }
}

/// Keeps Multisway's click tap in front of other apps' taps. macOS hands an event to the taps of a session in the
/// order `CGGetEventTapList` lists them, and a tap put at the head goes before all that were there. So a tool
/// that installs a filtering tap after Multisway sees each click first, and can keep it: the green button then stops
/// working until Multisway's tap is created again. This decides when to do that.
struct EventTapOrder {
    struct Tap: Equatable, Sendable {
        /// macOS's number for it. Multisway has other taps that see the same clicks.
        let id: UInt32
        let pid: Int32
        /// It can keep events from the taps after it, is on, sits at the same point (the session) and sees clicks.
        let canKeepClicks: Bool
    }

    enum Action: Equatable, Sendable {
        /// Already first among the taps that could keep a click.
        case none
        /// Put the tap at the head again; `ahead`: the apps in front of it.
        case move(ahead: [Int32])
        /// Another app keeps putting its tap in front too: Multisway stops answering until `pause` has passed.
        case standDown(ahead: [Int32])
    }

    /// A tap ahead again within `answer` seconds of our move is taken for an answer to it. After `limit` answers in a
    /// row Multisway waits `pause` seconds, so two apps that both insist on being first can't chase each other. An app
    /// that adds taps for reasons of its own, however often in a day, isn't answering and never causes the pause.
    static let answer: Double = 3
    static let limit = 3
    static let pause: Double = 60

    private var lastMove = -Double.infinity
    private var answers = 0
    private var pausedUntil = -Double.infinity

    /// The apps with a tap ahead of `ours` that could keep a click, each once; empty when `ours` isn't listed.
    static func ahead(_ taps: [Tap], of ours: UInt32) -> [Int32] {
        guard let ours = taps.firstIndex(where: { $0.id == ours && $0.canKeepClicks }) else { return [] }
        var seen: Set<Int32> = []
        return taps[..<ours].filter { $0.canKeepClicks && seen.insert($0.pid).inserted }.map(\.pid)
    }

    mutating func decide(_ taps: [Tap], ours: UInt32, at now: Double) -> Action {
        let ahead = Self.ahead(taps, of: ours), own = taps.first { $0.id == ours }?.pid
        guard !ahead.isEmpty, now >= pausedUntil else { return .none }
        // Multisway's own taps (move from anywhere is created again after wake and display changes) don't answer.
        if ahead.contains(where: { $0 != own }) {
            answers = now - lastMove < Self.answer ? answers + 1 : 0
            guard answers < Self.limit else {
                pausedUntil = now + Self.pause
                answers = 0
                return .standDown(ahead: ahead)
            }
            lastMove = now
        }
        return .move(ahead: ahead)
    }
}

/// The last normal frame seen for each window: not maximized, not in full screen, on a display. A window that is
/// un-maximized goes back there (`MaximizedStacks.returnFrame`) when Multisway didn't maximize it itself (another
/// tool did, or it was already maximized when it joined). In memory only, bounded (`limit`, oldest first out), and
/// forgotten when the window closes or its app quits. `Key` is the window's identity, never its title.
struct LastNormalFrames<Key: Hashable> {
    static var limit: Int { 64 }
    private(set) var entries: [Key: (frame: CGRect, at: Double)] = [:]

    /// Whether a frame is worth remembering as normal: not in full screen, at least 120 × 80, mostly on one of
    /// `displays` (usable areas), and not filling that display's usable area.
    static func isNormal(_ frame: CGRect, displays: [CGRect], isFullScreen: Bool) -> Bool {
        guard !isFullScreen, frame.width >= 120, frame.height >= 80 else { return false }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let usable = displays.first(where: { $0.contains(center) }) else { return false }
        return !MaximizedStacks.fillsScreen(frame, usable: usable)
    }

    /// Remembers `frame` for `key` when it is normal. Returns whether it did.
    @discardableResult
    mutating func record(_ frame: CGRect, for key: Key, at time: Double, displays: [CGRect], isFullScreen: Bool) -> Bool {
        guard Self.isNormal(frame, displays: displays, isFullScreen: isFullScreen) else { return false }
        entries[key] = (frame, time)
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.at < $1.value.at })?.key {
            entries[oldest] = nil
        }
        return true
    }

    func frame(for key: Key) -> CGRect? { entries[key]?.frame }

    mutating func forget(_ key: Key) { entries[key] = nil }

    mutating func forget(where shouldForget: (Key) -> Bool) {
        entries = entries.filter { !shouldForget($0.key) }
    }
}

/// Green button maximizes → Animate maximize and restore: the real window grows to the screen, or shrinks back, by
/// Accessibility frame writes over `duration` (the only way to move another app's window without recording the
/// screen), then the usual placement lands it exactly. Every green-button maximize and restore animates, in every app;
/// only Reduce Motion and a change too small to see skip it.
///
/// The animation is driven by time, paced by the display: a write may start once per refresh of the window's screen
/// (`interval`, 120 Hz on a ProMotion display), and each write goes to where the eased curve says the window should
/// be at that moment (`frame(at:)`). A write is synchronous (the app answers when it has laid out), so a fast app gets
/// a write per refresh and a slow one gets fewer, bigger steps, still finishing on time: writes are never queued
/// behind each other, and nothing is written after `duration`. One write that blocks longer than `hungWrite` (a hung
/// app) ends that animation only; the window is placed and the next click tries again.
///
/// Measured with this loop against the test window (TabFixture) on the 120 Hz built-in display, its main thread made to
/// take a set time per size so a step costs what the user's Electron and Chromium apps cost (Notion 31 ms, OpenBot
/// 49 ms, T3 Code 65 ms a step), median of 10 animations each:
///
///     app's write    frames   updates/s   largest gap   animation
///     2.8 ms (light)    23       105          10 ms        223 ms
///     31.9 ms            7        32          34 ms        205 ms
///     49.2 ms            5        23          52 ms        210 ms
///     64.6 ms            4        18          67 ms        205 ms
///
/// (The final placement comes after, one more write.) The earlier fixed 12 steps, and the ban on an app after one slow
/// step, made such apps jump on every click after their first. A single `AXFrame` write would avoid the moment where
/// the position has changed and the size not yet, but `AXFrame` is read-only on macOS 27.2 (not settable, a write
/// fails), so a step stays a position and a size write.
enum FrameAnimation {
    static let duration: Double = 0.22
    /// A single write that takes longer than this ends the animation (the app is hung or very busy).
    static let hungWrite: Double = 0.15
    /// Below this change on every edge there is nothing worth animating.
    static let minimumChange: CGFloat = 40

    static func worthAnimating(from: CGRect, to: CGRect) -> Bool {
        [abs(from.minX - to.minX), abs(from.minY - to.minY), abs(from.maxX - to.maxX), abs(from.maxY - to.maxY)]
            .contains { $0 >= minimumChange }
    }

    /// The time between writes for a screen refreshing `fps` times a second (kept between 30 and 240).
    static func interval(fps: Int) -> Double { 1 / Double(min(max(fps, 30), 240)) }

    /// How far along the eased curve (smoothstep) the window is `elapsed` seconds in: 0 to 1.
    static func progress(_ elapsed: Double) -> CGFloat {
        let t = CGFloat(min(max(elapsed / duration, 0), 1))
        return t * t * (3 - 2 * t)
    }

    /// Where the window should be `elapsed` seconds in, in whole points; `to` from `duration` on.
    static func frame(from: CGRect, to: CGRect, at elapsed: Double) -> CGRect {
        guard elapsed < duration else { return to }
        let t = progress(elapsed)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { (a + (b - a) * t).rounded() }
        return CGRect(x: mix(from.minX, to.minX), y: mix(from.minY, to.minY),
                      width: mix(from.width, to.width), height: mix(from.height, to.height))
    }

    /// Whether another write starts `elapsed` seconds in, when a write takes about `expectedWrite` (the mean so far):
    /// only when it would end within `duration`. The rest is the final placement's, so the animation doesn't run long.
    static func startsWrite(elapsed: Double, expectedWrite: Double) -> Bool {
        elapsed + expectedWrite < duration
    }

    /// When the next write may start: one refresh after the last one started, or now when that has passed already (a
    /// slow write). Never before now, so writes never pile up.
    static func nextWrite(lastStart: Double?, now: Double, interval: Double) -> Double {
        guard let lastStart else { return now }
        return max(now, lastStart + interval)
    }

    enum Order: Equatable, Sendable {
        case positionFirst
        case sizeFirst
    }

    /// Which write goes first for a step from `current` to `next`. A growing window moves first (out toward the
    /// screen's corner) and then grows into the room; a shrinking one shrinks first and then moves. The other way
    /// round, it would reach past the screen's edge for a moment, and macOS pushes such a window back.
    static func order(from current: CGRect, to next: CGRect) -> Order {
        next.width * next.height >= current.width * current.height ? .positionFirst : .sizeFirst
    }
}

extension MaximizedStacks {
    /// Green button maximizes → Restore size when dragged: the size a screen-filling window takes back when it is
    /// dragged by its title bar. The frame from before Multisway maximized it, else its last normal frame (macOS
    /// Zoom, another tool). Nil when neither is known (nothing is guessed: the drag just moves the window).
    static func dragRestoreSize(remembered: CGRect?, lastNormal: CGRect?, usable: CGRect) -> CGSize? {
        [remembered, lastNormal].compactMap { $0 }.first {
            !fillsScreen($0, usable: usable) && $0.width >= 120 && $0.height >= 80
                && $0.width <= usable.width && $0.height <= usable.height
        }?.size
    }
}
