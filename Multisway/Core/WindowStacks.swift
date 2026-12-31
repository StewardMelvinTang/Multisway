import CoreGraphics
import Foundation

struct WindowID: Hashable, Sendable {
    let value = UUID()
}

enum StackDirection: Sendable {
    case next
    case previous
}

struct WindowStacks {
    struct Member {
        let id: WindowID
        var frame: CGRect
        let restoreSize: CGSize
        var isResized = false
        /// Out of rotation and really somewhere else (`StackFrames.isElsewhere`: another display, or maximized over
        /// this one). Until it is back it leaves no room for the tab bar and doesn't count towards its two tabs.
        var isAway = false
        /// The frame Multisway put the window at, or accepted as its answer. A frame the window takes on its
        /// own (`keptInZone`) doesn't replace it, so a tile that animates in small steps is still measured
        /// against the frame from before it.
        var placed: CGRect
        /// When the window came into its stack, and when the user turned to it last (`moment`). Stacks that come together or
        /// apart keep their order and their front window by it.
        var joined = 0, used = 0.0
        /// Where the user left the window, and the zone that another layout has given it since. Nil as long as it is at home: until
        /// another layout comes, and again when the user has moved the window.
        var home: (place: ZonePlace, zone: ZoneID)?

        init(id: WindowID, frame: CGRect, restoreSize: CGSize) {
            self.id = id
            self.frame = frame
            self.restoreSize = restoreSize
            placed = frame
        }

        /// The window is in its zone, at `frame`. `keepingPlaced`: that isn't where Multisway put it.
        mutating func settle(at frame: CGRect, keepingPlaced: Bool) {
            self.frame = frame
            if !keepingPlaced { placed = frame }
            isResized = false
            isAway = false
        }
    }

    private enum Cursor {
        case window(WindowID)
        case gap(Int)
    }

    private struct Stack {
        var members: [Member] = []
        var cursor: Cursor = .gap(0)
        var snapRevision: UUID?

        /// The window in front, or the one that was used last when it has left.
        var front: Member? { members.max { $0.used < $1.used } }
    }

    private var zones: [ZoneID: Stack] = [:]
    private var lastUsedZone: ZoneID?
    /// Counts on with everything that `Member.joined` and `Member.used` tell apart.
    private var moment = 0

    func zone(of id: WindowID) -> ZoneID? {
        zones.first { $0.value.members.contains { $0.id == id } }?.key
    }

    var occupiedZones: [ZoneID] {
        zones.keys.sorted { lhs, rhs in
            if lhs.display != rhs.display { return lhs.display < rhs.display }
            return lhs.keys.lexicographicallyPrecedes(rhs.keys)
        }
    }

    func members(in zone: ZoneID) -> [Member] {
        zones[zone]?.members ?? []
    }

    /// The members of `zone` that show as tabs: every one except those in `hidden` (minimized, their app
    /// hidden, closed, or otherwise waiting to be placed again) and those that are really somewhere else
    /// (`Member.isAway`), and always `including`, a member being placed now. The tab bar, and the room each member leaves for it (`StackFrames.windowFrame`), follow this one
    /// count: below two, no tab bar shows and the window fills its zone.
    func shownMembers(in zone: ZoneID, hidden: Set<WindowID>, including: WindowID? = nil) -> [Member] {
        members(in: zone).filter { (!hidden.contains($0.id) && !$0.isAway) || $0.id == including }
    }

    func member(_ id: WindowID) -> Member? {
        guard let zone = zone(of: id) else { return nil }
        return members(in: zone).first { $0.id == id }
    }

    func snapRevision(in zone: ZoneID) -> UUID? {
        zones[zone]?.snapRevision
    }

    func selectedWindow(in zone: ZoneID) -> WindowID? {
        guard let stack = zones[zone], case .window(let id) = stack.cursor else { return nil }
        return id
    }

