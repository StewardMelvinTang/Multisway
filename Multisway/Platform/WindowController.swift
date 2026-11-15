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

    @MainActor
    static var connected: [Self] {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return [] }
        func accessibilityFrame(_ frame: CGRect) -> CGRect {
            CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
        return screens.compactMap { screen in
            guard let id = id(for: screen) else { return nil }
            return Self(id: id, bounds: accessibilityFrame(screen.frame),
                        usableBounds: accessibilityFrame(screen.visibleFrame))
        }
    }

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

struct StackChoice: Identifiable, Equatable, Sendable {
    let id: WindowID
    let title: String
    let appName: String
    let pid: pid_t
}

/// A stack as the menu lists it, without reading any window titles.
struct StackSummary: Equatable, Sendable {
    let zone: ZoneID
    let title: String
    let count: Int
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
}

extension StackSnapshot {
    /// The same stack with another window selected.
    func selecting(_ id: WindowID?) -> StackSnapshot {
        StackSnapshot(zone: zone, frame: frame, title: title, dockEdges: dockEdges, choices: choices,
                      memberIDs: memberIDs, snapRevision: snapRevision, selected: id)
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
    struct Window {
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
    }

    enum NativeDrag {
        case titleBar, sharedEdge
    }

    struct EdgeResize {
        let token: UUID
        let revision: Int
        let id: WindowID
        let zone: ZoneID
        let edge: WindowLayout.SharedEdge
        let original: CGRect
        let number: CGWindowID
        let layoutID: String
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
    var edgeResize: EdgeResize?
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
    /// Where a window was before Multisway first moved it, for Restore.
    var restoreFrames: [WindowID: CGRect] = [:]
    /// Unsnapped windows that were maximized, with the frame to return to (most recent last).
    var maximizeReturns: [(window: Window, frame: CGRect)] = []
    /// Lets the app list stacks in its menu without asking the worker queue. Set once at launch.
    var stacksSummary: (@MainActor @Sendable ([StackSummary]) -> Void)?
    /// Each stack's selected window, sent as soon as it changes so the tabs' highlight moves at once,
    /// before the slower refresh that reads window titles. Set once at launch.
    var selectionsChanged: (@MainActor @Sendable ([ZoneID: WindowID]) -> Void)?
    /// A switch in progress (stack window being focused). Until it settles, the window order on screen
    /// still shows the previous window in front, so it must not move the selection back.
    var pendingFocus: (zone: ZoneID, until: TimeInterval)?
    /// Pill or Tab bar. In Tab bar style a zone with two or more windows keeps a strip along its top
    /// and its windows sit below it (`StackFrames`). Changed only through `setStackStyle`.
    var stackStyle = StackStylePreference.current
    /// Member count per zone at the last `notifyStackChanged`, to notice a zone going 1 ↔ 2 windows.
    var stackCounts: [ZoneID: Int] = [:]
    /// Zones whose windows should be re-placed for the current style and member count.
    var refitZones: Set<ZoneID> = []
    var refitScheduled = false
    /// A resize from anywhere in progress (hold keys + right-button drag).
    var pointerResize: PointerResizeTarget?
    /// Frames written and read back by the last step of a drag, so the next step need not read them again.
    var verifiedFrames: [WindowID: (frame: CGRect, time: TimeInterval)] = [:]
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

    func notifyStackChanged() {
        scheduleRefitForCountChanges()
        let seams = resizeSeams()
        let summaries = stackSummaries()
        let publish = stacksSummary
        let selections = currentSelections()
        let publishSelections = selectionsChanged
        DispatchQueue.main.async {
            publishSelections?(selections)
            self.seamsChanged(seams)
            self.stackChanged()
            publish?(summaries)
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
    @discardableResult
    func selectFocusedWindow(_ window: Window) -> Bool {
        guard let id = id(for: window), let zone = stacks.zone(of: id), stacks.member(id)?.isResized == false,
              stacks.selectedWindow(in: zone) != id else { return false }
        stacks.select(id, in: zone)
        return true
    }

    /// After an app is activated (⌘-Tab, the Dock, a click), selects its focused window in its stack.
    func followFocus(pid: pid_t?) {
        queue.async {
            guard let pid, self.displaysAreReady, self.windows.values.contains(where: { $0.pid == pid }),
                  self.permissionAvailable(), let focused = self.focusedWindow(pid: pid),
                  self.selectFocusedWindow(focused) else { return }
            self.pendingFocus = nil
            self.publishSelections()
        }
    }

    /// Every zone that holds at least one window, with its title and member count. No Accessibility calls.
    func stackSummaries() -> [StackSummary] {
        stacks.occupiedZones.compactMap { zone in
            let count = stacks.members(in: zone).count
            guard count > 0 else { return nil }
            let title = settledLayouts.flatMap { layouts in
                settledDisplays.first { $0.id == zone.display }.flatMap {
                    layouts.layout(for: zone.display).region(zone, in: $0.usableBounds)?.title
                }
            } ?? "Zone"
            return StackSummary(zone: zone, title: title, count: count)
        }
    }

    func resizeSeams() -> [ZoneResizeSeam] {
        guard displaysAreReady, let settledLayouts else { return [] }
        return settledDisplays.flatMap { display -> [ZoneResizeSeam] in
            let layout = settledLayouts.layout(for: display.id)
            let occupied = Set(layout.geometry(in: display.usableBounds).zones.compactMap { zone -> String? in
                let key = ZoneID(display: display.id, key: zone.id)
                let expected = stackFrame(key, zoneFrame: zone.frame)
                return stacks.members(in: key).contains {
                    !$0.isResized && !pendingRecovery.contains($0.id) && $0.frame.matchesWindowFrame(expected)
                } ? zone.id : nil
            })
            return layout.resizeSeams(on: display, occupied: occupied)
        }
    }

    /// Finds the two snapped windows that meet at `seam`. `first` and `second` list the windows under a
    /// point on either side of it, front to back. The boundary can be grabbed when at least one of the
    /// two snapped windows is the front-most window at its point; a window that only covers the other
    /// side (while lying behind the first) does not hide the edge.
    func confirmResizeSeam(_ seam: ZoneResizeSeam, first: [CGWindowID], second: [CGWindowID],
                           completion: @escaping @MainActor @Sendable ((CGWindowID, CGWindowID)?) -> Void) {
        queue.async {
            func matches(_ number: CGWindowID, zone: WindowLayout.Zone) -> Bool {
                let key = ZoneID(display: seam.display, key: zone.id)
                guard let info = self.windowServerInfo(number),
                      info.frame.matchesWindowFrame(self.stackFrame(key, zoneFrame: zone.frame)) else { return false }
                return self.stacks.members(in: key).contains {
                    !$0.isResized && !self.pendingRecovery.contains($0.id)
                        && self.windows[$0.id]?.pid == info.pid && $0.frame.matchesWindowFrame(info.frame)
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

    func activeStack(pid: pid_t?, layout: DisplayLayouts, displays: [WindowDisplay],
                     completion: @escaping @MainActor @Sendable (StackSnapshot?) -> Void) {
        queue.async {
            var snapshot: StackSnapshot?
            if self.displaysAreReady, let pid, self.windows.values.contains(where: { $0.pid == pid }),
               self.permissionAvailable(), let focused = self.focusedWindow(pid: pid),
               let id = self.id(for: focused), let zone = self.stacks.zone(of: id) {
                snapshot = self.stackSnapshot(in: zone, focusedID: id, layout: layout, displays: displays)
                if snapshot?.choices.contains(where: { $0.id == id }) != true { snapshot = nil }
            }
            let result = snapshot
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// - Parameter exposedOnly: leave out stacks that another window is lying on top of.
    func visibleStacks(layout: DisplayLayouts, displays: [WindowDisplay], exposedOnly: Bool = false,
                       completion: @escaping @MainActor @Sendable ([StackSnapshot]) -> Void) {
        queue.async {
            var snapshots: [StackSnapshot] = []
            if self.displaysAreReady, self.permissionAvailable() {
                let exposed = exposedOnly ? self.exposedStackZones(layout: layout, displays: displays) : nil
                snapshots = self.stacks.occupiedZones.compactMap { zone in
                    if let exposed, !exposed.contains(zone) { return nil }
                    return self.stackSnapshot(in: zone, focusedID: nil, layout: layout, displays: displays)
                }
            }
            let result = snapshots
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// The zones whose stack is currently on top. Reads only the window list (no Accessibility calls),
    /// so it is cheap enough to ask about once a second.
    func exposedStacks(completion: @escaping @MainActor @Sendable (Set<ZoneID>) -> Void) {
        queue.async {
            var zones: Set<ZoneID> = []
            if self.displaysAreReady, let layout = self.settledLayouts {
                zones = self.exposedStackZones(layout: layout, displays: self.settledDisplays)
            }
            let result = zones
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// A stack counts as on top when the front-most ordinary window at the middle of its zone, and at
    /// the top-middle where the pill sits, is one of the stack's own windows. Anything else there (a
    /// loose window, another app) means the stack is covered and its pill would float over the wrong window.
    /// In Tab bar style the windows start below the strip, so the top-middle point is taken there, and
    /// the strip itself counts as covered when any window in front of the stack's front window lies on it.
    func exposedStackZones(layout: DisplayLayouts, displays: [WindowDisplay]) -> Set<ZoneID> {
        let own = ProcessInfo.processInfo.processIdentifier
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap(Self.serverWindow).filter { $0.layer == 0 && $0.pid != own }
        var exposed: Set<ZoneID> = []
        var selectionMoved = false
        defer { if selectionMoved { publishSelections() } }
        for zone in stacks.occupiedZones {
            let members = stacks.members(in: zone).filter { !$0.isResized && !pendingRecovery.contains($0.id) }
            guard members.count >= 2, let display = displays.first(where: { $0.id == zone.display }),
                  let frame = layout.layout(for: display.id).region(zone, in: display.usableBounds)?.frame else { continue }
            let windowFrame = stackFrame(zone, zoneFrame: frame)
            let points = [CGPoint(x: windowFrame.midX, y: windowFrame.midY),
                          CGPoint(x: windowFrame.midX, y: windowFrame.minY + 24)]
            var frontIndex = Int.max
            var fronts: Set<WindowID> = []
            let onTop = points.allSatisfy { point in
                guard let index = onScreen.firstIndex(where: { $0.frame.contains(point) }) else { return false }
                let front = onScreen[index]
                frontIndex = min(frontIndex, index)
                let matching = members.filter { member in
                    self.windows[member.id]?.pid == front.pid && member.frame.matchesWindowFrame(front.frame, tolerance: 4)
                }
                // Two windows of one app at the same frame can't be told apart here.
                if matching.count == 1 { fronts.insert(matching[0].id) }
                return !matching.isEmpty
            }
            guard onTop else { continue }
            // The window in front is the one the tabs should mark, however it got there.
            if fronts.count == 1, let front = fronts.first, stacks.selectedWindow(in: zone) != front,
               pendingFocus.map({ $0.zone != zone || ProcessInfo.processInfo.systemUptime > $0.until }) ?? true,
               dragTarget == nil, nativeDrag == nil {
                stacks.select(front, in: zone)
                selectionMoved = true
            }
            if windowFrame.minY > frame.minY {
                let strip = StackFrames.tabBarFrame(zone: frame)
                let samples = [CGPoint(x: strip.minX + 12, y: strip.midY), CGPoint(x: strip.midX, y: strip.midY),
                               CGPoint(x: strip.maxX - 12, y: strip.midY)]
                let covered = samples.contains { point in
                    onScreen.firstIndex(where: { $0.frame.contains(point) }).map { $0 < frontIndex } == true
                }
                if covered { continue }
            }
            exposed.insert(zone)
        }
        return exposed
    }


    func captureMenuTarget(_ token: UUID, pid: pid_t?) {
        queue.async {
            self.menuTarget = (token, self.permissionAvailable() ? self.focusedWindow(pid: pid) : nil)
        }
    }

    func perform(_ command: WindowCommand, pid: pid_t?, menuToken: UUID?,
                 layout: DisplayLayouts, displays: [WindowDisplay]) {
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        let started = DispatchTime.now()
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            self.report(nil)
            guard self.displaysAreCurrent, self.displaysAreReady else { return }
            guard self.permissionAvailable() else {
                self.report("Enable Accessibility in Settings to control windows.")
                return
            }

            // Authorization may arrive after the initial display recovery ran.
            // Seed geometry before the first snap even if no reflow was possible at launch.
            if self.settledLayouts == nil || self.windows.isEmpty {
                self.settledDisplays = displays
                self.settledLayouts = layout
            }

            if case .layout = command {
                self.recoveryGeneration += 1
                self.reflow(layout, displays: displays, all: true)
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
                self.cycle(focused, direction: direction, displays: displays, origin: pid, started: started)
            case .move(let direction):
                self.move(focused, toward: direction, layout: layout, displays: displays, motionRevision: motionRevision)
            case .maximize:
                self.toggleMaximize(focused, displays: displays)
            case .restore:
                self.restore(focused, displays: displays)
            case .sendTo(let zone):
                self.send(focused, to: zone, layout: layout, displays: displays, motionRevision: motionRevision)
            case .layout:
                break
            }
        }
    }

    func selectStackWindow(_ id: WindowID, in zone: ZoneID, origin: pid_t?) {
        let revision = displayState.withLock {
            $0.inputRevision += 1
            return $0.revision
        }
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            guard self.displaysAreCurrent, self.displaysAreReady else { return }
            guard self.permissionAvailable() else {
                self.report("Enable Accessibility in Settings to control windows.")
                return
            }
            guard self.stacks.zone(of: id) == zone, self.reconcile(id) != nil,
                  let window = self.windows[id],
                  self.attribute(window.element, kAXMinimizedAttribute, as: Bool.self) != true else {
                self.report("That window is no longer available in this stack.")
                return
            }
            self.focus(window, id: id, in: zone, generation: self.focusGeneration, origin: origin, attempt: 0)
        }
    }
}
