import AppKit
@preconcurrency import ApplicationServices
import os
import OSLog

extension WindowDisplay {
    @MainActor
    static func appKitFrame(_ frame: CGRect) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
    }

    /// The displays as every part of Multisway uses them. While the Dock shows only because the pointer is on
    /// it (see `DockReveal`), this keeps the usable area from before, so nothing is sized for that Dock.
    @MainActor
    static var connected: [Self] {
        let live = live
        #if DEBUG
        if debugNoHold { return live }
        #endif
        guard let dockHold, DockReveal.holds(dockHold.hold, settled: dockHold.settled, live: live) else { return live }
        return dockHold.settled
    }

    /// The displays as macOS reports them now, Dock included.
    @MainActor
    static var live: [Self] {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return [] }
        func accessibilityFrame(_ frame: CGRect) -> CGRect {
            CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
        return screens.compactMap { screen in
            guard let id = id(for: screen) else { return nil }
            var usable = accessibilityFrame(screen.visibleFrame)
            #if DEBUG
            // Debug runner ("dock:" step): the Dock shown (a bottom inset) or hidden (none) on the main display.
            if let inset = debugDockInset, screen == screens.first {
                usable.size.height = accessibilityFrame(screen.frame).maxY - inset - usable.minY
            }
            #endif
            return Self(id: id, bounds: accessibilityFrame(screen.frame), usableBounds: usable)
        }
    }

    /// The Dock that showed under the pointer, and the displays Multisway keeps using meanwhile.
    @MainActor static var dockHold: (settled: [Self], hold: DockReveal.Hold)?

    /// The pointer, in the same coordinates as the displays (top-left origin).
    @MainActor
    static var pointer: CGPoint {
        #if DEBUG
        if let debugPointer { return debugPointer }
        #endif
        let location = NSEvent.mouseLocation
        return CGPoint(x: location.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - location.y)
    }

    #if DEBUG
    /// Debug runner only: the Dock's inset at the bottom of the main display (0: hidden), and the pointer.
    @MainActor static var debugDockInset: CGFloat?
    @MainActor static var debugPointer: CGPoint?
    /// Debug runner ("dockhold:off"): a Dock under the pointer is still not acted on, but every path reads the live
    /// usable area, to show what the hold prevents.
    @MainActor static var debugNoHold = false
    #endif

    /// The stable identifier Multisway stores per display (the display's UUID).
    @MainActor
    static func id(for screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return nil }
        let displayID = number.uint32Value
        return CGDisplayCreateUUIDFromDisplayID(displayID).map {
            CFUUIDCreateString(nil, $0.takeRetainedValue()) as String
        } ?? "display-\(displayID)"
    }

    /// The user-visible name of a connected display, matched by identifier, not by list position.
    @MainActor
    static func name(of id: String) -> String {
        NSScreen.screens.first { self.id(for: $0) == id }?.localizedName ?? "Display"
    }
}

/// A window's identity for `LastNormalFrames`: its process and Accessibility element (compared with `CFEqual`),
/// never its title.
struct WindowKey: AppWindow, @unchecked Sendable {
    let pid: pid_t
    let element: AXUIElement

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.pid == rhs.pid && CFEqual(lhs.element, rhs.element) }
    func hash(into hasher: inout Hasher) {
        hasher.combine(pid)
        hasher.combine(CFHash(element))
    }
}

struct StackChoice: Identifiable, Equatable, Sendable {
    let id: WindowID
    let title: String
    let appName: String
    let pid: pid_t
}

/// What the menu shows of the window its commands are for.
struct MenuWindow: Equatable, Sendable {
    /// The display it is on. Nil while its app hasn't said.
    var display: String?
    /// It shares its zone with other windows.
    var isStacked = false
}

struct StackSnapshot: Equatable, Sendable {
    let zone: ZoneID
    let frame: CGRect
    let title: String
    let dockEdges: Set<ZoneSide>
    let choices: [StackChoice]
    let memberIDs: Set<WindowID>
    let snapRevision: UUID?
    let selected: WindowID?
    /// The window the tabs sit just above (`StackCover.tabAnchor`): the selected window while it is in its
    /// zone, otherwise the front-most member that is.
    var anchor: StackCover.TabAnchor? = nil
}

extension StackSnapshot {
    /// The same stack with another window selected.
    func selecting(_ id: WindowID?) -> StackSnapshot {
        StackSnapshot(zone: zone, frame: frame, title: title, dockEdges: dockEdges, choices: choices,
                      memberIDs: memberIDs, snapRevision: snapRevision, selected: id, anchor: nil)
    }
}

enum WindowCommand: Sendable {
    case snapSlot(Int)
    case cycle(StackDirection)
    case move(MoveDirection)
    case maximize
    case restore
    /// Snap the focused window into an existing zone (or span), joining its stack.
    case sendTo(ZoneID)
    case layout
}

// The serial queue owns the AX handles, menu snapshot and stack state. AX observer sources
// run on the main run loop, and their callbacks hand work back to the queue.
//
// The implementation is split by responsibility into `WindowController+*.swift` extensions.
// Members are module-internal so those files can share them; treat everything below the
// public entry points as queue-confined: only touch it from `queue`.
final class WindowController: @unchecked Sendable {
    /// (macOS allows an element to be used on any thread.)
    struct Window: @unchecked Sendable {
        let pid: pid_t
        let element: AXUIElement

        func matches(_ other: Self) -> Bool {
            pid == other.pid && CFEqual(element, other.element)
        }
    }

