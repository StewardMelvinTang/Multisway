import CoreGraphics

/// How a stack of windows in a zone is presented.
enum StackStyle: String, CaseIterable, Sendable {
    /// A floating pill near the top of the zone. Windows fill the whole zone.
    case pill
    /// A strip of tabs along the top of the zone. While the zone holds two or more windows, they sit
    /// directly below the strip, so it never covers a title bar.
    case tabBar
}

/// The frame a stacked window takes in its zone. Every place that computes or matches a stacked
/// window's frame goes through here, so the tab bar's inset is the same for placement, switching,
/// linked resizing, auto-join, keyboard moves and spans. Rectangles use Accessibility coordinates
/// (origin at the top-left of the main display, y grows downwards).
enum StackFrames {
    /// Height of the tab bar strip in points. Fixed, so the stack's windows do not move when the
    /// pill's size setting changes.
    static let tabBarHeight: CGFloat = 30
    /// A zone shorter than this keeps its full height for its windows; the strip would take too much.
    static let minimumInsetZoneHeight: CGFloat = 4 * tabBarHeight

    /// How far a stacked window's top edge sits below its zone's top edge.
    static func topInset(zone: CGRect, style: StackStyle, members: Int) -> CGFloat {
        guard style == .tabBar, members >= 2, zone.height >= minimumInsetZoneHeight else { return 0 }
        return tabBarHeight
    }

    /// The frame for a window in a zone that holds `members` windows (counting this one).
    static func windowFrame(zone: CGRect, style: StackStyle, members: Int) -> CGRect {
        let inset = topInset(zone: zone, style: style, members: members)
        return CGRect(x: zone.minX, y: zone.minY + inset, width: zone.width, height: zone.height - inset)
    }

    /// Where the tab bar strip is drawn: the full width of the zone, flush with its top edge.
    static func tabBarFrame(zone: CGRect) -> CGRect {
        CGRect(x: zone.minX, y: zone.minY, width: zone.width, height: min(tabBarHeight, zone.height))
    }

    /// Where a window that keeps its own size goes when it should be at `target` (a stacked window's
    /// frame in `zone`): lined up with the target's top-left corner and kept on the display. Below a tab
    /// bar its top never rises above the target's top, so the strip never covers its title bar; a
    /// window too tall for the space reaches past the bottom of the display instead.
    static func keptSizeFrame(size: CGSize, target: CGRect, zone: CGRect, on display: WindowDisplay) -> CGRect {
        var frame = display.reachableFrame(size: size, near: target.origin)
        // The zone's top (or the strip's bottom) is a hard limit: a window too tall for a zone near the
        // bottom of the screen reaches past the bottom (behind the Dock) instead of being pushed up over
        // the zone above it.
        _ = zone
        frame.origin.y = max(frame.minY, target.minY)
        return frame
    }

    /// How much further in than it has to a window behind the one in front goes (`tucked`), as a share of its room.
    static let tuck: CGFloat = 1 / 6

    /// Where a window behind the one in front goes while a line is dragged, so that it doesn't stick out of its room (`target`). Each side
    /// that has to come in from where it was asked to be last (`last`) goes a little further in than that. So its app isn't asked at every
    /// step: several stacked windows that all draw at once take the processor away from the ones one can see. Nil while it lies inside.
    /// Never smaller than `least`, unless its room is.
    static func tucked(_ last: CGRect, into target: CGRect, least: CGSize) -> CGRect? {
        guard !target.insetBy(dx: -0.5, dy: -0.5).contains(last) else { return nil }
        func reserve(_ room: CGFloat, _ least: CGFloat) -> CGFloat { min((room * tuck).rounded(), max(0, room - least)) }
        let x = reserve(target.width, least.width), y = reserve(target.height, least.height)
        let left = last.minX < target.minX - 0.5 ? x : 0, right = last.maxX > target.maxX + 0.5 ? x : 0
        let top = last.minY < target.minY - 0.5 ? y : 0, bottom = last.maxY > target.maxY + 0.5 ? y : 0
        return CGRect(x: target.minX + left, y: target.minY + top, width: target.width - left - right, height: target.height - top - bottom)
    }