    mutating func place(_ id: WindowID, in zone: ZoneID, frame: CGRect, restoreSize: CGSize? = nil) {
        let known = member(id)
        if let previous = self.zone(of: id), previous != zone {
            remove(id)
        }
        var stack = zones[zone, default: Stack()]
        var member = Member(id: id, frame: frame, restoreSize: known?.restoreSize ?? restoreSize ?? frame.size)
        if let index = stack.members.firstIndex(where: { $0.id == id }) {
            member.joined = stack.members[index].joined
            member.home = known?.home
            stack.members[index] = member
        } else {
            moment += 1
            member.joined = moment
            // Put on a stack, it goes along with the window in front from now on. One that is maximized, or back from that, keeps its home.
            member.home = zone.isScreen || known?.home?.zone == zone ? known?.home : stack.front?.home
            stack.members.append(member)
        }
        stack.snapRevision = UUID()
        zones[zone] = stack
        select(id, in: zone)
    }

    mutating func remove(_ id: WindowID) {
        guard let zone = zone(of: id), var stack = zones[zone],
              let index = stack.members.firstIndex(where: { $0.id == id }) else { return }
        stack.members.remove(at: index)
        switch stack.cursor {
        case .window(id):
            stack.cursor = .gap(index)
        case .gap(let gap) where index < gap:
            stack.cursor = .gap(gap - 1)
        default:
            break
        }
        zones[zone] = stack.members.isEmpty ? nil : stack
    }

    /// Brings a member's record in line with where its window is (`observedFrame`).
    /// - `zoneFrame`: the whole zone the member's stack is in, when known. A window still in it
    ///   (`StackFrames.isInZone`) stays a member at the frame it has, whatever moved or sized it.
    /// - `movedByUser`: the user dragged this window (by its title bar or with the move keys). Only then
    ///   does a window that left its zone leave its stack; any other move (an app's own, a resize that
    ///   came late or was refused, the system's) keeps it a member, out of rotation.
    /// - `answered`: Multisway asked this window for a frame a moment ago (or for this size), so a frame it
    ///   takes now may be its answer: it never leaves for being smaller, and its frame is taken as placed.
    /// - `maximum`: the largest size the window is known to take; a window at it is not made smaller.
    /// - `usable`: the usable area of the zone's display, to tell a maximized window from a large one (`isAway`).
    /// A window in its zone that something else made clearly smaller than both the frame it was placed at
    /// and its zone (`StackFrames.leavesByShrinking`: another tiler, macOS tiling, the user resizing it)
    /// leaves its stack, dragged or not.
    /// Without a zone frame, a window that kept its size but moved counts as moved out only when
    /// `movedByUser` (the default, for callers that track drags themselves).
    @discardableResult
    mutating func reconcile(_ id: WindowID, observedFrame: CGRect, zoneFrame: CGRect? = nil,
                            movedByUser: Bool = true, answered: Bool = false,
                            maximum: CGSize = CGSize(width: CGFloat.infinity, height: CGFloat.infinity),
                            usable: CGRect? = nil) -> StackReconcile? {
        guard let zone = zone(of: id),
              let index = zones[zone]?.members.firstIndex(where: { $0.id == id }),
              let member = zones[zone]?.members[index] else { return nil }
        if observedFrame.matchesWindowFrame(member.frame) {
            zones[zone]?.members[index].isResized = false
            zones[zone]?.members[index].isAway = false
            return .inPlace
        }
        if let zoneFrame, !answered, StackFrames.isInZone(observedFrame, zone: zoneFrame),
           StackFrames.leavesByShrinking(observedFrame, placed: member.placed, zone: zoneFrame, maximum: maximum) {
            remove(id)
            return .madeSmaller
        }
        if let zoneFrame, !movedByUser, StackFrames.isInZone(observedFrame, zone: zoneFrame) {
            zones[zone]?.members[index].settle(at: observedFrame, keepingPlaced: !answered)
            return .keptInZone
        }
        let sizeChanged = abs(observedFrame.width - member.frame.width) > 2
            || abs(observedFrame.height - member.frame.height) > 2
        if sizeChanged || !movedByUser {
            // Keep the original slot dormant until the snapped frame returns, or the window is chosen.
            zones[zone]?.members[index].isResized = true
            // The first frame seen while it answers Multisway's own move may be one on the way (a slow app): it
            // counts as somewhere else only when it is seen there again, or without such a move.
            if let zoneFrame {
                zones[zone]?.members[index].isAway = (!answered || member.isResized)
                    && StackFrames.isElsewhere(observedFrame, zone: zoneFrame, usable: usable)
            }
            return .outOfRotation
        }
        remove(id)
        return .removed
    }