    struct DragTarget {
        let token: UUID
        let revision: Int
        let window: Window
        let gesture: TitleBarDrag
        let member: WindowStacks.Member?
        let windowNumber: CGWindowID?
        let motionRevision: Int
    }

    struct NativeDragTarget {
        let token: UUID
        let revision: Int
        let motionRevision: Int
        let number: CGWindowID
        let pid: pid_t
        let gesture: TitleBarDrag
        /// Where the button came up. Nil while it is down, and for a drag that was cancelled.
        var released: CGPoint?
    }

    enum NativeDrag {
        case titleBar, sharedEdge
    }

    struct EdgeResize {
        let token: UUID
        let revision: Int
        let motionRevision: Int
        /// Where the edge was pressed.
        let start: CGPoint
        var id: WindowID
        let zone: ZoneID
        let edge: WindowLayout.SharedEdge
        let original: CGRect
        let number: CGWindowID
        let layoutID: String
        /// False while it is only likely that `id` is the window grabbed: several of its app lay at that frame.
        var isCertain: Bool
        var questions = 0
        var lastAttempt: CGRect?
        var hasResized = false
    }

    enum FrameRead {
        case frame(CGRect)
        case closed
        case parked
        case unavailable
    }

    let log = Logger(subsystem: "com.multisway.app", category: "WindowControl")
    let queue = DispatchQueue(label: "com.multisway.windows", qos: .userInitiated)
    let dockQueue = DispatchQueue(label: "com.multisway.dock-badges", qos: .utility)
    var stacks = WindowStacks()
    var windows: [WindowID: Window] = [:]
    var observers: [pid_t: AXObserver] = [:]
    var dirtyWindows: Set<WindowID> = []
    var reconcileScheduled = false
    var lastLinkedResize = -Double.infinity
    var menuTarget: (token: UUID, window: Window?)?
    var dragTarget: DragTarget?
    var nativeDrag: NativeDragTarget?
    /// The title-bar press whose mouse button has gone up (its token), while what it did is still being
    /// worked out: from the release on it no longer holds anything back.
    var nativeDragReleased: UUID?
    var edgeResize: EdgeResize?
    /// The newest press with the hold keys, until nobody wants its window any more (`findHeldWindow`).
    var heldPress: UUID?
    var focusGeneration = 0
    struct DisplayState {
        var revision = 0
        var inputRevision = 0
        var ready = true
    }

