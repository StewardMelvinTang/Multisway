import CoreGraphics

/// A press on a stack's tab bar or pill: whether it is a click, moves the pill, or lifts an app's window
/// out of the stack to drop it in another zone. A lift needs a deliberate pull, so a twitch during a
/// click stays a click:
/// - an app entry (a tab in the tab bar, or an app's cell in the pill: icon, title and the space around
///   them) lifts its window once the pointer has gone `entryLift` from where it was pressed;
/// - the rest of the pill (the end with the close and style buttons, the first few points at the other
///   end, its edges and padding) is its grip: it moves the pill once the pointer has gone `gripMove`,
///   and never lifts.
/// A lift lasts until the button is released; Escape cancels it. Like a browser tab dragged back into its
/// tab bar, bringing a lifted entry back over its own tab bar or pill (`home`) undoes the lift while the
/// button is still down: it is docked, and letting go there does nothing. Pulling it out again lifts it
/// again, `entryLift` past the last point over `home`. Points share one coordinate space.
struct TabLiftGesture: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case entry
        case grip
    }

    enum Phase: Equatable, Sendable {
        case pending
        case movingPill
        case lifted
        /// A lifted entry brought back over `home`: no lift, and no click.
        case docked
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
        /// Cancelled with Escape, or a lift brought back home: nothing happens, and the click is suppressed.
        case nothing
    }

    static let entryLift: CGFloat = 24
    static let gripMove: CGFloat = 4
    /// The pill's end without the buttons (left, or top when docked upright) is a grip too, over this
    /// share of the pill's length but at least `endGripMinimum`, so a short pill can still be moved from
    /// there. Nothing is drawn for it: the first icon keeps its place.
    static let endGripFraction: CGFloat = 0.03
    static let endGripMinimum: CGFloat = 8
    /// How far around `home` still counts as over it.
    static let homeTolerance: CGFloat = 6

    static func endGrip(length: CGFloat) -> CGFloat {
        max(endGripMinimum, length * endGripFraction)
    }

    /// What a press on the pill is: `along` is how far from the end without the buttons it landed,
    /// `length` the pill's length, `onEntry` whether that spot is in an app's cell.
    /// `minimumGrip`: a finger's grip is at least a finger wide (`TouchPill.target`), even over the first app.
    static func pillSource(along: CGFloat, length: CGFloat, onEntry: Bool, minimumGrip: CGFloat = 0) -> Source {
        onEntry && along >= max(endGrip(length: length), minimumGrip) ? .entry : .grip
    }

    let source: Source
    let press: CGPoint
    /// The tab bar or pill the entry belongs to, as it was when pressed (an expanded pill keeps that
    /// frame even if it collapses during the drag). Nil: there is nothing to drag back to.
    let home: CGRect?
    private(set) var phase: Phase = .pending
    /// A lift is only undone over `home` after the pointer has been outside it, so a pull along the tab
    /// bar still lifts.
    private var leftHome = false
    /// While docked: the last point over `home`, from which a new pull is measured.
    private var dockedAt: CGPoint?

    init(source: Source, press: CGPoint, home: CGRect? = nil) {
        self.source = source
        self.press = press
        self.home = home
    }

    /// Whether `pointer` is over `home`, with `homeTolerance` around it.
    func isHome(_ pointer: CGPoint) -> Bool {
        home?.insetBy(dx: -Self.homeTolerance, dy: -Self.homeTolerance).contains(pointer) ?? false
    }

    @discardableResult
    mutating func update(pointer: CGPoint) -> Phase {
        switch phase {
        case .pending:
            let travel = hypot(pointer.x - press.x, pointer.y - press.y)
            switch source {
            case .entry:
                if travel >= Self.entryLift {
                    phase = .lifted
                    leftHome = !isHome(pointer)
                }
            case .grip: if travel >= Self.gripMove { phase = .movingPill }
            }
        case .lifted:
            if !isHome(pointer) {
                leftHome = true
            } else if leftHome {
                phase = .docked
                dockedAt = pointer
            }
        case .docked:
            if isHome(pointer) {
                dockedAt = pointer
            } else if let dockedAt, hypot(pointer.x - dockedAt.x, pointer.y - dockedAt.y) >= Self.entryLift {
                phase = .lifted
                self.dockedAt = nil
            }
        case .movingPill, .cancelled:
            break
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
        case .docked, .cancelled: return .nothing
        }
    }

    /// Where a lifted window goes when it is dropped over `target` (the zone or span picked at the
    /// pointer): nowhere when there is no zone there, or when it is the window's own zone.
    static func destination<Zone: Equatable>(_ target: Zone?, source: Zone) -> Zone? {
        guard let target, target != source else { return nil }
        return target
    }

    // MARK: Leaving every zone

    /// Dropped close to a line between two zones (or where lines cross), a lifted window leaves its stack and
    /// zone altogether: it becomes a window of its own where it was dropped, as a window dragged out of its
    /// zone by its title bar does. The band runs this far either side of each line; a finger gets more.
    static let boundaryBand: CGFloat = 27
    static let boundaryBandByFinger: CGFloat = 36
    /// In a narrow zone the band takes at most this share of the zone's width (or height), so most of the
    /// zone still picks it.
    static let boundaryBandShare: CGFloat = 0.17

    /// A line between zones, whole: vertical at `position` from `start` to `end` (top to bottom), or
    /// horizontal at `position` from `start` to `end` (left to right). Where several zones meet along it,
    /// their edges make one line.
    struct ZoneBoundary: Equatable, Sendable {
        let vertical: Bool
        let position: CGFloat
        let start: CGFloat
        let end: CGFloat
    }

    /// The lines between zones that `point` lies within `band` of: none, one, or two where lines cross.
    /// `zones` are the frames of one display's zones (they tile `usable`). The display's own edges are no
    /// such line, and a layout of one zone has none.
    static func zoneBoundaries(near point: CGPoint, zones: [CGRect], usable: CGRect, band: CGFloat) -> [ZoneBoundary] {
        guard let zone = zones.first(where: { $0.contains(point) }) else { return [] }
        let across = min(band, zone.width * boundaryBandShare)
        let down = min(band, zone.height * boundaryBandShare)
        let edge: CGFloat = 0.5
        var found: [ZoneBoundary] = []
        if zone.minX > usable.minX + edge, point.x - zone.minX <= across {
            found.append(line(vertical: true, at: zone.minX, through: zone.minY..<zone.maxY, zones: zones))
        } else if zone.maxX < usable.maxX - edge, zone.maxX - point.x <= across {
            found.append(line(vertical: true, at: zone.maxX, through: zone.minY..<zone.maxY, zones: zones))
        }
        if zone.minY > usable.minY + edge, point.y - zone.minY <= down {
            found.append(line(vertical: false, at: zone.minY, through: zone.minX..<zone.maxX, zones: zones))
        } else if zone.maxY < usable.maxY - edge, zone.maxY - point.y <= down {
            found.append(line(vertical: false, at: zone.maxY, through: zone.minX..<zone.maxX, zones: zones))
        }
        return found
    }

    /// Whether `point` lies within `band` of a line between two zones.
    static func isNearZoneBoundary(_ point: CGPoint, zones: [CGRect], usable: CGRect, band: CGFloat) -> Bool {
        !zoneBoundaries(near: point, zones: zones, usable: usable, band: band).isEmpty
    }

    /// The whole line at `position` that the edge over `span` belongs to: every zone edge on it that meets
    /// the run, joined.
    private static func line(vertical: Bool, at position: CGFloat, through span: Range<CGFloat>,
                             zones: [CGRect]) -> ZoneBoundary {
        let edges = zones.compactMap { zone -> Range<CGFloat>? in
            let near = vertical ? min(abs(zone.minX - position), abs(zone.maxX - position))
                                : min(abs(zone.minY - position), abs(zone.maxY - position))
            guard near <= 0.5 else { return nil }
            return vertical ? zone.minY..<zone.maxY : zone.minX..<zone.maxX
        }.sorted { $0.lowerBound < $1.lowerBound }
        var start = span.lowerBound
        var end = span.upperBound
        var grew = true
        while grew {
            grew = false
            for run in edges where run.lowerBound <= end + 0.5 && run.upperBound >= start - 0.5 {
                if run.lowerBound < start { start = run.lowerBound; grew = true }
                if run.upperBound > end { end = run.upperBound; grew = true }
            }
        }
        return ZoneBoundary(vertical: vertical, position: position, start: start, end: end)
    }

    /// The frame a window freed at `point` takes: its own size (no bigger than `usable`), centred on the
    /// drop and moved just enough to lie wholly on the display.
    static func freeFrame(size: CGSize, at point: CGPoint, in usable: CGRect) -> CGRect {
        let width = min(size.width, usable.width)
        let height = min(size.height, usable.height)
        let x = min(max(point.x - width / 2, usable.minX), usable.maxX - width)
        let y = min(max(point.y - height / 2, usable.minY), usable.maxY - height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }
}