    func cycleZone(focused: WindowID?, display: String?) -> ZoneID? {
        if let focused, let zone = zone(of: focused) { return zone }
        guard let lastUsedZone, display == nil || lastUsedZone.display == display else { return nil }
        return lastUsedZone
    }

    func switcherZones(focused: WindowID?, display: String?) -> [ZoneID] {
        let preferred = [focused.flatMap(zone(of:)), lastUsedZone].compactMap { $0 }
        var seen: Set<ZoneID> = []
        return (preferred + occupiedZones).filter { zone in
            (display == nil || zone.display == display)
                && (zones[zone]?.members.count ?? 0) >= 2 && seen.insert(zone).inserted
        }
    }

    func candidate(in zone: ZoneID, from focused: WindowID?, direction: StackDirection,
                   skipping unavailable: Set<WindowID>) -> WindowID? {
        guard let stack = zones[zone], !stack.members.isEmpty else { return nil }
        let ids = stack.members.map(\.id)
        let start: Int
        if let focused, let index = ids.firstIndex(of: focused) {
            start = index
        } else {
            switch stack.cursor {
            case .window(let selected):
                guard let index = ids.firstIndex(of: selected) else { return nil }
                start = index
            case .gap(let index):
                start = direction == .next ? index - 1 : index
            }
        }
        let step = direction == .next ? 1 : -1
        for offset in 1...ids.count {
            let index = (start + step * offset + ids.count) % ids.count
            if !stack.members[index].isResized && !unavailable.contains(ids[index]) {
                return ids[index]
            }
        }
        return nil
    }

    /// The user turns to a window: it is in front of its stack.
    mutating func select(_ id: WindowID, in zone: ZoneID) {
        guard self.zone(of: id) == zone else { return }
        zones[zone]?.cursor = .window(id)
        lastUsedZone = zone
        use(id)
    }

    /// A window is in front of its stack without the user having turned to it: the one before it has left, for example. It
    /// counts as used right after that one, so nothing changes between the stacks.
    mutating func mark(_ id: WindowID, in zone: ZoneID) {
        guard var stack = zones[zone], let index = stack.members.firstIndex(where: { $0.id == id }) else { return }
        stack.cursor = .window(id)
        if let front = stack.front, front.id != id { stack.members[index].used = front.used.nextUp }
        zones[zone] = stack
        lastUsedZone = zone
    }

    /// The user turns to a window that is in front already.
    mutating func use(_ id: WindowID) {
        guard let zone = zone(of: id), let index = zones[zone]?.members.firstIndex(where: { $0.id == id }) else { return }
        moment += 1
        zones[zone]?.members[index].used = Double(moment)
    }

    /// The layout of `display` changes from `old` to `new`, or the display is gone and its windows go to `target`. They all move
    /// at once, so that they spread over its zones (`WindowLayout.zones(for:)`). Another layout only borrows them, so they go by
    /// their homes. In a changed version of the same layout they stay where they are, as far as it has their zones.
    /// - Parameter returns: the zones that windows in a whole-screen stack come back to. They change along.
    mutating func change(on display: String, from old: WindowLayout, to new: WindowLayout, of target: String,
                         returns: inout [WindowID: ZoneID]) {
        guard target != display || old.root != new.root else { return }
        let isAnother = target != display || old.id != new.id
        var places: [WindowID: ZonePlace] = [:], present: [ZonePlace] = []
        for (zone, stack) in zones {
            for member in stack.members {
                guard let here = zone.isScreen ? returns[member.id] : zone else { continue }
                if here.display == display {
                    let place = old.place(of: here) ?? ZonePlace(keys: here.keys, frame: .zero)
                    places[member.id] = isAnother ? member.home?.place ?? place : place
                } else if here.display == target, let place = member.home?.place ?? new.place(of: here) {
                    // It is there already and stays, but its zone isn't empty.
                    present.append(place)
                }
            }
        }
        let goals = new.zones(for: Array(places.values) + present)
        var moves = places.mapValues { ZoneID(display: target, keys: goals[$0]!) }
        for (zone, stack) in zones {
            for (index, member) in stack.members.enumerated() {
                guard let place = places[member.id], let goal = moves[member.id] else { continue }
                if isAnother || member.home != nil { zones[zone]!.members[index].home = (member.home?.place ?? place, goal) }
                if zone.isScreen {
                    returns[member.id] = goal
                    moves[member.id] = nil
                }
            }
        }
        regroup(moves)
    }