    let displayState = OSAllocatedUnfairLock(initialState: DisplayState())
    var commandDisplayRevision = 0
    var settledDisplays: [WindowDisplay] = []
    var settledLayouts: DisplayLayouts?
    var recoveryGeneration = 0
    var sessionSettlingUntil = 0.0
    var pendingRecovery: Set<WindowID> = []
    var adoptionScans: [pid_t: TimeInterval] = [:]
    var sizeLimits: [WindowID: SizeLimit] = [:]
    /// Windows the user just dragged (title bar, move keys): only these can leave a stack by moving.
    var movedByUser: Set<WindowID> = []
    /// When each member last kept a size of its own, and what its zone had for it then: a window that stays off its frame
    /// (an app with a minimum taller than the zone) is asked for the same again only after `refitCooldown`.
    var lastRefit: [WindowID: (time: TimeInterval, room: CGRect)] = [:]
    /// A zone frame a window didn't take after `placeConfirmed`'s wait, and the frame it kept: it isn't
    /// asked again (by a refit, or before it is chosen) until one of the two changes.
    var refusals: [WindowID: (target: CGRect, kept: CGRect)] = [:]
    /// The result of the last size write, for the log line of a refused fit.
    var lastSizeWrite: AXError = .success
    /// When a window was last fitted again because it reached past the usable area (an app that reverts
    /// its size does that again and again): at most `overflowRetries` times in `refitCooldown`.
    var overflowRefits: [WindowID: [TimeInterval]] = [:]
    /// A reflow stopped part way, for a newer display change or a newer layout: some members took their new frames
    /// and others didn't, and `settledDisplays` may still hold the displays before. The next one places every window
    /// instead of only those whose display changed.
    var reflowInterrupted = false
    /// Where a window was before Multisway first moved it, for Restore.
    var restoreFrames: [WindowID: CGRect] = [:]
    /// Unsnapped windows that were maximized, with the frame to return to (most recent last).
    var maximizeReturns: [(window: Window, frame: CGRect)] = []
    /// Windows Multisway maximized that don't fill the screen exactly, because their apps size in steps (a terminal's rows): the
    /// frame each one got, and the usable area that was for.
    var nearlyFull: [WindowKey: (frame: CGRect, usable: CGRect)] = [:]
    /// Members of a whole-screen stack that were maximized out of a zone, with that zone: ⌃⌥↩ takes them back
    /// there, and un-maximizing one back onto its zone rejoins that zone's stack.
    var zoneReturns: [WindowID: ZoneID] = [:]
    /// The app in front, watched for windows that get maximized (Stack maximized windows), even when it has no
    /// stacked window: its observer stays while it is in front.
    var watchedApp: pid_t?
    /// Windows not in a stack that moved or resized, to look at once they settle (an animated maximize).
    var maximizeCandidates: [AXUIElement] = []
    var maximizeCheckScheduled = false
    /// When a window that isn't in a stack last moved or resized (`considerMaximized`).
    var maximizeEventAt = 0.0
    /// The last normal (not maximized, not full screen) frame seen for each window Multisway observes, while
    /// `maximizedFeaturesOn`: where an un-maximized window goes when Multisway didn't maximize it itself.
    var lastNormal = LastNormalFrames<WindowKey>()
    /// The window whose next move is animated (Animate maximize and restore), and the input it belongs to.
    var animation: (window: Window, revision: Int, fps: Int)?
    /// Title-bar drags whose window already took back its size as it started to move (Restore size when dragged).
    var restoredDrags: Set<UUID> = []
    /// Windows the user dragged out of a zone (most recent last), with that zone and when: a merge that takes
    /// in that zone brings one still lying inside the merged zone back into its stack (`StackFrames.rejoinsMerge`).
    var draggedOut: [(window: Window, zone: ZoneID, at: TimeInterval)] = []
    /// Each stack's selected window, sent as soon as it changes so the tabs' highlight moves at once,
    /// before the slower refresh that reads window titles. Set once at launch.
    var selectionsChanged: (@MainActor @Sendable ([ZoneID: WindowID]) -> Void)?
    /// Another window of the app in front took focus (a click or tap on it, the app's Window menu): its pid.
    /// Only for apps Multisway watches. Set once at launch.
    var focusChanged: (@MainActor @Sendable (pid_t) -> Void)?
    /// Zones whose selection just changed by a switch or a focus report, and until when (uptime). The window
    /// order on screen can still show the window from before in front, so the visibility check doesn't move the
    /// selection back to it. An entry goes as soon as the screen shows the selection in front (the same
    /// evidence the check reads), or when its time is up: then what is on screen wins.
    var settling: [ZoneID: TimeInterval] = [:]
    static let settleLimit: TimeInterval = 1.0
    /// Multisway's own switch, under way or just confirmed (`FocusIntent`): the app's focus on another of its
    /// windows meanwhile is not the user choosing that window.
    var switchIntent: FocusIntent?
    /// Switches whose window came to the front while another one kept the focus, by zone (`markedInsteadOf`).
    var unconfirmedSwitches: [ZoneID: UnconfirmedSwitch] = [:]
    /// A stacked window that got the focus while its app came forward for another of its windows, waiting to
    /// see whether that focus lasts (`considerSiblingFocus`).
    var pendingSiblingFocus: (id: WindowID, token: UUID)?
    /// Keeping stacks covered (`keepStacksCovered`): the latest request, and for a moment after an app
    /// became active, which app and focused window, so the visibility check doesn't select that app's
    /// other windows that came forward with it.
    var coverGeneration = 0
    var coverGuard: (pid: pid_t, focused: WindowID?, until: TimeInterval)?
    /// The visibility check's latest selection change per stack, so a cover pass can undo one that only
    /// followed a window coming forward with its app.
    var exposureAdoptions: [ZoneID: StackCover.Adoption] = [:]
    /// Pill or Tab bar. In Tab bar style a zone with two or more windows keeps a strip along its top
    /// and its windows sit below it (`StackFrames`). Changed only through `setStackStyle`.
    var stackStyle = StackStylePreference.current
    /// Member count per zone at the last `notifyStackChanged`, to notice a zone going 1 ↔ 2 windows.
    var stackCounts: [ZoneID: Int] = [:]
    /// The zones whose windows are to be fitted to them, when that is, and for which state of the displays (`scheduleRefit`).
    var refits: [ZoneID: (due: DispatchTime, revision: Int)] = [:]
    /// Saved stacks whose windows weren't open yet at launch, looked for until `pendingSavedUntil`.
    var pendingSaved: [SavedStack] = []
    var pendingSavedUntil = 0.0
    /// False until the saved stacks have been restored (or there were none), so an empty start
    /// never overwrites them.
    var stackMemoryReady = false
    var stackSaveScheduled = false
    /// Writes the saved stacks. Set once at launch; nil turns saving off (the Debug renderer).
    var saveStackData: (@Sendable (Data) -> Void)?
    /// The screen is locked or the screen saver is running. While it is, a window that reads as closed is
    /// not removed from its stack (windows can read as invalid then), and recovery waits for the unlock.
    var screenLocked = false
    /// A resize from anywhere in progress (hold keys + right-button drag).
    var pointerResize: PointerResizeTarget?
    /// What has to wait for an app, each app's on a queue of its own.
    let appWork = AppWork<WindowKey> { window in
        let began = ProcessInfo.processInfo.systemUptime, patience = 0.25
        return switch WindowController.frame(of: window.element, timeout: Float(patience)) {
        case .frame(let frame): .frame(frame)
        // Waited for in vain: its app is busy.
        case .unavailable where ProcessInfo.processInfo.systemUptime - began >= patience * 0.9: .none
        case .unavailable, .closed, .parked: .gone
        }
    }
    /// The frame each window was to get last through that (`resize`, `send`), as long as nobody else has moved it or looked where it is since.
    var askedFrames: [WindowKey: CGRect] = [:]
    /// The titles the tabs showed last, for windows whose app is at work and would keep everyone waiting for an answer.
    var titles: [WindowID: String] = [:]
    /// When Multisway last moved or resized each window, and the sizes it asked for lately: a smaller frame soon
    /// after, or at one of those sizes, is the window's answer, not something else making it smaller. Noted by the queue that moves
    /// or resizes the window, right before its app gets to know (`sendSize`).
    let ownWrites = OSAllocatedUnfairLock(initialState: [WindowKey: AskedSizes]())
    /// Members seen clearly smaller than their zone, at which size and since when (`staysSmall`).
    var shrunk: [WindowID: (size: CGSize, since: TimeInterval)] = [:]
    /// Windows that weren't at their new frame right after they were asked for it (`follow`).
    var following: [WindowKey: FollowedWindow] = [:] { didSet { noteLayoutPace() } }
    /// The apps whose windows were moved lately: whether they would glide, and don't for now (`stopGliding`).
    let gliding = OSAllocatedUnfairLock(initialState: GlidingApps())
    /// Stacked windows that are minimized, whose app is hidden, or that closed: while they also wait to be
    /// placed again (`pendingRecovery`), they show no tab and leave no room for the strip (`shownMembers`).
    /// A window that is only slow, or reads as closed while the screen is locked, is not in here.
    var unshown: Set<WindowID> = []
    /// Members a divider drag left for later: hidden ones, and shown ones that hadn't grown yet. The next
    /// refit (when the drag ends) fits them wherever they are, not only when they are still in their zone.
    var dragCatchUp: Set<WindowID> = []
    /// The window in front of each zone during a divider drag, watched for a size it won't go below, and the smallest sizes that has shown.
    var dragWatches: [WindowID: DragSizeWatch] = [:]
    var dragMinimums: [WindowID: CGSize] = [:]
    /// For the log: how the drag of a line goes, and how the layout chosen last does.
    var dragPace = DragPace()
    var layoutPace: LayoutPace?
    /// The windows in front during the last divider drag, checked once when it ends; and that divider.
    var dragFront: Set<WindowID> = []
    /// Windows the user has given another size since the last divider drag: after which step of it, and the room they had in their zone.
    /// What is still to be fitted after that drag is behind them.
    var sizedSinceDrag: [WindowID: (step: TimeInterval, room: CGRect)] = [:]
    /// Each one's watch as the drag left it: the check when the drag ends goes on from what the drag saw (a
    /// window that already held long enough is at its minimum at once), while `dragWatches` start over.
    var releaseWatches: [WindowID: DragSizeWatch] = [:]
    /// When the last drag ended (for the log), and how many steps had been asked for by then.
    var releasedAt: TimeInterval = 0
    var releasedSteps = 0
    var lastDividerDrag: (display: String, divider: String)?
    /// Counts divider drag steps as they are asked for, before they reach `queue`: the fitting after a drag
    /// (`refitStacks`) stops waiting for a slow window as soon as this changes, so a new drag never waits behind it.
    let dragStepRequests = OSAllocatedUnfairLock(initialState: 0)
    /// Counts layouts as they are chosen, before they reach `queue`: only the newest one places windows (`reflow`).
    let layoutRequests = OSAllocatedUnfairLock(initialState: 0)
    struct LayoutRequest {
        let number: Int
        /// When the user chose it, for the log.
        let time: TimeInterval
    }
    /// Called when the divider is moved back after a drag so a window fits: the app takes the layout and saves it.
    var dividerSettled: (@MainActor @Sendable (DisplayLayouts, DisplayLayouts, String, WindowLayout) -> Void)?
    /// How many times the fit after a drag has waited for a slow window.
    var dragFitRetries: [WindowID: Int] = [:]
    /// When the line was last held by each window's known limit, so that is logged once per drag.
    var limitHoldLogged: [WindowID: TimeInterval] = [:]
    let status: @MainActor @Sendable (String?) -> Void