    /// True when `frame` is where Multisway puts a window in this zone, with or without the strip: filling
    /// it, or at its top-left corner (or the corner below the strip) at a size the app chose itself, as an
    /// app that sizes its windows in steps (a terminal's rows) or has a minimum size does. Such a window
    /// still belongs to the zone and moves when the strip comes or goes.
    static func isPlaced(_ frame: CGRect, zone: CGRect) -> Bool {
        let below = windowFrame(zone: zone, style: .tabBar, members: 2)
        if frame.matchesWindowFrame(zone) || frame.matchesWindowFrame(below) { return true }
        let corner = [zone.origin, below.origin].contains { abs(frame.minX - $0.x) <= 2 && abs(frame.minY - $0.y) <= 2 }
        // At the corner, and no more than its own small overshoot past the zone's far edges.
        return corner && frame.maxX <= zone.maxX + 2 && frame.width >= zone.width * 0.5 && frame.height >= 80
    }

    /// True when `frame` fills the zone, or the space below the strip, give or take an app's own size
    /// steps (`stepTolerance` short at most, never larger). Stricter than `isPlaced`: a window that merely
    /// sits at the zone's corner doesn't count. Used to adopt untracked windows when one is dropped.
    static func fills(_ frame: CGRect, zone: CGRect, stepTolerance: CGFloat = 32) -> Bool {
        let below = windowFrame(zone: zone, style: .tabBar, members: 2)
        return frame.approximates(zone, stepTolerance: stepTolerance) || frame.approximates(below, stepTolerance: stepTolerance)
    }

    /// True when `frame` is where a window of this zone's stack would be, with or without the strip.
    /// Auto-join uses this: a window that fills the zone, or the space below the strip, belongs to it.
    static func matchesZone(_ frame: CGRect, zone: CGRect, style: StackStyle) -> Bool {
        if frame.matchesWindowFrame(zone) { return true }
        return style == .tabBar && frame.matchesWindowFrame(windowFrame(zone: zone, style: style, members: 2))
    }

    /// The share of a window's area that has to lie inside its zone for the window to count as in it.
    static let inZoneShare: CGFloat = 0.7

    /// True when a window at `frame` still belongs to the zone `zone` (the whole zone): at least
    /// `inZoneShare` of it lies inside. A window a few points off the corner, a little wider than the zone
    /// (an app's minimum width), or reaching under the Dock is still in it; a window maximized over the
    /// display, or moved mostly somewhere else, is not.
    static func isInZone(_ frame: CGRect, zone: CGRect) -> Bool {
        guard frame.width > 0, frame.height > 0, !zone.isEmpty else { return false }
        let overlap = frame.intersection(zone)
        return !overlap.isNull && overlap.width * overlap.height >= inZoneShare * frame.width * frame.height
    }

    /// True when a window at `frame` is really somewhere else than in `zone`: it fills the display (`usable`, maximized
    /// over the zone), or the two share less than `inZoneShare` of the smaller one. A window in its zone isn't, nor
    /// is one that is larger than its zone (its app's minimum size) and still covers it.
    static func isElsewhere(_ frame: CGRect, zone: CGRect, usable: CGRect?) -> Bool {
        guard frame.width > 0, frame.height > 0, !zone.isEmpty, !isInZone(frame, zone: zone) else { return false }
        if let usable, MaximizedStacks.fillsScreen(frame, usable: usable) { return true }
        let overlap = frame.intersection(zone)
        guard !overlap.isNull else { return true }
        return overlap.width * overlap.height < inZoneShare * min(frame.width * frame.height, zone.width * zone.height)
    }

    /// How long a window dragged out of a zone is remembered for `rejoinsMerge`.
    static let rejoinLimit: Double = 600

    /// Whether a window the user dragged out of a zone (its keys, `left`) `age` seconds ago rejoins when zones
    /// `merged` (keys) combine into one at `mergedFrame`: the zone it left is one of them, and it lies mostly
    /// inside the merged zone (`isInZone`), as a window dragged from a split-off half back into the other half
    /// does. A window dragged anywhere else, or long ago, is left where it is.
    static func rejoinsMerge(left: [String], merged: [String], frame: CGRect, mergedFrame: CGRect, age: Double) -> Bool {
        age >= 0 && age <= rejoinLimit && !left.isEmpty && left.allSatisfy(merged.contains)
            && isInZone(frame, zone: mergedFrame)
    }