    mutating func moveStack(from source: ZoneID, to target: ZoneID) {
        regroup(Dictionary(uniqueKeysWithValues: members(in: source).map { ($0.id, target) }))
    }

    /// Puts windows into other zones, all at once. A stack that moves as a whole stays as it is. Where stacks come together or
    /// apart, the windows stand in the order they came, and the one used last is in front.
    private mutating func regroup(_ moves: [WindowID: ZoneID]) {
        let before = zones
        let last = lastUsedZone.flatMap { before[$0]?.front?.id }
        var groups: [ZoneID: [Member]] = [:]
        for (zone, stack) in before {
            for member in stack.members { groups[moves[member.id] ?? zone, default: []].append(member) }
        }
        zones = groups.mapValues { group in
            let ids = Set(group.map(\.id))
            if let whole = before.values.first(where: { Set($0.members.map(\.id)) == ids }) { return whole }
            let members = group.sorted { $0.joined < $1.joined }, front = members.filter { !$0.isResized }.max { $0.used < $1.used }
            return Stack(members: members, cursor: front.map { .window($0.id) } ?? .gap(0), snapRevision: UUID())
        }
        if let last { lastUsedZone = zone(of: last) }
    }

    /// Joins the stacks of `sources`, in that order, into one stack in `target` (which may be one of the
    /// sources): the first zone's windows first, then the next zone's, and so on. `selected` stays the
    /// selected window when it is one of them; otherwise the first zone's selection does.
    mutating func combine(_ sources: [ZoneID], into target: ZoneID, selecting selected: WindowID?) {
        var members: [Member] = []
        var firstSelection: WindowID?
        // The target's own windows are never dropped: it comes first when it isn't listed.
        for zone in sources.contains(target) ? sources : [target] + sources {
            guard let stack = zones.removeValue(forKey: zone) else { continue }
            if firstSelection == nil, case .window(let id) = stack.cursor { firstSelection = id }
            members += stack.members
            if lastUsedZone == zone { lastUsedZone = target }
        }
        guard !members.isEmpty else { return }
        // The user has put them together: from now on this is home to all of them.
        for index in members.indices { members[index].home = nil }
        let chosen = [selected, firstSelection].compactMap { $0 }.first { id in members.contains { $0.id == id } }
        zones[target] = Stack(members: numbered(members), snapRevision: UUID())
        select(chosen ?? members[0].id, in: target)
    }

    /// As if they had come into their stack one after the other, just now.
    private mutating func numbered(_ members: [Member]) -> [Member] {
        moment += members.count
        return members.enumerated().map { index, member in
            var member = member
            member.joined = moment - members.count + 1 + index
            return member
        }
    }

    /// Puts the zone's members in `order` (members not listed keep their relative order, after those
    /// that are) and selects `selected` when it is a member. Used to rebuild a stack after a relaunch.
    mutating func arrange(_ zone: ZoneID, order: [WindowID], selected: WindowID?) {
        guard var stack = zones[zone] else { return }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let indexed = stack.members.enumerated().map { ($0, $1) }
        stack.members = numbered(indexed.sorted { lhs, rhs in
            let left = rank[lhs.1.id] ?? order.count + lhs.0
            let right = rank[rhs.1.id] ?? order.count + rhs.0
            return left < right
        }.map(\.1))
        zones[zone] = stack
        if let selected { select(selected, in: zone) }
    }