    let linkedLayoutChanged: @MainActor @Sendable (DisplayLayouts, DisplayLayouts, String, WindowLayout) -> Void
    let seamsChanged: @MainActor @Sendable ([ZoneResizeSeam]) -> Void
    let stackChanged: @MainActor @Sendable () -> Void
    let displayChanged: @MainActor @Sendable () -> Void

    init(stackChanged: @escaping @MainActor @Sendable () -> Void = {},
         displayChanged: @escaping @MainActor @Sendable () -> Void = {},
         status: @escaping @MainActor @Sendable (String?) -> Void,
         seamsChanged: @escaping @MainActor @Sendable ([ZoneResizeSeam]) -> Void = { _ in },
         linkedLayoutChanged: @escaping @MainActor @Sendable (DisplayLayouts, DisplayLayouts, String, WindowLayout) -> Void = { _, _, _, _ in }) {
        self.linkedLayoutChanged = linkedLayoutChanged
        self.seamsChanged = seamsChanged
        self.stackChanged = stackChanged
        self.displayChanged = displayChanged
        self.status = status
    }

    /// Debug builds print what stack membership does (lock and wake tests); Release prints nothing.
    func trace(_ text: @autoclosure () -> String) {
        #if DEBUG
        print(String(format: "TRACE %.2f ", ProcessInfo.processInfo.systemUptime) + text()); fflush(stdout)
        #endif
    }

    func notifyStackChanged() {
        scheduleRefitForCountChanges()
        scheduleStackSave()
        let seams = resizeSeams()
        let selections = currentSelections()
        let publishSelections = selectionsChanged
        DispatchQueue.main.async {
            publishSelections?(selections)
            self.seamsChanged(seams)
            self.stackChanged()
        }
    }

    func currentSelections() -> [ZoneID: WindowID] {
        var selections: [ZoneID: WindowID] = [:]
        for zone in stacks.occupiedZones {
            if let id = stacks.selectedWindow(in: zone) { selections[zone] = id }
        }
        return selections
    }

    /// Sends the selections alone, without a full refresh.
    func publishSelections() {
        let selections = currentSelections()
        guard let publish = selectionsChanged else { return }
        DispatchQueue.main.async { publish(selections) }
    }

