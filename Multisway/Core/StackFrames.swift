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

    /// True when a window in front of the stack's front window really lies on its tabs (`tabs`: the
    /// strip, or the pill). Each window is the owning process and its frame, front to back. A window of
    /// the front window's own app that lies inside that window (a popup, menu or sheet, such as an
    /// address bar's suggestions) doesn't count, nor does an overlap thinner than 6 pt.
    static func tabsCovered(_ tabs: CGRect, front: (pid: Int32, frame: CGRect),
                            inFront: [(pid: Int32, frame: CGRect)]) -> Bool {
        inFront.contains { window in
            if window.pid == front.pid, front.frame.insetBy(dx: -2, dy: -2).contains(window.frame) { return false }
            let overlap = window.frame.intersection(tabs)
            return !overlap.isNull && overlap.width >= 6 && overlap.height >= 6
        }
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

    /// How long a drag rests on a tab before its window is raised: the system's spring-loading delay
    /// (`com.apple.springing.delay`, set in System Settings → Accessibility → Pointer Control) when it
    /// is set, else half a second, kept between 0.2 and 1.5 s.
    static func springDelay(_ stored: Double?) -> Double {
        guard let stored, stored > 0, stored.isFinite else { return 0.5 }
        return min(max(stored, 0.2), 1.5)
    }
}