    /// `keepingPlaced`: `frame` was asked for but not seen yet (a divider drag step), so the frame the window
    /// was placed at stays its measure for `StackFrames.leavesByShrinking`.
    mutating func updateFrame(of id: WindowID, in zone: ZoneID, to frame: CGRect, keepingPlaced: Bool = false) {
        guard let index = zones[zone]?.members.firstIndex(where: { $0.id == id }) else { return }
        zones[zone]?.members[index].settle(at: frame, keepingPlaced: keepingPlaced)
    }
}

/// Whether the screen is locked or the screen saver is running, from the system's notifications
/// (`com.apple.screenIsLocked` / `…Unlocked`, `com.apple.screensaver.didstart` / `…didstop`). With a
/// password required, the screen saver stops before the unlock, so the screen counts as locked until both
/// are off.
struct ScreenLockState: Equatable, Sendable {
    private(set) var locked = false
    private(set) var screenSaver = false

    var isLocked: Bool { locked || screenSaver }

    /// Applies one notification. Returns the new `isLocked` when it changed, else nil.
    mutating func apply(_ name: String) -> Bool? {
        let before = isLocked
        switch name {
        case "com.apple.screenIsLocked": locked = true
        case "com.apple.screenIsUnlocked":
            // Unlocked means the user is at the desktop: no screen saver is running either, even if its
            // "didstop" never arrived (it doesn't always, for example when the display slept meanwhile).
            locked = false
            screenSaver = false
        case "com.apple.screensaver.didstart": screenSaver = true
        case "com.apple.screensaver.didstop": screenSaver = false
        default: return nil
        }
        return isLocked != before ? isLocked : nil
    }

    /// Corrects the state from what the system says now (the session's lock flag, and whether the screen
    /// saver is running), for when a notification was missed. Returns the new `isLocked` when it changed.
    mutating func confirm(systemLocked: Bool, screenSaverRunning: Bool) -> Bool? {
        let before = isLocked
        locked = systemLocked
        screenSaver = screenSaverRunning
        return isLocked != before ? isLocked : nil
    }
}

/// A switch that brought the `chosen` window to the front of its stack while the focus stayed with `focused`. The
/// stack's mark says what the screen shows, so it stays on the chosen window as long as nothing has changed.
struct UnconfirmedSwitch: Equatable, Sendable {
    let chosen: WindowID
    let focused: WindowID?

    /// Whether the mark is still the chosen window's: it is its stack's selection, in front, and the focus hasn't moved.
    func holds(selected: WindowID?, front: [WindowID], focused: WindowID?) -> Bool {
        selected == chosen && focused == self.focused && Self.keepsMark(on: chosen, front: front, focused: focused)
    }

    /// Whether the mark stays on the `chosen` window: it is in front of its stack on screen, whichever app has the
    /// focus. `front`: the member in front, or several of one app that share its frame. Then a `focused` one among
    /// them that isn't the chosen one is what the user sees, and gets the mark.
    static func keepsMark(on chosen: WindowID, front: [WindowID], focused: WindowID?) -> Bool {
        guard front.contains(chosen) else { return false }
        return focused.map { $0 == chosen || !front.contains($0) } ?? true
    }
}