    /// Makes `window` its stack's selection, when it is a stacked window in its zone. Used when focus
    /// moves by any route: ⌘-Tab, the Dock, a click, or Multisway's own switching.
    ///
    /// Not while its app is only passing over it: as an app comes forward for one of its windows (a switch
    /// by Multisway, or a click on that window), it often focuses the window it used last for a moment
    /// (`FocusIntent`). During Multisway's own switch that is ignored, and the switch decides when it ends;
    /// after a click or a switch just confirmed, the window is selected only if the focus stays on it
    /// (`considerSiblingFocus`). `settled`: that has been waited for, or doesn't apply.
    @discardableResult
    func selectFocusedWindow(_ window: Window, source: String, settled: Bool = false) -> Bool {
        guard let id = id(for: window), let zone = stacks.zone(of: id), stacks.member(id)?.isResized == false else { return false }
        guard stacks.selectedWindow(in: zone) != id else { stacks.use(id); return false }
        let now = ProcessInfo.processInfo.systemUptime
        if !settled, let intent = focusIntent(for: window.pid, at: now) {
            switch intent.verdict(pid: window.pid, window: id, frame: stacks.member(id)?.frame, at: now) {
            case .follow:
                break
            case .ignore:
                log.notice("Focus: pid \(window.pid, privacy: .public)'s window in \(zone.keys.joined(separator: "+").prefix(8), privacy: .public) has the focus for a moment while Multisway switches to another of its windows (\(source, privacy: .public)); its stack keeps its selection")
                return false
            case .settle:
                considerSiblingFocus(window, id: id, in: zone, source: source,
                                     after: intent.source == .click ? "a click on another of its windows" : "a switch to another of its windows")
                return false
            }
        }
        log.notice("Focus: pid \(window.pid, privacy: .public)'s window is now the selection in \(zone.keys.joined(separator: "+").prefix(8), privacy: .public) (\(source, privacy: .public))")
        stacks.select(id, in: zone)
        // Its app raises it in a moment; until the screen shows it in front, the visibility check waits.
        settle(zone)
        return true
    }

    /// `zone`'s selection just changed: the visibility check leaves it alone until the screen shows it in front,
    /// for `settleLimit` at most. If the screen never does, one look right after that lets what is on screen
    /// win, without waiting for the next event.
    func settle(_ zone: ZoneID) {
        settling[zone] = ProcessInfo.processInfo.systemUptime + Self.settleLimit
        queue.asyncAfter(deadline: .now() + .milliseconds(Int(Self.settleLimit * 1000) + 60)) {
            guard let until = self.settling[zone], until <= ProcessInfo.processInfo.systemUptime, self.displaysAreReady,
                  let layout = self.settledLayouts else { return }
            _ = self.onScreenStackZones(layout: layout, displays: self.settledDisplays)
        }
    }

    /// The window the user is on the way to in app `pid`, if any: Multisway's own switch while it counts, or
    /// else a click on one of the app's windows within the last second (`ClickRecorder`).
    func focusIntent(for pid: pid_t, at now: TimeInterval) -> FocusIntent? {
        // Only a click on one of the app's own windows counts (`ClickRecorder.Click.window`).
        let click = ClickRecorder.last.flatMap { click -> (time: TimeInterval, frame: CGRect)? in
            guard click.time >= now - FocusIntent.clickLimit, let window = click.window, window.pid == pid else { return nil }
            return (click.time, window.frame)
        }
        if let own = switchIntent, own.pid == pid, own.isLive(at: now) {
            // The user clicked one of the app's windows after the switch began: they have moved on from it.
            guard let click, own.isSuperseded(byClickAt: click.time) else { return own }
            switchIntent = nil
        }
        guard let click else { return nil }
        // The clicked window, when it is the only stacked window of the app at that frame.
        let clicked = windows.filter { $0.value.pid == pid }.compactMap { stacks.member($0.key) }
            .filter { !$0.isResized && $0.frame.matchesWindowFrame(click.frame, tolerance: 4) }
        return FocusIntent(pid: pid, window: clicked.count == 1 ? clicked[0].id : nil, frame: click.frame, source: .click, at: click.time)
    }

    /// A stacked window that isn't its stack's selection got the focus just after its app came forward for
    /// another of its windows (`reason`). It becomes the selection only when, `FocusIntent.settle` later, its
    /// app is still in front with its focus on it and nothing newer was asked of Multisway: then it is the
    /// window in use. Otherwise the app was passing over it, and its stack keeps its selection (a cover pass
    /// puts that window back on top if this one came forward). Nothing is taken from the app: the focus is
    /// left wherever the app put it. Every decision is logged.
    func considerSiblingFocus(_ window: Window, id: WindowID, in zone: ZoneID, source: String, after reason: String) {
        guard pendingSiblingFocus?.id != id else { return }
        let token = UUID()
        pendingSiblingFocus = (id, token)
        let generation = focusGeneration
        let place = String(zone.keys.joined(separator: "+").prefix(8))
        queue.asyncAfter(deadline: .now() + .milliseconds(Int(FocusIntent.settle * 1000))) {
            guard self.pendingSiblingFocus?.token == token else { return }
            self.pendingSiblingFocus = nil
            let pid = window.pid
            @Sendable func decide(_ outcome: String) {
                self.log.notice("Focus: pid \(pid, privacy: .public)'s window in \(place, privacy: .public) got the focus after \(reason, privacy: .public) (\(source, privacy: .public)): \(outcome, privacy: .public)")
            }
            guard self.stacks.zone(of: id) == zone, self.stacks.selectedWindow(in: zone) != id,
                  self.stacks.member(id)?.isResized == false else { return }
            guard generation == self.focusGeneration else { decide("its stack keeps its selection, newer input"); return }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let focused = self.focusedWindow(pid: pid), focused.matches(window) else {
                decide("only for a moment; its stack keeps its selection")
                return
            }
            decide("the focus stayed on it; it is now the selection")
            self.stacks.select(id, in: zone)
            self.settle(zone)
            // A cover pass may have put the window selected before back over it meanwhile.
            _ = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
            self.notifyStackChanged()
        }
    }

