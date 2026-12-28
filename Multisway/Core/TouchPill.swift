import CoreGraphics

/// The pill by touch: its sizes and timings, and when a pill that a finger opened shrinks again.
///
/// A finger tap on a collapsed pill only opens it, at touch size (`metrics` with `touch` 1). It stays open
/// while the pointer is elsewhere (a finger doesn't move it). It shrinks back to the mouse's size
/// `afterChoice` after an app on it is tapped, after `idle` with no touch on it, as soon as the mouse moves,
/// or when a tap somewhere else brings another app or window forward (`State.closes(forFocusOf:at:)`).
enum TouchPill {
    /// The height of the open pill (of each app's row when it is docked at a side).
    static let rowHeight: CGFloat = 44
    /// The smallest target for a finger: each app's ×, and the pill's own style and hide buttons.
    static let target: CGFloat = 36
    /// Each app's width on the open pill: its icon, part of its title and its × target.
    static let tabWidth: CGFloat = 176
    /// After a tap on an app, the pill stays open this long, then shrinks.
    static let afterChoice: Double = 1.0
    /// With no touch on the pill for this long, it shrinks.
    static let idle: Double = 4.0
    /// A touch on an app's button this soon after the touch that opened the pill is that same tap
    /// (the pill's background and the app's button can both see it).
    static let sameTap: Double = 0.35
    /// Two taps this close together are a double tap (macOS's own default for a double click).
    static let doubleTap: Double = 0.5
    /// A finger held still this long on an app opens its menu.
    static let longPress: Double = 0.5
    /// A finger moving this far is a drag, as with the mouse (the pill moves from 4 pt).
    static let dragDistance: CGFloat = 4
    /// After the pill's own action on a window (a choice, a drop, a ×, a menu item), its app coming forward or
    /// another of its windows taking focus is that action, not a tap elsewhere, for this long: the app confirms
    /// a switch within about 0.65 s, and Multisway's cover passes follow for 0.9 s after that.
    static let ownFocus: Double = 2.0
    /// A finger held still on an app can reach both the pill's long press and macOS's own long-press
    /// right-click: a second menu request this soon after the last one, or after its menu closed, is the same hold.
    static let oneHold: Double = 0.6

    struct Metrics: Equatable {
        /// The pill's height (horizontal), or each app's height (docked).
        var row: CGFloat
        /// Each app's width (horizontal).
        var tab: CGFloat
        /// The style button and the one that hides the pill: each takes a square of this size, or on a horizontal pill its
        /// whole height.
        var control: CGFloat

        /// How much of the pill's length the two take: one after the other at the end of a horizontal pill, side by side in a
        /// row below the tabs of a docked one.
        func controls(vertical: Bool) -> CGFloat { vertical ? control : 2 * control }
    }

