import CoreGraphics
import Foundation

/// The layout editor's zone sizes and shapes: the size a window gets in a zone (in points, the unit System Settings →
/// Displays lists as a display's resolution, "looks like"), its shape as a ratio, and snapping a divider so that a zone
/// beside it takes a common shape exactly (Settings → Layouts → Snap zones to common shapes).
enum ZoneShapes {
    struct Ratio: Equatable, Sendable {
        let width: Int
        let height: Int
        var value: Double { Double(width) / Double(height) }
        var label: String { "\(width):\(height)" }
    }

    /// Common screen and window shapes, landscape then portrait (1:1 once).
    static let common: [Ratio] = {
        let landscape = [(16, 9), (16, 10), (3, 2), (4, 3), (5, 4), (21, 9), (32, 9)].map { Ratio(width: $0.0, height: $0.1) }
        return landscape + [Ratio(width: 1, height: 1)] + landscape.map { Ratio(width: $0.height, height: $0.width) }
    }()

    /// How close (relative) a shape must be to a common one to be called by its name: 2.5 %, so a 3440 × 1440 ultrawide reads 21:9.
    static let labelTolerance = 0.025
    /// How close (points, along the divider's axis) a zone's edge must come to where it takes a common shape for the
    /// divider to snap there.
    static let snapDistance: CGFloat = 8

    /// "1512 × 945": whole points.
    static func sizeLabel(_ size: CGSize) -> String {
        "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
    }

    /// The nearest common ratio within `labelTolerance`, else nil.
    static func commonRatio(for size: CGSize) -> Ratio? {
        guard size.width > 0, size.height > 0 else { return nil }
        let value = Double(size.width / size.height)
        return common.map { ($0, abs($0.value - value) / $0.value) }
            .filter { $0.1 <= labelTolerance }.min { $0.1 < $1.1 }?.0
    }

    /// "16:10", or a short value for any other shape: "1.9:1" for a wide zone, "1:1.9" for a tall one.
    static func ratioLabel(for size: CGSize) -> String {
        if let ratio = commonRatio(for: size) { return ratio.label }
        guard size.width > 0, size.height > 0 else { return "" }
        let value = Double(size.width / size.height)
        return value >= 1 ? "\(short(value)):1" : "1:\(short(1 / value))"
    }

    private static func short(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }

    /// A zone beside the divider being dragged.
    struct Neighbour: Equatable, Sendable {
        let id: String
        /// Its size with the divider where it is now (`current`).
        let size: CGSize
        /// How many points its size along the divider's axis changes per unit of the divider's fraction: positive on
        /// the divider's first side (it grows as the divider moves on), negative on the second. A zone inside a
        /// nested split takes only its share of the move.
        let slope: CGFloat
    }

    struct Snap: Equatable, Sendable {
        let fraction: Double
        let zone: String
        let ratio: Ratio
    }

    /// Where the divider snaps when dragged to `proposed`, or nil. `current`: its fraction now, with the neighbours'
    /// sizes measured there; `length`: the length it moves along (its split's width for a vertical divider, height
    /// for a horizontal one), for distances in points; `columns`: a vertical divider (zones side by side). Every neighbour is tried against
    /// every common shape; the fraction where one takes it exactly and that is closest to `proposed`, within
    /// `snapDistance` points, wins. The answer depends only on `proposed`, so the divider doesn't jitter between two
    /// targets, and leaving the distance lets it go. Fractions outside `range` (the editor's limits) and zones
    /// smaller than `minimumZone` are never targets.
    static func snap(proposed: Double, current: Double, length: CGFloat, columns: Bool, neighbours: [Neighbour],
                     range: ClosedRange<Double> = 0.15...0.85, minimumZone: CGFloat = 45,
                     distance: CGFloat = snapDistance) -> Snap? {
        guard length > 0 else { return nil }
        var best: (snap: Snap, off: CGFloat)?
        for zone in neighbours {
            let along = columns ? zone.size.width : zone.size.height
            let across = columns ? zone.size.height : zone.size.width
            guard across > 0, abs(zone.slope) > 0.001 else { continue }
            for ratio in common {
                // Width = ratio × height side by side; height = width ÷ ratio stacked.
                let target = columns ? CGFloat(ratio.value) * across : across / CGFloat(ratio.value)
                guard target >= minimumZone else { continue }
                let fraction = current + Double((target - along) / zone.slope)
                guard range.contains(fraction) else { continue }
                let off = abs(CGFloat(fraction - proposed)) * length
                guard off <= distance, off < (best?.off ?? .infinity) else { continue }
                best = (Snap(fraction: fraction, zone: zone.id, ratio: ratio), off)
            }
        }
        return best?.snap
    }
}

extension WindowLayout {
    /// The zones that meet `divider` (laid out in `bounds`), each with how fast it changes as the divider moves, for
    /// `ZoneShapes.snap`. Measured by moving the divider: zones in nested splits change by their share.
    func neighbours(of divider: Divider, in bounds: CGRect) -> [ZoneShapes.Neighbour] {
        let columns = divider.axis == .columns
        let zones = geometry(in: bounds).zones
        // Zone edges are whole points, so the change is measured over most of the divider's range (0.2 to 0.8) and
        // a snapped zone is exact to within a point.
        func sizes(at fraction: Double) -> [String: CGSize] {
            var moved = self
            moved.root = root.resizing(divider.id, to: fraction)
            return Dictionary(uniqueKeysWithValues: moved.geometry(in: bounds).zones.map { ($0.id, $0.frame.size) })
        }
        let low = sizes(at: 0.2), high = sizes(at: 0.8)
        return zones.compactMap { zone in
            let frame = zone.frame
            let inside = columns ? frame.minY >= divider.bounds.minY - 0.5 && frame.maxY <= divider.bounds.maxY + 0.5
                                 : frame.minX >= divider.bounds.minX - 0.5 && frame.maxX <= divider.bounds.maxX + 0.5
            let edges = columns ? [frame.minX, frame.maxX] : [frame.minY, frame.maxY]
            guard inside, edges.contains(where: { abs($0 - divider.coordinate) <= 0.5 }),
                  let from = low[zone.id], let to = high[zone.id] else { return nil }
            let change = columns ? to.width - from.width : to.height - from.height
            return ZoneShapes.Neighbour(id: zone.id, size: frame.size, slope: change / 0.6)
        }
    }
}