    /// A dimension counts as made smaller when it is at most this share of both the frame the window was
    /// placed at and its zone. A half tile is 0.5; the Dock (57 pt), the tab bar strip (30 pt) and an app's
    /// size steps are far above it.
    static let leaveShare: CGFloat = 0.75
    /// …and when it lost at least this much.
    static let leaveShrink: CGFloat = 80

    /// Whether a window now at `observed` was made clearly smaller than the frame it was placed at (`placed`)
    /// and than its zone (`zone`), in width or in height. A window at its known `maximum` in that dimension
    /// is not: its size is its app's limit.
    static func leavesByShrinking(_ observed: CGRect, placed: CGRect, zone: CGRect, maximum: CGSize) -> Bool {
        func shrank(_ now: CGFloat, _ before: CGFloat, _ room: CGFloat, _ most: CGFloat) -> Bool {
            now <= leaveShare * before && before - now >= leaveShrink && now <= leaveShare * room && now < most - 2
        }
        return shrank(observed.width, placed.width, zone.width, maximum.width)
            || shrank(observed.height, placed.height, zone.height, maximum.height)
    }

    /// Whether a window in its zone at `frame` should be fitted again to `goal` (the frame Multisway asks
    /// for): it isn't there, give or take an app's size steps, or it reaches past the usable area of its
    /// display (under the Dock, or off its side).
    static func needsRefit(_ frame: CGRect, goal: CGRect, usable: CGRect) -> Bool {
        overflows(frame, usable: usable) || !frame.approximates(goal)
    }

    /// Whether a stack's refit should ask the window at `frame` for `goal`: it is in its zone (`zone`, the
    /// whole zone), and not where it should be or past the usable area. Windows that drifted (a few points
    /// off the corner, a size the app applied late) are fitted again; windows elsewhere are left alone.
    static func shouldRefit(_ frame: CGRect, goal: CGRect, zone: CGRect, usable: CGRect) -> Bool {
        isInZone(frame, zone: zone) && needsRefit(frame, goal: goal, usable: usable)
    }

    /// True when `frame` reaches more than 2 pt past the bottom or the right of `usable`.
    static func overflows(_ frame: CGRect, usable: CGRect) -> Bool {
        frame.maxY > usable.maxY + 2 || frame.maxX > usable.maxX + 2
    }

    /// Where a window at `observed` waits while it takes `target`'s size, when it should not take it in
    /// place: it reaches past `usable` (under the Dock), or it would once moved to `target` at its present
    /// size. Nil when neither is so, or when `target` itself reaches past.
    ///
    /// The waiting place is as close to `target` as it can be while the window lies inside `usable` both
    /// at its present size and at the new one. Chromium windows that reach past the visible part of their
    /// screen refuse to shrink where they are (Edge at 607,69 1193x1072 kept that size when asked for
    /// 1043, with AX result 0) and take the size once inside; and a window moved down to below the tab bar
    /// strip before its shrink has landed ends up reaching past.
    static func stagingOrigin(observed: CGRect, target: CGRect, usable: CGRect) -> CGPoint? {
        guard !overflows(target, usable: usable) else { return nil }
        let atTarget = CGRect(origin: target.origin, size: observed.size)
        guard overflows(observed, usable: usable) || overflows(atTarget, usable: usable) else { return nil }
        return insideOrigin(from: observed.size, to: target, usable: usable)
    }

    /// As close to `target` as a window can be while it lies inside `usable` both at its present size and at the new one.
    static func insideOrigin(from size: CGSize, to target: CGRect, usable: CGRect) -> CGPoint {
        CGPoint(x: max(usable.minX, min(target.minX, usable.maxX - max(size.width, target.width))),
                y: max(usable.minY, min(target.minY, usable.maxY - max(size.height, target.height))))
    }