/// The window the user is on the way to in an app that is coming forward: the one Multisway is switching
/// to, or the one just clicked. As an app comes forward it often gives its focus, for a moment, to the window
/// it used last (AppKit makes that window key again before the one asked for), and that window comes forward
/// with it, over another stack's selection, on another display as like as not. That moment is not the user
/// choosing that window: its stack keeps its selection, and the window is covered again (`StackCover`).
struct FocusIntent: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        /// Multisway's own switch: a tab, the pill, a shortcut, the picker.
        case switching
        /// A click on a window of the app.
        case click
    }

    let pid: Int32
    /// The stacked window meant. Nil for a click on a window Multisway can't name (not stacked, or two of the
    /// app's stacked windows share that frame).
    let window: WindowID?
    /// For a click: the clicked window's frame on screen.
    let frame: CGRect?
    let source: Source
    let at: Double
    /// The switch it belongs to (`WindowController.focusGeneration`): one that is over ends only its own intent.
    let generation: Int
    /// When the app reported the window being switched to as its focused one.
    private(set) var confirmed: Double?
    /// The app has been in front since the switch began. When another one is after that, the user went there.
    private(set) var cameForward = false

    /// How long a switch that is never confirmed still counts. The switch itself gives up well before
    /// (three looks, 90 ms apart) and clears its intent then.
    static let switchLimit = 1.0
    /// How long after a switch was confirmed, or after a click, focus on another window of the app is held
    /// to see whether it lasts.
    static let grace = 0.6
    static let clickLimit = 1.0
    /// How long focus must stay on that other window to count as chosen.
    static let settle = 0.14

    init(pid: Int32, window: WindowID?, frame: CGRect? = nil, source: Source, at: Double, generation: Int = 0) {
        self.pid = pid
        self.window = window
        self.frame = frame
        self.source = source
        self.at = at
        self.generation = generation
    }

    mutating func confirm(at time: Double) {
        if confirmed == nil { confirmed = time }
    }

    mutating func appCameForward() { cameForward = true }

    /// The window of a switch still under way: it has its stack's mark already, whichever app has the focus.
    var pendingSwitch: WindowID? { source == .switching && confirmed == nil ? window : nil }

    /// Whether this is switch `generation` to `window`, not confirmed yet.
    func isPending(_ window: WindowID, generation: Int) -> Bool {
        pendingSwitch == window && self.generation == generation
    }

    /// Whether a switch that isn't confirmed yet is over because the user went to another app: one that is neither
    /// the chosen app nor the one the switch started from, or that one again after the chosen app was in front.
    func isAbandoned(front: Int32?, origin: Int32?) -> Bool {
        front != pid && (front != origin || cameForward)
    }

    enum Verdict: Equatable, Sendable {
        /// The user's choice: the window becomes its stack's selection at once.
        case follow
        /// A switch to another window of the app is still under way; how it ends decides what is selected.
        case ignore
        /// Selected only if the app's focus is still there `settle` later.
        case settle
    }

    func isLive(at time: Double) -> Bool {
        guard time >= at else { return false }
        switch source {
        case .switching: return confirmed.map { time - $0 < Self.grace } ?? (time - at < Self.switchLimit)
        case .click: return time - at < Self.clickLimit
        }
    }

    /// What to make of app `pid` reporting `window` (a stacked window, at `frame`) as its focused one.
    func verdict(pid: Int32, window: WindowID, frame: CGRect?, at time: Double) -> Verdict {
        guard pid == self.pid, isLive(at: time) else { return .follow }
        if window == self.window { return .follow }
        // A click this intent can't name: a window at the clicked frame is the clicked one, as far as can be told.
        if self.window == nil, let frame, let clicked = self.frame, frame.matchesWindowFrame(clicked, tolerance: 4) {
            return .follow
        }
        return source == .switching && confirmed == nil ? .ignore : .settle
    }

    /// The window a cover pass takes as the app's focused one. `reported` is what the app says (nil when that
    /// isn't a stacked window). While the app's focus is passing over another of its windows, it is the window
    /// meant instead (nil when that can't be named: then no stack counts as holding the focus), so the stack
    /// that window is hidden in is covered again instead of being left alone.
    static func coverFocus(_ intent: FocusIntent?, pid: Int32, reported: WindowID?, frame: CGRect?, at time: Double) -> WindowID? {
        guard let intent, let reported else { return reported }
        return intent.verdict(pid: pid, window: reported, frame: frame, at: time) == .follow ? reported : intent.window
    }

    /// The window being switched to, while the switch is still under way: the one to keep on top with the
    /// focus. Not once the switch is confirmed: from then on the focus is left wherever it goes, so a window
    /// the user turns to next is never pulled away from.
    func switchTarget(pid: Int32, at time: Double) -> WindowID? {
        source == .switching && confirmed == nil && pid == self.pid && isLive(at: time) ? window : nil
    }

    /// Whether a click on one of the app's windows at `time` ends this intent: the user has moved on from a
    /// switch that began before it. (A click on a tab or the pill isn't such a click: it is the switch.)
    func isSuperseded(byClickAt time: Double) -> Bool {
        source == .switching && time > at
    }
}

