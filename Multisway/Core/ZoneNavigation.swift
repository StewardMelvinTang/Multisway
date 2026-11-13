import CoreGraphics

/// A direction for keyboard window moves. Screen coordinates grow right and down.
enum MoveDirection: String, CaseIterable, Codable, Sendable {
    case left, right, up, down

    var horizontal: Bool { self == .left || self == .right }

    var title: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .up: "Up"
        case .down: "Down"
        }
    }
}

extension WindowLayout {
    /// The zone next to `zone` (one zone or a span) in `direction`: one that shares the edge facing
    /// that way and overlaps it most along the other axis (ties go to the one closest to the source's
    /// centre). Nil at the edge of the layout.
    func neighbor(of zone: ZoneID, toward direction: MoveDirection, in bounds: CGRect) -> String? {
        guard let source = region(zone, in: bounds)?.frame else { return nil }
        let tolerance: CGFloat = 1.5
        var best: (key: String, overlap: CGFloat, distance: CGFloat, order: CGFloat)?
        for candidate in geometry(in: bounds).zones where !zone.keys.contains(candidate.id) {
            let frame = candidate.frame
            let touches: Bool
            switch direction {
            case .right: touches = abs(frame.minX - source.maxX) <= tolerance
            case .left: touches = abs(frame.maxX - source.minX) <= tolerance
            case .down: touches = abs(frame.minY - source.maxY) <= tolerance
            case .up: touches = abs(frame.maxY - source.minY) <= tolerance
            }
            guard touches else { continue }
            let overlap = direction.horizontal
                ? min(frame.maxY, source.maxY) - max(frame.minY, source.minY)
                : min(frame.maxX, source.maxX) - max(frame.minX, source.minX)
            guard overlap > tolerance else { continue }
            let distance = direction.horizontal ? abs(frame.midY - source.midY) : abs(frame.midX - source.midX)
            let order = direction.horizontal ? frame.minY : frame.minX
            // Most overlap wins; then the closest to the source's centre; then the upper / left one.
            // Within 2 pt counts as equal: split zones can differ by a point after rounding.
            if best == nil || overlap > best!.overlap + 2
                || (abs(overlap - best!.overlap) <= 2 && distance < best!.distance - 2)
                || (abs(overlap - best!.overlap) <= 2 && abs(distance - best!.distance) <= 2 && order < best!.order) {
                best = (candidate.id, overlap, distance, order)
            }
        }
        return best?.key
    }

    /// Where a window that isn't in a zone goes when sent in `direction`: the zone furthest that way
    /// on the line through its centre (like Windows' Win+arrow on a floating window).
    func farthestZone(toward direction: MoveDirection, through point: CGPoint, in bounds: CGRect) -> String? {
        let x = min(max(point.x, bounds.minX + 1), bounds.maxX - 1)
        let y = min(max(point.y, bounds.minY + 1), bounds.maxY - 1)
        let crossing = geometry(in: bounds).zones.filter { zone in
            direction.horizontal ? (zone.frame.minY...zone.frame.maxY).contains(y) : (zone.frame.minX...zone.frame.maxX).contains(x)
        }
        switch direction {
        case .left: return crossing.min { $0.frame.minX < $1.frame.minX }?.id
        case .right: return crossing.max { $0.frame.maxX < $1.frame.maxX }?.id
        case .up: return crossing.min { $0.frame.minY < $1.frame.minY }?.id
        case .down: return crossing.max { $0.frame.maxY < $1.frame.maxY }?.id
        }
    }

    /// The zone a window lands in when it arrives from another display moving in `direction`: one on
    /// the edge it enters through, whose span contains `along` (0…1 across the other axis).
    func entryZone(movingToward direction: MoveDirection, along: CGFloat, in bounds: CGRect) -> String {
        let zones = geometry(in: bounds).zones
        let edge: [Zone]
        switch direction {
        case .right: edge = zones.filter { abs($0.frame.minX - bounds.minX) <= 1.5 }
        case .left: edge = zones.filter { abs($0.frame.maxX - bounds.maxX) <= 1.5 }
        case .down: edge = zones.filter { abs($0.frame.minY - bounds.minY) <= 1.5 }
        case .up: edge = zones.filter { abs($0.frame.maxY - bounds.maxY) <= 1.5 }
        }
        let position = direction.horizontal
            ? bounds.minY + bounds.height * min(max(along, 0), 1)
            : bounds.minX + bounds.width * min(max(along, 0), 1)
        func span(_ zone: Zone) -> ClosedRange<CGFloat> {
            direction.horizontal ? zone.frame.minY...zone.frame.maxY : zone.frame.minX...zone.frame.maxX
        }
        if let hit = edge.first(where: { span($0).contains(position) }) { return hit.id }
        return edge.min { abs(span($0).lowerBound + (span($0).upperBound - span($0).lowerBound) / 2 - position)
            < abs(span($1).lowerBound + (span($1).upperBound - span($1).lowerBound) / 2 - position) }?.id
            ?? zones[0].id
    }
}

extension WindowDisplay {
    /// The display next to `display` in `direction`, preferring one that shares an edge and overlaps it
    /// most; otherwise the closest display whose centre lies that way.
    static func neighbor(of display: WindowDisplay, toward direction: MoveDirection,
                         among displays: [WindowDisplay]) -> WindowDisplay? {
        let source = display.bounds
        let others = displays.filter { $0.id != display.id }
        func ahead(_ frame: CGRect) -> Bool {
            switch direction {
            case .right: frame.midX > source.maxX - 1
            case .left: frame.midX < source.minX + 1
            case .down: frame.midY > source.maxY - 1
            case .up: frame.midY < source.minY + 1
            }
        }
        func overlap(_ frame: CGRect) -> CGFloat {
            direction.horizontal ? min(frame.maxY, source.maxY) - max(frame.minY, source.minY)
                : min(frame.maxX, source.maxX) - max(frame.minX, source.minX)
        }
        func gap(_ frame: CGRect) -> CGFloat {
            switch direction {
            case .right: frame.minX - source.maxX
            case .left: source.minX - frame.maxX
            case .down: frame.minY - source.maxY
            case .up: source.minY - frame.maxY
            }
        }
        let candidates = others.filter { ahead($0.bounds) }
        if let adjacent = candidates.filter({ overlap($0.bounds) > 0 }).min(by: {
            (abs(gap($0.bounds)), -overlap($0.bounds)) < (abs(gap($1.bounds)), -overlap($1.bounds))
        }) { return adjacent }
        return candidates.min {
            hypot($0.bounds.midX - source.midX, $0.bounds.midY - source.midY)
                < hypot($1.bounds.midX - source.midX, $1.bounds.midY - source.midY)
        }
    }
}