    /// After an app is activated (⌘-Tab, the Dock, a click), selects its focused window in its stack.
    func followFocus(pid: pid_t?) {
        queue.async {
            if let pid, pid == self.switchIntent?.pid { self.switchIntent?.appCameForward() }
            guard let pid, self.displaysAreReady, self.windows.values.contains(where: { $0.pid == pid }),
                  self.permissionAvailable() else { return }
            guard let focused = self.focusedWindow(pid: pid),
                  self.selectFocusedWindow(focused, source: "app came forward") else { return }
            self.publishSelections()
        }
    }

    func resizeSeams() -> [ZoneResizeSeam] {
        guard displaysAreReady, let settledLayouts else { return [] }
        return settledDisplays.flatMap { display -> [ZoneResizeSeam] in
            let layout = settledLayouts.layout(for: display.id)
            // Each stack that has a window in place: one zone, or the zones a window spans.
            let groups = stacks.occupiedZones.filter { $0.display == display.id && !$0.isScreen }.compactMap { zone -> [String]? in
                guard let region = layout.region(zone, in: display.usableBounds) else { return nil }
                // In its zone is enough: a window at its app's minimum width (wider than the zone) or a few
                // points off the corner still meets its neighbour at the seam. Requiring the exact frame left
                // a stack without grips once one window couldn't follow a divider.
                return stacks.members(in: zone).contains {
                    !$0.isResized && !pendingRecovery.contains($0.id) && StackFrames.isInZone($0.frame, zone: region.frame)
                } ? zone.keys : nil
            }
            return layout.resizeSeams(on: display, groups: groups)
        }
    }

