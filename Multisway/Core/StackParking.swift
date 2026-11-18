import CoreGraphics

/// Where a stack's hidden windows wait while another window of the stack is selected: just past a corner
/// of their display, so an app that brings all its windows forward has nothing to show over the stack.
/// macOS doesn't let a window leave the screen entirely, so a sliver (`sliver`) stays on the display.
/// A corner whose window would reach onto another display is avoided. Only the position changes; the
/// window keeps its size. Rectangles use Accessibility coordinates (origin at the top-left of the main
/// display, y grows downwards).
enum StackParking {
    static let sliver: CGFloat = 1

    enum Corner: CaseIterable, Sendable {
        case bottomRight, bottomLeft, topRight, topLeft
    }

    /// The frame a window of `size` takes when parked at `corner` of `display`.
    static func frame(at corner: Corner, size: CGSize, display: CGRect) -> CGRect {
        let right = display.maxX - sliver, left = display.minX - size.width + sliver
        let bottom = display.maxY - sliver, top = display.minY
        switch corner {
        case .bottomRight: return CGRect(x: right, y: bottom, width: size.width, height: size.height)
        case .bottomLeft: return CGRect(x: left, y: bottom, width: size.width, height: size.height)
        case .topRight: return CGRect(x: right, y: top, width: size.width, height: size.height)
        case .topLeft: return CGRect(x: left, y: top, width: size.width, height: size.height)
        }
    }

    /// The parking frames for a window of `size` on `display`, best first: corners whose window doesn't
    /// reach onto any of the `others` displays come first (bottom right, bottom left, top right, top left),
    /// then the rest by how much of them would show on another display.
    static func spots(size: CGSize, display: CGRect, others: [CGRect]) -> [CGRect] {
        func spill(_ frame: CGRect) -> CGFloat {
            others.reduce(0) { total, other in
                let overlap = other.intersection(frame)
                return total + (overlap.isNull ? 0 : overlap.width * overlap.height)
            }
        }
        let frames = Corner.allCases.map { frame(at: $0, size: size, display: display) }
        // A stable sort: equal spill keeps the corner order above.
        return frames.enumerated().sorted { lhs, rhs in
            let left = spill(lhs.element), right = spill(rhs.element)
            return left != right ? left < right : lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// True when a window at `frame` shows no more than a thin strip on any of `displays`: where
    /// parking leaves a window (or a parked window that macOS nudged by a few points).
    static func isParked(_ frame: CGRect, displays: [CGRect]) -> Bool {
        guard !displays.isEmpty, frame.width > 0, frame.height > 0 else { return false }
        return displays.allSatisfy { display in
            let overlap = display.intersection(frame)
            return overlap.isNull || overlap.width <= 4 || overlap.height <= 4
        }
    }

    /// What happens when a parked window turns up somewhere Multisway didn't put it. Apps move their
    /// own windows (Finder during file drags and clicks; Electron apps keep a focused window on screen),
    /// and nothing but a title-bar drag by the user takes a window out of its stack; a parked window can't
    /// be dragged. So the window stays in its stack either way:
    /// - `stillParked`: within a few points of its parking place (a nudge);
    /// - `bringIn`: its app is in front and focused on it (the window the user is using is never kept
    ///   parked), or the app has moved it already once in the last few seconds (it insists);
    /// - `repark`: otherwise, once.
    enum ExternalMove: Equatable, Sendable {
        case stillParked, repark, bringIn
    }

    static func externalMove(observed: CGRect, parkedAt parked: CGRect, displays: [CGRect],
                             focusedInFront: Bool, recentMoves: Int) -> ExternalMove {
        if abs(observed.minX - parked.minX) <= 3 && abs(observed.minY - parked.minY) <= 3 { return .stillParked }
        if focusedInFront || recentMoves >= 1 { return .bringIn }
        // Still off-screen, only at another place (the app constrained it a little): it stays parked there.
        if isParked(observed, displays: displays) { return .stillParked }
        return .repark
    }

    /// A window that sits at a parking place while Multisway doesn't hold it as parked (left over after
    /// a crash, or by an earlier build) must be brought back on screen.
    /// Only a window of real size that still touches a display counts: apps keep tiny helper windows far
    /// off-screen on purpose.
    static func isStranded(_ frame: CGRect, displays: [CGRect], tracked: Bool) -> Bool {
        !tracked && frame.width >= 100 && frame.height >= 60 && isParked(frame, displays: displays)
            && displays.contains { $0.insetBy(dx: -2, dy: -2).intersects(frame) }
    }

    /// Where a stranded window that belongs to no stack goes: centred on `display` (its usable area), no
    /// larger than that area.
    static func rescueFrame(size: CGSize, display: CGRect) -> CGRect {
        let width = min(size.width, display.width), height = min(size.height, display.height)
        return CGRect(x: (display.midX - width / 2).rounded(), y: (display.midY - height / 2).rounded(),
                      width: width, height: height)
    }

    /// What should happen to each member of one stack. `selected` is the stack's selection (nil after the
    /// selected window left: then `fallback`, the window next in line, takes its place). `eligible` are the
    /// members that can be parked or brought in (in place, not resized, not waiting for recovery, not of
    /// an app left alone); `parked` those parked now.
    struct Plan: Equatable, Sendable {
        var select: WindowID?
        var bringIn: WindowID?
        var park: [WindowID] = []
        var release: [WindowID] = []
    }

    static func plan(members: [WindowID], selected: WindowID?, fallback: WindowID?, eligible: Set<WindowID>,
                     parked: Set<WindowID>) -> Plan {
        var plan = Plan()
        var shown = selected.flatMap { members.contains($0) && eligible.contains($0) ? $0 : nil }
        if shown == nil, let fallback, members.contains(fallback), eligible.contains(fallback) {
            shown = fallback
            if fallback != selected { plan.select = fallback }
        }
        if let shown, parked.contains(shown) { plan.bringIn = shown }
        for member in members where member != shown {
            if !eligible.contains(member) {
                // A window that can't stay parked (its app is left alone, or it is out of rotation) comes back.
                if parked.contains(member) { plan.release.append(member) }
            } else if shown != nil, !parked.contains(member) {
                plan.park.append(member)
            }
        }
        // With nothing to show in the zone, nothing stays parked either.
        if shown == nil { plan.release += members.filter { parked.contains($0) && eligible.contains($0) } }
        return plan
    }
}
