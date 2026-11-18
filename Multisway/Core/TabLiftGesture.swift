import CoreGraphics

/// A press on a stack's tab bar or pill: whether it is a click, moves the pill, or lifts an app's window
/// out of the stack to drop it in another zone. A lift needs a deliberate pull, so a twitch during a
/// click stays a click:
/// - an app entry (a tab in the tab bar, or an app's cell in the pill: icon, title and the space around
///   them) lifts its window once the pointer has gone `entryLift` from where it was pressed;
/// - the rest of the pill (the end with the close and style buttons, the first few points at the other
///   end, its edges and padding) is its grip: it moves the pill once the pointer has gone `gripMove`,
///   and never lifts.
/// A lift lasts until the button is released; Escape cancels it. Points share one coordinate space.
struct TabLiftGesture: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case entry
        case grip
    }

    enum Phase: Equatable, Sendable {
        case pending
        case movingPill
        case lifted
        case cancelled
    }

    /// What letting go of the button means.
    enum Release: Equatable, Sendable {
        /// Still within the threshold: the normal click (select the window, or the button's action).
        case click
        /// The pill was moved: remember its new place, and suppress the click.
        case pillMoved
        /// A lifted window: drop it where the pointer is (no zone there, or the source zone, cancels).
        case drop
        /// Cancelled with Escape: nothing happens, and the click is suppressed.
        case nothing
    }

    static let entryLift: CGFloat = 24
    static let gripMove: CGFloat = 4
    /// The pill's end without the buttons (left, or top when docked upright) is a grip too, over this
    /// share of the pill's length but at least `endGripMinimum`, so a short pill can still be moved from
    /// there. Nothing is drawn for it: the first icon keeps its place.
    static let endGripFraction: CGFloat = 0.03
    static let endGripMinimum: CGFloat = 8

    static func endGrip(length: CGFloat) -> CGFloat {
        max(endGripMinimum, length * endGripFraction)
    }

    /// What a press on the pill is: `along` is how far from the end without the buttons it landed,
    /// `length` the pill's length, `onEntry` whether that spot is in an app's cell.
    static func pillSource(along: CGFloat, length: CGFloat, onEntry: Bool) -> Source {
        onEntry && along >= endGrip(length: length) ? .entry : .grip
    }

    let source: Source
    let press: CGPoint
    private(set) var phase: Phase = .pending

    init(source: Source, press: CGPoint) {
        self.source = source
        self.press = press
    }

    @discardableResult
    mutating func update(pointer: CGPoint) -> Phase {
        guard phase == .pending else { return phase }
        let travel = hypot(pointer.x - press.x, pointer.y - press.y)
        switch source {
        case .entry: if travel >= Self.entryLift { phase = .lifted }
        case .grip: if travel >= Self.gripMove { phase = .movingPill }
        }
        return phase
    }

    /// Escape: a lift (or a press that might become one) ends without doing anything.
    mutating func cancel() {
        phase = .cancelled
    }

    var release: Release {
        switch phase {
        case .pending: return .click
        case .movingPill: return .pillMoved
        case .lifted: return .drop
        case .cancelled: return .nothing
        }
    }

    /// Where a lifted window goes when it is dropped over `target` (the zone or span picked at the
    /// pointer): nowhere when there is no zone there, or when it is the window's own zone.
    static func destination<Zone: Equatable>(_ target: Zone?, source: Zone) -> Zone? {
        guard let target, target != source else { return nil }
        return target
    }
}