    /// The pill's sizes at `expansion` (0 collapsed, 1 expanded) for a pill size `scale`. Collapsed is the
    /// same by mouse and by touch; expanded is the mouse's size, or the touch size as `touch` goes to 1.
    static func metrics(scale: CGFloat, expansion: CGFloat, touch: CGFloat) -> Metrics {
        let mouse = Metrics(row: (30 + 4 * expansion) * scale, tab: (30 + 100 * expansion) * scale,
                            control: 24 * scale * expansion)
        guard touch > 0 else { return mouse }
        // Never smaller than the mouse's expanded size (a large pill size setting).
        let finger = Metrics(row: (30 + (max(rowHeight / scale, 34) - 30) * expansion) * scale,
                             tab: (30 + (max(tabWidth / scale, 130) - 30) * expansion) * scale,
                             control: max(target, 24 * scale) * expansion)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * min(1, touch) }
        return Metrics(row: mix(mouse.row, finger.row), tab: mix(mouse.tab, finger.tab),
                       control: mix(mouse.control, finger.control))
    }

    /// Where the tabs lie in the pill, in its own coordinates (top-left). Drawing, clicks, file drops and each tab's ×
    /// all go by it.
    struct Tabs: Equatable {
        /// Along the pill: where the first tab starts, and the step from one to the next.
        var start: CGFloat
        var step: CGFloat
        /// Across the pill: where the tabs start, and their size.
        var side: CGFloat
        var across: CGFloat
    }

    /// The `count` tabs of a pill of `size`. They shrink to fit rather than scroll. The style and hide buttons follow
    /// the last tab (`buttons`). A horizontal pill is as high as its tabs; a docked (`vertical`) one is a little wider than
    /// they are, with the same room on both sides.
    static func tabs(in size: CGSize, vertical: Bool, count: Int, metrics: Metrics, scale: CGFloat) -> Tabs {
        let inset = 4 * scale
        let along = max(0, (vertical ? size.height : size.width) - metrics.controls(vertical: vertical) - 2 * inset)
        return Tabs(start: inset, step: min(vertical ? metrics.row : metrics.tab, along / CGFloat(max(1, count))),
                    side: vertical ? inset : 0, across: vertical ? size.width - 2 * inset : metrics.row)
    }

    /// Where the button for the other style and the one that hides the pill take clicks, in the pill's own coordinates
    /// (top-left). In a docked pill the pair is in the middle of its row.
    static func buttons(in size: CGSize, vertical: Bool, count: Int, metrics: Metrics, scale: CGFloat) -> (style: CGRect, hide: CGRect) {
        let tabs = tabs(in: size, vertical: vertical, count: count, metrics: metrics, scale: scale)
        let end = 2 * tabs.start + tabs.step * CGFloat(max(1, count)), side = metrics.control
        let style = vertical ? CGRect(x: size.width / 2 - side, y: end, width: side, height: side)
            : CGRect(x: end, y: 0, width: side, height: size.height)
        return (style, style.offsetBy(dx: side, dy: 0))
    }

    /// The side of an app's × target on the open pill, at the end of the app's `cell`, or nil without room for it. The
    /// app keeps as wide a target beside its ×, its icon included: over the icon, a tap meant for the app closed its
    /// window. Where many apps make a docked pill's rows low, the × is no higher than its row: over the next row, it
    /// closed that app's window.
    static func closeTarget(in cell: CGSize, scale: CGFloat) -> CGFloat? {
        cell.width >= 2 * target + 2 * scale ? min(target, cell.height) : nil
    }

    /// How much of the pill's end without the buttons moves the pill when a finger drags it: a finger's width, also over the
    /// first app. On an open pill it leaves that app, `step` long, three quarters of its room, so a finger can pull it out
    /// too: a docked pill's rows are hardly higher than a finger is wide, and its buttons make a second grip.
    static func endGrip(step: CGFloat, open: Bool) -> CGFloat {
        open ? min(target, step / 4) : target
    }

    /// Whether a pill opened by a finger stays open. Times are seconds on one clock (uptime).
    struct State: Equatable, Sendable {
        private(set) var isOpen = false
        private(set) var openedAt: Double?
        private(set) var lastTouch: Double = 0
        private(set) var closesAt: Double?
        /// A finger is down on the pill (a drag or a long press), or its menu is open: it doesn't shrink meanwhile.
        private(set) var pressing = false
        /// The apps the pill's own actions just brought forward, and when (`acted(on:at:)`). Kept when it shrinks:
        /// the app can come forward after a tap has opened the pill again.
        private(set) var own: [pid_t: Double] = [:]

        /// A finger tapped the pill while it wasn't open.
        mutating func open(at time: Double) {
            isOpen = true
            openedAt = time
            lastTouch = time
            closesAt = nil
            pressing = false
        }

        /// Any touch on the open pill: the idle time starts over.
        mutating func touched(at time: Double) {
            guard isOpen else { return }
            lastTouch = max(lastTouch, time)
        }

        mutating func pressBegan(at time: Double) {
            guard isOpen else { return }
            pressing = true
            touched(at: time)
        }

        mutating func pressEnded(at time: Double) {
            pressing = false
            touched(at: time)
        }

        /// An app on the open pill was tapped: it shrinks `afterChoice` later.
        mutating func chose(at time: Double) {
            guard isOpen else { return }
            touched(at: time)
            closesAt = time + afterChoice
        }

        /// The pill acted on a window of each of these apps (switched to it, dropped it in another zone, closed
        /// it, or ran a menu item on it): what comes forward of those apps for `ownFocus` is that action's.
        mutating func acted(on pids: Set<pid_t>, at time: Double) {
            own = own.filter { time - $0.value < ownFocus }
            for pid in pids { own[pid] = time }
        }

        /// App `pid` came forward, or another of its windows took focus. True when the open pill shrinks: it
        /// wasn't the pill's own doing (a tap somewhere else did it), and no finger is on the pill.
        func closes(forFocusOf pid: pid_t, at time: Double) -> Bool {
            guard isOpen, !pressing else { return false }
            return ownAction(pid, at: time) == nil
        }

        /// How long ago the pill's own action brought app `pid` forward, while that still counts; nil otherwise.
        func ownAction(_ pid: pid_t, at time: Double) -> Double? {
            guard let at = own[pid], time - at < ownFocus else { return nil }
            return max(0, time - at)
        }

        /// Shrunk: by the mouse, a timer, a tap elsewhere, or the pill going away.
        mutating func close() {
            let own = own
            self = State()
            self.own = own
        }

        /// The touch that opened the pill, seen again by an app's button.
        func isOpeningTap(at time: Double) -> Bool {
            guard isOpen, let openedAt else { return false }
            return time - openedAt < sameTap
        }

        /// Whether a × takes a finger's tap yet. The first tap of a double tap opened the pill, or showed the tabs' ×,
        /// and the second one can land on a × that has only just appeared there: it would close a window.
        func takesClose(at time: Double) -> Bool {
            guard isOpen, let openedAt else { return true }
            return time - openedAt >= doubleTap
        }

        /// When it shrinks unless touched again; nil while closed or while a finger is down.
        var deadline: Double? {
            guard isOpen, !pressing else { return nil }
            return min(closesAt ?? .infinity, lastTouch + idle)
        }

        func shouldClose(at time: Double) -> Bool {
            deadline.map { time >= $0 - 0.001 } ?? false
        }
    }

    /// One menu per hold: the tab menu is asked for by the pill's long press and by a right-click, which macOS
    /// also sends for a finger held still. The menu shows a moment after it is asked for.
    struct MenuGate: Equatable, Sendable {
        private(set) var isOpen = false
        private var last: Double?

        /// A menu was asked for: true when it may show (none is open, and the last one wasn't asked for or
        /// closed within `oneHold`).
        mutating func request(at time: Double) -> Bool {
            guard !isOpen, last.map({ time - $0 >= oneHold }) ?? true else { return false }
            last = time
            return true
        }

        mutating func opened() {
            isOpen = true
        }

        mutating func closed(at time: Double) {
            isOpen = false
            last = time
        }
    }
}