/// Keeping a stack's selected window on top when another app comes forward. Activating an app (⌘-Tab,
/// the Dock, a click on one of its windows, or Multisway's own switching) brings all of that app's
/// windows forward, including one hidden in a stack behind a window of another app, so the window on
/// screen no longer matches the stack's selected tab. This decides which selected windows to raise back.
enum StackCover {
    struct Member: Equatable, Sendable {
        let id: WindowID
        let pid: Int32
        let frame: CGRect
        var isResized = false
    }

    struct Stack: Equatable, Sendable {
        let selected: WindowID?
        let members: [Member]
    }

    /// The selected windows to raise, one per stack, in the order of `stacks`. A stack qualifies when its
    /// selected window belongs to another app than `activated`, and a hidden (non-selected) member of the
    /// activated app now lies in front of it in `onScreen` (front to back). A stack that holds the
    /// activated app's focused window (`focused`) is a real switch to that tab and is left alone, as are
    /// windows out of rotation (`isResized`) and stacks whose selected window isn't on screen.
    static func selectionsToRaise(_ stacks: [Stack], onScreen: [(pid: Int32, frame: CGRect)], activated: Int32,
                                  focused: WindowID?) -> [WindowID] {
        stacks.compactMap { stack in
            if case .raise(let id) = decide(stack, onScreen: onScreen, activated: activated, focused: focused) { return id }
            return nil
        }
    }

    /// Whether a window of app `activated` coming forward could cover another app's selected window at all:
    /// some stack whose selection is another app's holds one of its windows behind it. When none does, there
    /// is nothing to look for, and no pass reads the window order or asks the app anything.
    static func atRisk(_ stacks: [Stack], activated: Int32) -> Bool {
        stacks.contains { stack in
            guard let selected = stack.members.first(where: { $0.id == stack.selected }), selected.pid != activated else { return false }
            return stack.members.contains { $0.id != stack.selected && $0.pid == activated && !$0.isResized }
        }
    }

    /// The window a stack's tabs are ordered just above (`onScreen`: front to back, with each window's number):
    /// the selected member's window while it is on screen where its stack placed it, otherwise the front-most
    /// window of a member that is. A member maximized, zoomed or resized to another frame, or moved away, is
    /// never the anchor, whatever did it (a Multisway command, the green button, a title-bar double-click, a
    /// drag), and neither is a window that has left the stack: such a window lies in front of the anchor, so it
    /// covers the tabs. Nil when no member is in place on screen.
    static func tabAnchor(_ stack: Stack, onScreen: [(pid: Int32, frame: CGRect, number: UInt32)]) -> TabAnchor? {
        let placed = stack.members.filter { !$0.isResized }
        func window(of members: [Member]) -> UInt32? {
            onScreen.first { window in
                members.contains { $0.pid == window.pid && $0.frame.matchesWindowFrame(window.frame, tolerance: 4) }
            }?.number
        }
        if let selected = placed.first(where: { $0.id == stack.selected }), let number = window(of: [selected]) {
            return TabAnchor(number: number, isSelection: true)
        }
        return window(of: placed).map { TabAnchor(number: $0, isSelection: false) }
    }

    /// The member that is seen in a stack once `leaving` is dragged out of it: the front-most other one on screen
    /// (`onScreen`: front to back, read before the window leaves). One window that looks like `leaving` (its app, its
    /// frame) is passed over: that is the one going. Two windows of one app at one frame look the same here, so that
    /// app is asked which one it has in front (`inFront`). Without an answer `next`, the tab after it, wins when it is
    /// one of them. Also `next` when no other member is on screen.
    static func memberBehind(_ leaving: WindowID, in stack: Stack, onScreen: [(pid: Int32, frame: CGRect)],
                             next: WindowID?, inFront: (Int32) -> WindowID? = { _ in nil }) -> WindowID? {
        let going = stack.members.first { $0.id == leaving }
        var passedOver = false
        for window in onScreen {
            func shows(_ member: Member) -> Bool {
                member.pid == window.pid && member.frame.matchesWindowFrame(window.frame, tolerance: 4)
            }
            if !passedOver, going.map(shows) == true { passedOver = true; continue }
            let seen = stack.members.filter { $0.id != leaving && !$0.isResized && shows($0) }
            guard let first = seen.first else { continue }
            if seen.count > 1, let front = inFront(window.pid), seen.contains(where: { $0.id == front }) { return front }
            return seen.contains { $0.id == next } ? next : first.id
        }
        return next
    }