    /// Finds the two snapped windows that meet at `seam`. `first` and `second` list the windows under a
    /// point on either side of it, front to back. The boundary can be grabbed when at least one of the
    /// two snapped windows is the front-most window at its point; a window that only covers the other
    /// side (while lying behind the first) does not hide the edge.
    func confirmResizeSeam(_ seam: ZoneResizeSeam, first: [CGWindowID], second: [CGWindowID],
                           completion: @escaping @MainActor @Sendable ((CGWindowID, CGWindowID)?) -> Void) {
        queue.async {
            // A window on one side of the seam: a member of a stack in that zone, or of a stack spanning
            // it and other zones, sitting where that stack's windows go.
            func matches(_ number: CGWindowID, zone: WindowLayout.Zone) -> Bool {
                guard let info = self.windowServerInfo(number),
                      let display = self.settledDisplays.first(where: { $0.id == seam.display }),
                      let layout = self.settledLayouts?.layout(for: seam.display) else { return false }
                return self.stacks.occupiedZones.contains { key in
                    guard key.display == seam.display, key.keys.joined(separator: "+") == zone.id,
                          let region = layout.region(key, in: display.usableBounds),
                          StackFrames.isInZone(info.frame, zone: region.frame) else { return false }
                    return self.stacks.members(in: key).contains {
                        !$0.isResized && !self.pendingRecovery.contains($0.id)
                            && self.windows[$0.id]?.pid == info.pid && $0.frame.matchesWindowFrame(info.frame, tolerance: 4)
                    }
                }
            }
            func member(of candidates: [CGWindowID], zone: WindowLayout.Zone) -> (number: CGWindowID, front: Bool)? {
                for (index, number) in candidates.enumerated() where matches(number, zone: zone) {
                    return (number, index == 0)
                }
                return nil
            }
            var pair: (CGWindowID, CGWindowID)?
            if self.displaysAreReady, self.permissionAvailable(),
               let a = member(of: first, zone: seam.first), let b = member(of: second, zone: seam.second),
               a.front || b.front, a.number != b.number {
                pair = (a.number, b.number)
            }
            let result = pair
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Reads the stacks for the tab bars. Right after a layout was chosen the windows in front aren't where their stacks have them, and a stack that
    /// isn't found on the screen would lose its tab bar for a moment.
    private func readStacks(_ read: @escaping @Sendable () -> Void) {
        queue.async {
            if self.frontsAreUnderWay { self.queue.asyncAfter(deadline: .now() + 0.02) { self.readStacks(read) } } else { read() }
        }
    }

    func activeStack(pid: pid_t?, layout: DisplayLayouts, displays: [WindowDisplay],
                     completion: @escaping @MainActor @Sendable (StackSnapshot?) -> Void) {
        readStacks {
            var snapshot: StackSnapshot?
            if self.displaysAreReady, let pid, self.windows.values.contains(where: { $0.pid == pid }),
               self.permissionAvailable(),
               // The window Multisway is switching to counts before whatever the app focuses on the way.
               let id = self.switchIntent?.switchTarget(pid: pid, at: ProcessInfo.processInfo.systemUptime)
                   .flatMap({ self.stacks.zone(of: $0) != nil ? $0 : nil })
                   ?? self.focusedMember(pid: pid),
               let zone = self.stacks.zone(of: id) {
                snapshot = self.stackSnapshot(in: zone, focusedID: self.markedInsteadOf(id, in: zone) ?? id,
                                              layout: layout, displays: displays)
                if snapshot?.choices.contains(where: { $0.id == id }) != true { snapshot = nil }
                snapshot?.anchor = self.tabAnchors()[zone]
            }
            let result = snapshot
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// - Parameter onScreenOnly: leave out stacks none of whose windows is on screen.
    func visibleStacks(layout: DisplayLayouts, displays: [WindowDisplay], onScreenOnly: Bool = false,
                       completion: @escaping @MainActor @Sendable ([StackSnapshot]) -> Void) {
        readStacks {
            var snapshots: [StackSnapshot] = []
            if self.displaysAreReady, self.permissionAvailable() {
                let shown = onScreenOnly ? self.onScreenStackZones(layout: layout, displays: displays) : nil
                let anchors = self.tabAnchors()
                snapshots = self.stacks.occupiedZones.compactMap { zone in
                    if let shown, !shown.contains(zone) { return nil }
                    var snapshot = self.stackSnapshot(in: zone, focusedID: nil, layout: layout, displays: displays)
                    snapshot?.anchor = anchors[zone]
                    return snapshot
                }
            }
            let result = snapshots
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// The zones whose stack has a window on screen (on this Space, not minimized or hidden). Reads only
    /// the window list (no Accessibility calls).
    func stacksOnScreen(completion: @escaping @MainActor @Sendable (Set<ZoneID>) -> Void) {
        readStacks {
            var zones: Set<ZoneID> = []
            if self.displaysAreReady, let layout = self.settledLayouts {
                zones = self.onScreenStackZones(layout: layout, displays: self.settledDisplays)
            }
            let result = zones
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Each stack's tabs show while one of its windows is on screen. They are not hidden when another
    /// window lies over them: the panel sits just above the stack's selected window (`anchor`), so a
    /// window in front of that window covers the tabs too. The stack's front window (the front-most
    /// member on screen) is also the one its tabs mark, however it got there.
    func onScreenStackZones(layout: DisplayLayouts, displays: [WindowDisplay]) -> Set<ZoneID> {
        let own = ProcessInfo.processInfo.processIdentifier
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { $0.layer == 0 && $0.pid != own }
        var shown: Set<ZoneID> = []
        var selectionMoved = false
        defer { if selectionMoved { publishSelections() } }
        let now = ProcessInfo.processInfo.systemUptime
        settling = settling.filter { $0.value > now }
        for zone in stacks.occupiedZones {
            let members = stacks.members(in: zone).filter { !$0.isResized && !pendingRecovery.contains($0.id) }
            guard members.count >= 2, displays.contains(where: { $0.id == zone.display }) else { continue }
            func isMember(_ window: (pid: pid_t, frame: CGRect, layer: Int)) -> [WindowStacks.Member] {
                members.filter { self.windows[$0.id]?.pid == window.pid && $0.frame.matchesWindowFrame(window.frame, tolerance: 4) }
            }
            guard let front = onScreen.first(where: { !isMember($0).isEmpty }) else { continue }
            shown.insert(zone)
            // Two windows of one app at the same frame can't be told apart here.
            let matching = isMember(front)
            // The screen shows the selection in front: whatever changed it has landed.
            if matching.contains(where: { $0.id == stacks.selectedWindow(in: zone) }) { settling[zone] = nil }
            let comingForward = coverGuard.map { guardian in
                now < guardian.until && windows[matching.first?.id ?? WindowID()]?.pid == guardian.pid
                    && matching.first?.id != guardian.focused
            } ?? false
            // The selection isn't at its place yet, so it isn't recognized here. It is in front all the same. When it isn't seen at all
            // and the one in front is of the same app, that may be the selection itself.
            let selected = stacks.selectedWindow(in: zone)
            let isMoving = selected.flatMap { windows[$0] }.map { window in
                following[key(window)] != nil || window.pid == front.pid && members.contains { $0.id == selected }
                    && !onScreen.contains { isMember($0).contains { $0.id == selected } }
            } ?? false
            // Neither takes the mark from the selection. Once that one has left the stack, what one sees is marked.
            if matching.count == 1, selected != matching[0].id, selected == nil || !comingForward && !isMoving,
               settling[zone] == nil, dragTarget == nil, nativeDrag == nil {
                log.notice("Exposure: the front window of \(zone.keys.joined(separator: "+"), privacy: .public) is pid \(front.pid, privacy: .public)'s; marking it selected")
                if let previous = stacks.selectedWindow(in: zone) {
                    exposureAdoptions[zone] = StackCover.Adoption(previous: previous, adopted: matching[0].id, pid: front.pid,
                                                                  at: ProcessInfo.processInfo.systemUptime)
                }
                stacks.mark(matching[0].id, in: zone)
                selectionMoved = true
            }
        }
        return shown
    }

    /// For each stack, the window its tabs are ordered just above (`StackCover.tabAnchor`). Reads only the
    /// window list.
    func tabAnchors(completion: @escaping @MainActor @Sendable ([ZoneID: StackCover.TabAnchor]) -> Void) {
        readStacks {
            let anchors = self.tabAnchors()
            DispatchQueue.main.async { completion(anchors) }
        }
    }

    func tabAnchors() -> [ZoneID: StackCover.TabAnchor] {
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap { info -> (pid: pid_t, frame: CGRect, number: CGWindowID)? in
                guard let window = Self.serverWindow(info), window.layer == 0,
                      let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return nil }
                return (window.pid, window.frame, number)
            }
        // The selected window while it is where its stack put it; when it is maximized or elsewhere (or the
        // selection has just left), the front-most member that is: the tabs then sit below that window.
        var anchors: [ZoneID: StackCover.TabAnchor] = [:]
        for zone in stacks.occupiedZones {
            let members = stacks.members(in: zone).compactMap { member in
                windows[member.id].map { StackCover.Member(id: member.id, pid: $0.pid, frame: member.frame, isResized: member.isResized) }
            }
            let stack = StackCover.Stack(selected: stacks.selectedWindow(in: zone), members: members)
            if let anchor = StackCover.tabAnchor(stack, onScreen: onScreen) { anchors[zone] = anchor }
        }
        return anchors
    }

    /// Keeps the focused window for the commands of the menu that is about to open, and tells the menu about it (nil: there
    /// is none). An app that takes longer than a moment to answer doesn't hold the menu up: `completion` gets the answer too.
    func captureMenuTarget(_ token: UUID, pid: pid_t?, displays: [WindowDisplay],
                           completion: @escaping @MainActor @Sendable (MenuWindow?) -> Void) -> MenuWindow? {
        let answer = OSAllocatedUnfairLock<MenuWindow?>(initialState: MenuWindow()), answered = DispatchSemaphore(value: 0)
        queue.async {
            let focused = self.permissionAvailable() ? self.focusedWindow(pid: pid) : nil
            self.menuTarget = (token, focused)
            let window = focused.map { self.menuWindow($0, displays: displays) }
            answer.withLock { $0 = window }
            answered.signal()
            MainLoop.run { completion(window) }
        }
        _ = answered.wait(timeout: .now() + .milliseconds(100))
        return answer.withLock { $0 }
    }

    private func menuWindow(_ window: Window, displays: [WindowDisplay]) -> MenuWindow {
        var shown = MenuWindow()
        if case .frame(let frame) = frame(of: window) { shown.display = display(for: frame, in: displays)?.id }
        if let id = id(for: window), let zone = stacks.zone(of: id) { shown.isStacked = shownMembers(in: zone, including: id).count >= 2 }
        return shown
    }

    func perform(_ command: WindowCommand, pid: pid_t?, menuToken: UUID?,
                 layout: DisplayLayouts, displays: [WindowDisplay]) {
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        let started = DispatchTime.now()
        let request: LayoutRequest? = if case .layout = command {
            LayoutRequest(number: layoutRequests.withLock { $0 += 1; return $0 }, time: ProcessInfo.processInfo.systemUptime)
        } else { nil }
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            self.report(nil)
            guard self.displaysAreCurrent, self.displaysAreReady else { return }
            guard self.permissionAvailable() else { return }

            // Authorization may arrive after the initial display recovery ran.
            // Seed geometry before the first snap even if no reflow was possible at launch.
            if self.settledLayouts == nil || self.windows.isEmpty {
                self.settledDisplays = displays
                self.settledLayouts = layout
            }

            if case .layout = command {
                self.recoveryGeneration += 1
                self.reflow(layout, displays: displays, all: true, request: request)
                self.retryRecovery(layout, displays: displays, revision: revision)
                return
            }

            let focused: Window?
            if let menuToken {
                focused = self.menuTarget?.token == menuToken ? self.menuTarget?.window : nil
                self.menuTarget = nil
            } else {
                focused = self.focusedWindow(pid: pid)
            }

            switch command {
            case .snapSlot(let index):
                self.snap(focused, toSlot: index, layout: layout, displays: displays, motionRevision: motionRevision)
            case .cycle(let direction):
                self.cycle(focused, direction: direction, displays: displays, started: started)
            case .move(let direction):
                self.move(focused, toward: direction, layout: layout, displays: displays, motionRevision: motionRevision)
            case .maximize:
                self.toggleMaximize(focused, displays: displays, layout: layout)
            case .restore:
                self.restore(focused, displays: displays)
            case .sendTo(let zone):
                self.send(focused, to: zone, layout: layout, displays: displays, motionRevision: motionRevision)
            case .layout:
                break
            }
        }
    }

    func selectStackWindow(_ id: WindowID, in zone: ZoneID) {
        let started = DispatchTime.now()
        let revision = displayState.withLock {
            $0.inputRevision += 1
            return $0.revision
        }
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            guard self.displaysAreCurrent, self.displaysAreReady else { return }
            guard self.permissionAvailable() else {
                // Taken away while the tabs were showing: they go.
                self.notifyStackChanged()
                return
            }
            _ = self.reconcile(id)
            // A member out of rotation (somewhere else for now) can be chosen: it comes back to its zone, also when that has changed
            // meanwhile. Not one that is minimized or whose app is hidden (`unshown`).
            if self.pendingRecovery.contains(id), !self.unshown.contains(id), self.stacks.member(id)?.isResized == true,
               self.stacks.zone(of: id) == zone, let observed = self.windows[id].flatMap({ self.readFrame(of: $0, timeout: 0.25) }) {
                self.bringBackToZone(id, from: observed)
            }
            guard self.stacks.zone(of: id) == zone, !self.pendingRecovery.contains(id),
                  let window = self.windows[id],
                  self.attribute(window.element, kAXMinimizedAttribute, as: Bool.self) != true else {
                self.report("That window is no longer available in this stack.")
                return
            }
            self.focus(window, id: id, in: zone, generation: self.focusGeneration, started: started)
        }
    }
}