    /// A smaller size to ask for when an app that sizes its windows in steps rounded `asked` up to
    /// `obtained` (Terminal rounds to the nearest row: 1073 gives 1078). Each dimension that came out
    /// more than 2 pt and at most `stepTolerance` too large, and changed from `before` (its size before it
    /// was asked: a window that hasn't applied the size yet isn't rounding), is asked for as much less
    /// again, and 1 pt more, so the app rounds down instead. Nil when no dimension came out that way.
    static func steppedDown(asked: CGSize, obtained: CGSize, before: CGSize, stepTolerance: CGFloat = 32) -> CGSize? {
        func smaller(_ asked: CGFloat, _ obtained: CGFloat, _ before: CGFloat) -> CGFloat {
            let over = obtained - asked
            return over > 2 && over <= stepTolerance && abs(obtained - before) > 2 ? asked - over - 1 : asked
        }
        let size = CGSize(width: smaller(asked.width, obtained.width, before.width),
                          height: smaller(asked.height, obtained.height, before.height))
        return size == asked ? nil : size
    }
}

/// What a size an app gave back teaches about its minimum, one dimension at a time.
///
/// A window that comes out much larger than asked has a minimum. One that comes out a little larger may
/// only be rounding to its own size steps: Terminal rounds to the nearest row, up as often as down, so
/// 1100 gives 1104 and 1043 gives 1039. Learning 1104 as a minimum kept that window at 1104 when the
/// Dock came back, or when the tab bar strip moved it 30 pt down, and it reached under the Dock.
enum SizeMinimum {
    /// A small overshoot not yet known to be a minimum.
    struct Overshoot: Equatable, Sendable {
        var requested: CGFloat
        var obtained: CGFloat
    }

    enum Lesson: Equatable, Sendable {
        /// Nothing about a minimum (the window took the size, or came out smaller).
        case none
        /// The app's minimum in this dimension.
        case minimum(CGFloat)
        /// A small overshoot: remembered, never used as a minimum by itself.
        case overshoot(Overshoot)
    }

    /// `obtained` for `requested`, with the small overshoot remembered from before (`earlier`). An
    /// overshoot of more than `stepTolerance` is a minimum. A smaller one becomes a minimum only when the
    /// app gives the same size again when asked for less, and more than half a step less than that size:
    /// an app rounding to the nearest step (up to `stepTolerance`) would have gone down by then. Two asks
    /// within one row (1101 and 1098 both give Terminal 1104) teach nothing.
    static func learn(requested: CGFloat, obtained: CGFloat, earlier: Overshoot?, stepTolerance: CGFloat = 32) -> Lesson {
        guard obtained > requested + 2 else { return .none }
        if obtained - requested > stepTolerance { return .minimum(obtained) }
        if let earlier, requested < earlier.requested - 2, abs(obtained - earlier.obtained) <= 2,
           obtained - requested > stepTolerance / 2 { return .minimum(obtained) }
        return .overshoot(Overshoot(requested: requested, obtained: obtained))
    }
}

/// What a membership check made of a window it found somewhere other than its member frame.
enum StackReconcile: Equatable, Sendable {
    /// It is where its stack put it.
    case inPlace
    /// It sits in its zone at a frame of its own (an app's minimum or size steps, a nudge, a late or
    /// refused resize): it stays a member, and its frame is taken as it is.
    case keptInZone
    /// It is mostly outside its zone, and nobody dragged it there: it stays a member, out of rotation
    /// until it comes back or is chosen again.
    case outOfRotation
    /// The user dragged it out of its zone: it leaves its stack.
    case removed
    /// Something besides Multisway made it clearly smaller than its zone, in its zone (another tiler, macOS
    /// tiling, the user resizing it): it leaves its stack and stays where it is.
    case madeSmaller
}