    /// The window server number of the window a stack's tabs sit just above, and whether it is the stack's
    /// selected window (a switch waits for that one to land before the tabs go back to the normal level).
    struct TabAnchor: Equatable, Sendable {
        let number: UInt32
        let isSelection: Bool
    }

    /// The visibility check marking a window as its stack's selection because it was in front.
    struct Adoption: Equatable, Sendable {
        let previous: WindowID
        let adopted: WindowID
        let pid: Int32
        let at: Double
    }

    /// When the visibility check marked a window of the activated app as selected just before the
    /// activation was handled (it had come forward with its app, not been chosen), the window that was
    /// selected before it, so it can be put back on top. Nil when the selection has moved on since,
    /// when the adopted window is the app's focused window (a real switch), or when it is too old.
    static func selectionToRestore(_ adoption: Adoption?, current: WindowID?, activated: Int32, focused: WindowID?,
                                   now: Double, within: Double = 1.0) -> WindowID? {
        guard let adoption, adoption.pid == activated, current == adoption.adopted, adoption.adopted != focused,
              now - adoption.at <= within, now >= adoption.at else { return nil }
        return adoption.previous
    }

    /// What happens to one stack, and why.
    enum Decision: Equatable, Sendable {
        case raise(WindowID)
        case noSelection
        case holdsFocused
        case selectedIsActivatedApp
        case selectedResized
        case selectedNotOnScreen
        case noHiddenWindowOfApp
        case hiddenNotOnScreen
        case alreadyCovered
    }

    static func decide(_ stack: Stack, onScreen: [(pid: Int32, frame: CGRect)], activated: Int32,
                       focused: WindowID?) -> Decision {
        func index(of member: Member) -> Int? {
            onScreen.firstIndex { $0.pid == member.pid && $0.frame.matchesWindowFrame(member.frame, tolerance: 4) }
        }
        guard let selectedID = stack.selected,
              let selected = stack.members.first(where: { $0.id == selectedID }) else { return .noSelection }
        if stack.members.contains(where: { $0.id == focused }) { return .holdsFocused }
        if selected.pid == activated { return .selectedIsActivatedApp }
        if selected.isResized { return .selectedResized }
        guard let selectedIndex = index(of: selected) else { return .selectedNotOnScreen }
        let hidden = stack.members.filter { $0.id != selectedID && $0.pid == activated && !$0.isResized }
        if hidden.isEmpty { return .noHiddenWindowOfApp }
        guard let front = hidden.compactMap(index(of:)).min() else { return .hiddenNotOnScreen }
        return front < selectedIndex ? .raise(selectedID) : .alreadyCovered
    }

    /// One line for the log: the stack's selected window and what was decided.
    static func reason(_ stack: Stack, onScreen: [(pid: Int32, frame: CGRect)], activated: Int32, focused: WindowID?) -> String {
        let selected = stack.members.first { $0.id == stack.selected }
        let label = selected.map { "pid \($0.pid) at \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" } ?? "none"
        let decision: String
        switch decide(stack, onScreen: onScreen, activated: activated, focused: focused) {
        case .raise: decision = "raise"
        case .noSelection: decision = "no selection"
        case .holdsFocused: decision = "holds the focused window"
        case .selectedIsActivatedApp: decision = "selection is the activated app"
        case .selectedResized: decision = "selection resized"
        case .selectedNotOnScreen: decision = "selection not found on screen"
        case .noHiddenWindowOfApp: decision = "no window of the activated app"
        case .hiddenNotOnScreen: decision = "app's window not found on screen"
        case .alreadyCovered: decision = "already covered"
        }
        return "[\(stack.members.count) windows, selected \(label): \(decision)]"
    }
}
