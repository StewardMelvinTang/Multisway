import CoreGraphics

/// Tells the Dock showing only while the pointer is on it (another app turning Dock hiding off and on as the
/// pointer enters and leaves it) apart from a real change of the screens. Coordinates are the accessibility
/// ones: the main display's top-left corner is the origin and y grows downward.
enum DockReveal {
    enum Edge: String, Sendable {
        case bottom, left, right
    }

    /// The Dock showing over one display while Multisway keeps using the usable area from before.
    struct Hold: Equatable, Sendable {
        let display: String
        let edge: Edge
        /// Where the pointer is on the Dock: from the screen edge to the usable area, and `reach` beyond it.
        let strip: CGRect
    }

    /// The display whose usable area alone changed between `settled` and `live`, the one side that changed,
    /// and by how much the Dock-side inset grew (negative: it shrank). Nil when anything else changed: a display
    /// added, removed or moved, its frame, the menu bar (the top inset) or more than one side.
    static func insetChange(from settled: [WindowDisplay], to live: [WindowDisplay])
        -> (display: WindowDisplay, edge: Edge, change: CGFloat)? {
        guard settled.count == live.count,
              zip(settled, live).allSatisfy({ $0.id == $1.id && same($0.bounds, $1.bounds) }) else { return nil }
        let changed = zip(settled, live).filter { !same($0.usableBounds, $1.usableBounds) }
        guard changed.count == 1, let (old, new) = changed.first else { return nil }
        return insetChange(from: old.usableBounds, to: new.usableBounds).map { (new, $0.edge, $0.change) }
    }

    /// The one side other than the top whose inset changed between two usable areas of a display.
    static func insetChange(from old: CGRect, to new: CGRect) -> (edge: Edge, change: CGFloat)? {
        guard abs(old.minY - new.minY) <= tolerance else { return nil }
        let changes: [(Edge, CGFloat)] = [(.bottom, old.maxY - new.maxY), (.left, new.minX - old.minX),
                                          (.right, old.maxX - new.maxX)]
        let moved = changes.filter { abs($0.1) > tolerance }
        guard moved.count == 1, let (edge, change) = moved.first else { return nil }
        return (edge, change)
    }

    /// The Dock's strip at `edge`: from the screen edge to the usable area, widened by `reach` toward the
    /// middle of the screen for magnified icons.
    static func strip(edge: Edge, screen: CGRect, usable: CGRect, reach: CGFloat) -> CGRect {
        switch edge {
        case .bottom:
            let top = usable.maxY - reach
            return CGRect(x: screen.minX, y: top, width: screen.width, height: screen.maxY - top)
        case .left:
            return CGRect(x: screen.minX, y: screen.minY, width: usable.minX + reach - screen.minX, height: screen.height)
        case .right:
            let left = usable.maxX - reach
            return CGRect(x: left, y: screen.minY, width: screen.maxX - left, height: screen.height)
        }
    }

    /// Whether `point` is in `strip`, its edges included: a pointer pushed against the bottom of the screen
    /// reads as exactly the screen's bottom edge, which `CGRect.contains` leaves out.
    static func contains(_ strip: CGRect, _ point: CGPoint) -> Bool {
        point.x >= strip.minX && point.x <= strip.maxX && point.y >= strip.minY && point.y <= strip.maxY
    }

    /// The Dock came out under the pointer: the displays and their frames are the same, the menu bar too, only
    /// one display's Dock-side inset grew (the Dock now takes room), and the pointer is on the Dock. Every other
    /// change, a growing usable area included, returns nil and is applied as usual.
    static func hoverReveal(settled: [WindowDisplay], live: [WindowDisplay], pointer: CGPoint,
                            reach: CGFloat) -> Hold? {
        guard let (display, edge, change) = insetChange(from: settled, to: live), change > 0 else { return nil }
        let strip = strip(edge: edge, screen: display.bounds, usable: display.usableBounds, reach: reach)
        guard contains(strip, pointer) else { return nil }
        return Hold(display: display.id, edge: edge, strip: strip)
    }

    /// Whether `live` still differs from `settled` only by the Dock that `hold` describes, so Multisway keeps
    /// using `settled`. Any other difference, or none, ends the hold.
    static func holds(_ hold: Hold, settled: [WindowDisplay], live: [WindowDisplay]) -> Bool {
        guard let (display, edge, change) = insetChange(from: settled, to: live) else { return false }
        return display.id == hold.display && edge == hold.edge && change > 0
    }

    static let tolerance: CGFloat = 0.5

    static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}