/// Resizing a window by dragging anywhere inside it (the "hold to move" keys plus the right mouse
/// button). The window is divided into thirds each way: a grab in the left third moves the left edge,
/// the right third the right edge, the middle third neither; the same vertically. A grab in the very
/// middle resizes from the bottom-right corner.
struct PointerResize: Equatable, Sendable {
    struct Edges: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let left = Edges(rawValue: 1)
        static let right = Edges(rawValue: 2)
        static let top = Edges(rawValue: 4)
        static let bottom = Edges(rawValue: 8)
    }

    static let minimumSize = CGSize(width: 120, height: 80)

    let start: CGPoint
    let frame: CGRect
    let edges: Edges

    init(start: CGPoint, frame: CGRect) {
        self.start = start
        self.frame = frame
        var edges: Edges = []
        let column = (start.x - frame.minX) / max(frame.width, 1)
        let row = (start.y - frame.minY) / max(frame.height, 1)
        if column < 1.0 / 3 { edges.insert(.left) } else if column > 2.0 / 3 { edges.insert(.right) }
        if row < 1.0 / 3 { edges.insert(.top) } else if row > 2.0 / 3 { edges.insert(.bottom) }
        self.edges = edges.isEmpty ? [.right, .bottom] : edges
    }

    /// The frame of a window that kept a size of its own instead: the edges that weren't dragged stay where they were.
    func frame(of size: CGSize) -> CGRect {
        CGRect(x: edges.contains(.left) ? frame.maxX - size.width : frame.minX,
               y: edges.contains(.top) ? frame.maxY - size.height : frame.minY, width: size.width, height: size.height)
    }

    /// The frame for the pointer at `point`, keeping the opposite edges fixed and never going below
    /// `minimum`. With `bounds`, moving edges stop at the display's usable area.
    func resizedFrame(at point: CGPoint, minimum: CGSize = minimumSize, within bounds: CGRect? = nil) -> CGRect {
        let dx = point.x - start.x
        let dy = point.y - start.y
        var minX = frame.minX, maxX = frame.maxX, minY = frame.minY, maxY = frame.maxY
        if edges.contains(.left) {
            minX = min(frame.minX + dx, maxX - minimum.width)
            if let bounds { minX = max(minX, min(bounds.minX, frame.minX)) }
        }
        if edges.contains(.right) {
            maxX = max(frame.maxX + dx, minX + minimum.width)
            if let bounds { maxX = min(maxX, max(bounds.maxX, frame.maxX)) }
        }
        if edges.contains(.top) {
            minY = min(frame.minY + dy, maxY - minimum.height)
            if let bounds { minY = max(minY, min(bounds.minY, frame.minY)) }
        }
        if edges.contains(.bottom) {
            maxY = max(frame.maxY + dy, minY + minimum.height)
            if let bounds { maxY = min(maxY, max(bounds.maxY, frame.maxY)) }
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

/// Hit testing along a strip of equally sized tabs (the pill, the tab bar), and the spring-loading delay
/// for files dragged over them.
enum TabStrip {
    /// Which of `count` tabs, each `step` long and the first starting at `start`, lies at `position`
    /// along the strip; nil before the first or after the last.
    static func index(at position: CGFloat, start: CGFloat, step: CGFloat, count: Int) -> Int? {
        guard count > 0, step > 0, position >= start else { return nil }
        let index = Int(((position - start) / step).rounded(.down))
        return index < count ? index : nil
    }

    /// What a drag over the tabs carries.
    enum DragContent: Equatable, Sendable {
        /// Files on disk: a tab whose app can open them takes them.
        case files
        /// A picture out of a web page, or a file its app writes only where it is dropped (a file promise). There is
        /// nothing a tab could open, so none takes it. Resting on a tab still brings its window forward, and the drag
        /// goes on into that window.
        case passingThrough
        case nothing
    }

    /// The pasteboard types of drags that only pass through. Browsers put the picture itself and a file promise on the
    /// pasteboard, never a file. Links and text carry none of these, so the tabs don't react to them.
    static let passingTypes = ["public.tiff", "public.png", "public.jpeg",
                               "com.apple.pasteboard.promised-file-url", "com.apple.pasteboard.promised-file-content-type",
                               "com.apple.NSFilePromiseItemMetaData", "Apple files promise pasteboard type"]

    static func content(files: Int, types: [String]) -> DragContent {
        if files > 0 { return .files }
        return types.contains(where: passingTypes.contains) ? .passingThrough : .nothing
    }

    /// Whether a tab shows its ×. The tab being dragged out has none, and while one is dragged none comes up under
    /// the pointer. `always` is the setting Close buttons: Always; a finger's touch shows every one as well.
    static func showsClose(always: Bool, hovered: Bool, isLifted: Bool, anyLifted: Bool) -> Bool {
        if isLifted { return false }
        return always || (hovered && !anyLifted)
    }

    /// How long a drag rests on a tab before its window is raised: the system's spring-loading delay
    /// (`com.apple.springing.delay`, set in System Settings → Accessibility → Pointer Control) when it
    /// is set, else half a second, kept between 0.2 and 1.5 s.
    static func springDelay(_ stored: Double?) -> Double {
        guard let stored, stored > 0, stored.isFinite else { return 0.5 }
        return min(max(stored, 0.2), 1.5)
    }
}

/// Tells, during a divider drag, a window at its minimum size from one that is only slow. Drag steps don't
/// wait for windows, so each step reports the size the window has now and the size just asked. A window that
/// stays at one size while every ask is smaller, for longer than it takes to answer (`wait`), is at its
/// minimum in that dimension. Any change of size, or an ask that isn't smaller, starts over. A pause of up to
/// `rest` doesn't: while the pointer rests, the last ask stands and the window has all that time to take it.
/// When the drag ends, the window is looked at once more, and again at `decision` if it is still asked for
/// less: the divider goes back as soon as the window has held long enough, counted from the drag, not from the
/// release.
///
/// How long a window takes to answer is timed from its own changes of size, from the oldest ask it hadn't
/// answered that the new size answers (lies between the old size and the new one): a window that applies
/// every size in turn, half a second late, and one that waits half a second and then jumps to the newest size,
/// are both timed at half a second. Asks it refused (below a minimum) are never between, so they time nothing.
/// Most apps answer within a step and are believed after `quickest`; a slow one (Edge took about half a
/// second), or one not timed yet, after up to `confirm`. The timings outlast a drag (`restart`), so the next
/// drag already knows the window.
struct DragSizeWatch: Equatable, Sendable {
    /// The longest wait: for a window whose answers haven't been timed, or that answers slowly.
    static let confirm: Double = 1.2
    /// The shortest wait, for a window that answers within a step.
    static let quickest: Double = 0.3
    /// The wait is this many times the slowest answer timed.
    static let margin: Double = 4
    /// Answers timed in this long count; at least `timedAnswers` of them before any is trusted.
    static let memory: Double = 120
    static let timedAnswers = 3
    /// Longer than this between two looks: an answer can't be timed across it.
    static let gap: Double = 1.0
    /// Larger than asked by at most this, a window may only be rounding to its own steps (a terminal's rows
    /// or columns, 1043 asked and 1048 taken): never a minimum, however long it stays. The clock still starts
    /// at 2 pt, so a window at its minimum is found once the asks pass this.
    static let rounding: CGFloat = 16
    /// A pause up to this long keeps the clock of a window that kept its size; a longer one starts over (it may
    /// span two drags). Longer than the looks after a drag take (`WindowController.decisionLimit`).
    static let rest: Double = 4

    struct Ask: Equatable, Sendable {
        var time: Double
        var size: CGSize
    }

    struct Answer: Equatable, Sendable {
        var time: Double
        var took: Double
    }

    private(set) var size: CGSize
    private(set) var changed: Double
    private(set) var smallerWidthSince: Double?
    private(set) var smallerHeightSince: Double?
    private(set) var last: Double
    private(set) var asks: [Ask] = []
    /// The size asked at the last look.
    private(set) var lastAsked: CGSize?
    /// Asks made up to this time are answered, or overtaken by a newer one the window took.
    private(set) var answeredUntil = -Double.infinity
    private(set) var answers: [Answer] = []

    init(size: CGSize, at time: Double) {
        self.size = size
        changed = time
        last = time
    }

    /// Starts over at `size` (a new drag, or a minimum just found), keeping what the window's answers took.
    mutating func restart(size: CGSize, at time: Double) {
        self.size = size
        changed = time
        last = time
        smallerWidthSince = nil
        smallerHeightSince = nil
        asks.removeAll()
        lastAsked = nil
        answeredUntil = time
    }

    /// How many answers count at `time`, and the slowest of them (for the log).
    func timing(at time: Double) -> (count: Int, slowest: Double?) {
        let timed = answers.filter { time - $0.time <= Self.memory }
        return (timed.count, timed.map(\.took).max())
    }

    /// How long a size must hold under smaller asks to be the window's minimum.
    func wait(at time: Double) -> Double {
        let timed = answers.filter { time - $0.time <= Self.memory }
        guard timed.count >= Self.timedAnswers, let slowest = timed.map(\.took).max() else { return Self.confirm }
        return min(Self.confirm, max(Self.quickest, Self.margin * slowest))
    }

    /// When the window, asked for less and unchanged since, will have held long enough to be at its minimum if it
    /// still hasn't changed by then; nil when nothing smaller is asked.
    func decision(at time: Double) -> Double? {
        guard let lastAsked else { return nil }
        var starts: [Double] = []
        if let since = smallerWidthSince, size.width - lastAsked.width > Self.rounding { starts.append(max(since, changed)) }
        if let since = smallerHeightSince, size.height - lastAsked.height > Self.rounding { starts.append(max(since, changed)) }
        return starts.min().map { $0 + wait(at: time) }
    }

    /// The minimum it has shown, when confirmed: the dimension(s) it wouldn't go below, the other one 0.
    /// `rest`: the longest pause that keeps the clock (the looks after a drag pass infinity: the watch they use
    /// was taken from that drag when it ended).
    mutating func observe(_ now: CGSize, asked: CGSize, at time: Double, rest: Double = Self.rest) -> CGSize? {
        let widthMoved = abs(now.width - size.width) > 2, heightMoved = abs(now.height - size.height) > 2
        if time - last > rest {
            restart(size: now, at: time)
        } else if time - last > Self.gap {
            // A pause (the pointer rested, or the drag ended): what an answer took can't be told across it, so the
            // asks are forgotten. A window that kept its size all along keeps its clock.
            asks.removeAll()
            answeredUntil = time
            if widthMoved || heightMoved {
                size = now
                changed = time
                smallerWidthSince = nil
                smallerHeightSince = nil
            }
        } else if widthMoved || heightMoved {
            timeAnswer(from: size, to: now, at: time, width: widthMoved, height: heightMoved)
            // The asks stay: a slow window's next size answers one of them.
            size = now
            changed = time
            smallerWidthSince = nil
            smallerHeightSince = nil
        }
        last = time
        smallerWidthSince = asked.width < size.width - 2 ? (smallerWidthSince ?? time) : nil
        smallerHeightSince = asked.height < size.height - 2 ? (smallerHeightSince ?? time) : nil
        // Already at the size asked: nothing is waiting for an answer.
        if abs(asked.width - now.width) <= 2, abs(asked.height - now.height) <= 2 { answeredUntil = time }
        asks.append(Ask(time: time, size: asked))
        asks.removeAll { time - $0.time > Self.confirm + Self.gap }
        lastAsked = asked
        let wait = wait(at: time)
        func held(_ since: Double?, over: CGFloat) -> Bool {
            over > Self.rounding && since.map { time - max($0, changed) >= wait } ?? false
        }
        let width = held(smallerWidthSince, over: size.width - asked.width)
        let height = held(smallerHeightSince, over: size.height - asked.height)
        guard width || height else { return nil }
        return CGSize(width: width ? size.width : 0, height: height ? size.height : 0)
    }

    /// The window went from `old` to `new`: the oldest unanswered ask between the two (from just past `old` to
    /// `new`, in each dimension that moved) says how long it took. It and every older ask count as answered from
    /// then on, up to the oldest one at `new` itself when there is one.
    private mutating func timeAnswer(from old: CGSize, to new: CGSize, at time: Double, width: Bool, height: Bool) {
        func between(_ value: CGFloat, _ old: CGFloat, _ new: CGFloat) -> Bool {
            new < old ? value >= new - 2 && value < old - 2 : value <= new + 2 && value > old + 2
        }
        let waiting = asks.filter {
            $0.time > answeredUntil && (!width || between($0.size.width, old.width, new.width))
                && (!height || between($0.size.height, old.height, new.height))
        }
        guard let oldest = waiting.first else { return }
        answers.append(Answer(time: time, took: time - oldest.time))
        answers.removeAll { time - $0.time > Self.memory }
        if answers.count > 512 { answers.removeFirst(answers.count - 512) }
        let taken = waiting.first {
            (!width || abs($0.size.width - new.width) <= 2) && (!height || abs($0.size.height - new.height) <= 2)
        }
        answeredUntil = (taken ?? oldest).time
    }
}
