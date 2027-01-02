import CoreGraphics
import Foundation

enum ZoneSide: String, CaseIterable, Sendable {
    case left = "Left"
    case right = "Right"
}

struct WindowDisplay: Equatable, Sendable {
    let id: String
    let bounds: CGRect
    let usableBounds: CGRect

    func reachableFrame(size: CGSize, near origin: CGPoint) -> CGRect {
        let x = min(max(origin.x, usableBounds.minX), max(usableBounds.minX, usableBounds.maxX - size.width))
        let y = min(max(origin.y, usableBounds.minY), max(usableBounds.minY, usableBounds.maxY - size.height))
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    func hasReachableTitleBar(_ frame: CGRect) -> Bool {
        let titleBar = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: min(frame.height, 24))
        let visible = titleBar.intersection(usableBounds)
        return !visible.isNull && visible.width >= min(frame.width, 80) && visible.height >= min(titleBar.height, 18)
    }
}

struct ZoneID: Hashable, Sendable {
    let display: String
    let keys: [String]

    init(display: String, key: String) {
        self.init(display: display, keys: [key])
    }

    init(display: String, keys: [String]) {
        precondition(!keys.isEmpty)
        self.display = display
        self.keys = Set(keys).sorted()
    }
}

/// A zone, or an area over several, and where it was on the screen (out of 1000 × 1000), in the layout of that time.
struct ZonePlace: Hashable, Comparable, Sendable {
    let keys: [String]
    let frame: CGRect

    /// How far it is on the way from the top left to the bottom right.
    var position: CGFloat { frame.minX + frame.minY }

    /// How much of the screen it shares with `other`, in percent. Rounded, because halves and thirds never come out even.
    func share(of other: CGRect) -> CGFloat {
        let shared = frame.intersection(other)
        return shared.isNull ? 0 : (shared.width * shared.height / 10_000).rounded()
    }

    func hash(into hasher: inout Hasher) { hasher.combine(keys) }

    /// By position. Places at the same one always have the same order too.
    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.position, lhs.frame.minX, lhs.frame.width, lhs.frame.height, lhs.keys.joined())
            < (rhs.position, rhs.frame.minX, rhs.frame.width, rhs.frame.height, rhs.keys.joined())
    }
}

struct SnapRegion: Equatable, Sendable {
    let id: ZoneID
    let frame: CGRect
    let title: String
}

enum SplitAxis: String, Codable, CaseIterable, Sendable {
    case columns
    case rows

    var name: String { self == .columns ? "Side by Side" : "Top and Bottom" }

    func fraction(at point: CGPoint, in bounds: CGRect) -> Double {
        self == .columns ? (point.x - bounds.minX) / bounds.width : (point.y - bounds.minY) / bounds.height
    }
}

indirect enum ZoneNode: Equatable, Codable, Sendable {
    case zone(String)
    case split(id: String, axis: SplitAxis, fraction: Double, first: ZoneNode, second: ZoneNode)

    func replacingZone(_ key: String, axis: SplitAxis) -> Self {
        switch self {
        case .zone(let id) where id == key:
            return .split(id: UUID().uuidString, axis: axis, fraction: 0.5,
                          first: self, second: .zone(UUID().uuidString))
        case .split(let id, let direction, let fraction, let first, let second):
            return .split(id: id, axis: direction, fraction: fraction,
                          first: first.replacingZone(key, axis: axis), second: second.replacingZone(key, axis: axis))
        default: return self
        }
    }

    func resizing(_ divider: String, to proposed: Double) -> Self {
        guard case .split(let id, let axis, let fraction, let first, let second) = self else { return self }
        if id == divider {
            guard proposed.isFinite else { return self }
            let clamped = min(max(proposed, 0.15), 0.85)
            return .split(id: id, axis: axis, fraction: clamped, first: first, second: second)
        }
        return .split(id: id, axis: axis, fraction: fraction,
                      first: first.resizing(divider, to: proposed), second: second.resizing(divider, to: proposed))
    }

    var leaves: [String] {
        switch self {
        case .zone(let key): [key]
        case .split(_, _, _, let first, let second): first.leaves + second.leaves
        }
    }

    /// What the zones are called, in the order of `leaves`. A name goes by the edges of the screen that the zone touches,
    /// however the layout was put together. One that lies between others is in the center (columns) or in the middle (rows).
    var titles: [String] {
        // The splits around each zone, from the outside in, and on which side of each it is.
        typealias Side = (axis: SplitAxis, isFirst: Bool)
        var places: [[Side]] = []
        func visit(_ node: ZoneNode, _ place: [Side]) {
            guard case .split(_, let axis, _, let first, let second) = node else { return places.append(place) }
            visit(first, place + [(axis, true)])
            visit(second, place + [(axis, false)])
        }
        visit(self, [])
        func word(_ place: [Side], _ axis: SplitAxis, _ first: String, _ between: String, _ last: String) -> String? {
            let sides = Set(place.filter { $0.axis == axis }.map(\.isFirst))
            return sides.count == 2 ? between : sides.first.map { $0 ? first : last }
        }
        let names = places.map { place in
            let words = [word(place, .rows, "Top", "Middle", "Bottom"), word(place, .columns, "Left", "Center", "Right")]
            return words.allSatisfy { $0 == nil } ? "Whole Screen" : words.compactMap { $0 }.joined(separator: " ")
        }
        guard Set(names).count < names.count else { return names }
        // Several lie between others, for example in four columns. Their order tells them apart.
        return names.enumerated().map { index, name in
            let alike = names.indices.filter { names[$0] == name }
            guard alike.count > 1, let number = alike.firstIndex(of: index) else { return name }
            // The split between each one and the next.
            let axes = zip(alike, alike.dropFirst()).compactMap { one, next in
                zip(places[one], places[next]).first { $0 != $1 }?.0.axis
            }
            guard alike.count <= 3, Set(axes).count == 1 else { return "\(name) \(number + 1)" }
            let isFirst = number == 0, isLast = number == alike.count - 1
            guard isFirst || isLast else { return name }
            return axes[0] == .columns ? "\(name) \(isFirst ? "Left" : "Right")" : "\(isFirst ? "Top" : "Bottom") \(name)"
        }
    }

    /// The zones that merge when dragging from zone `a` to zone `b`: every leaf of the smallest
    /// subtree that contains both. That region is always a rectangle, so the result stays a split tree.
    func mergeGroup(_ a: String, _ b: String) -> [String]? {
        guard a != b else { return nil }
        switch self {
        case .zone: return nil
        case .split(_, _, _, let first, let second):
            let inFirst = first.leaves, inSecond = second.leaves
            if inFirst.contains(a) && inFirst.contains(b) { return first.mergeGroup(a, b) }
            if inSecond.contains(a) && inSecond.contains(b) { return second.mergeGroup(a, b) }
            return (inFirst + inSecond).contains(a) && (inFirst + inSecond).contains(b) ? inFirst + inSecond : nil
        }
    }

    /// Replaces the smallest subtree containing `a` and `b` with the single zone `a`.
    /// Keeping `a`'s ID keeps that zone's stack; the other zones' stacks reflow into it.
    func merging(_ a: String, _ b: String) -> Self? {
        guard a != b else { return nil }
        switch self {
        case .zone: return nil
        case .split(let id, let axis, let fraction, let first, let second):
            let inFirst = first.leaves, inSecond = second.leaves
            if inFirst.contains(a) && inFirst.contains(b) {
                return first.merging(a, b).map { .split(id: id, axis: axis, fraction: fraction, first: $0, second: second) }
            }
            if inSecond.contains(a) && inSecond.contains(b) {
                return second.merging(a, b).map { .split(id: id, axis: axis, fraction: fraction, first: first, second: $0) }
            }
            return (inFirst + inSecond).contains(a) && (inFirst + inSecond).contains(b) ? .zone(a) : nil
        }
    }
}

struct WindowLayout: Equatable, Codable, Identifiable, Sendable {
    struct Zone: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let frame: CGRect
    }

    struct Divider: Identifiable, Equatable, Sendable {
        let id: String
        let axis: SplitAxis
        let fraction: Double
        let bounds: CGRect
        let coordinate: CGFloat
    }

    struct SharedEdge {
        let divider: Divider
        let leading: Bool
        /// How far the window's top edge sits below its zone's top edge (the tab bar strip).
        var inset: CGFloat = 0

        /// How far this edge of a window moved while the opposite one stayed. Nil when the window was moved as a whole.
        func pulled(from original: CGRect, to observed: CGRect) -> CGFloat? {
            let columns = divider.axis == .columns
            let first = columns ? observed.minX - original.minX : observed.minY - original.minY
            let last = columns ? observed.maxX - original.maxX : observed.maxY - original.maxY
            return abs(leading ? last : first) <= 2 ? (leading ? first : last) : nil
        }

        /// How far the pointer went in the direction this edge can go.
        func travel(from start: CGPoint, to pointer: CGPoint) -> CGFloat {
            divider.axis == .columns ? pointer.x - start.x : pointer.y - start.y
        }

        func fraction(afterResizeFrom original: CGRect, to observed: CGRect) -> Double? {
            let columns = divider.axis == .columns
            let fixed = leading ? (columns ? original.maxX : original.maxY) : (columns ? original.minX : original.minY)
            let actualFixed = leading ? (columns ? observed.maxX : observed.maxY) : (columns ? observed.minX : observed.minY)
            guard abs(fixed - actualFixed) <= 2,
                  abs((columns ? original.minY : original.minX) - (columns ? observed.minY : observed.minX)) <= 2,
                  abs((columns ? original.height : original.width) - (columns ? observed.height : observed.width)) <= 2
            else { return nil }
            // Below a tab bar the window's top edge is `inset` below the divider.
            let coordinate = leading ? (columns ? observed.minX : observed.minY - inset)
                : (columns ? observed.maxX : observed.maxY)
            let origin = columns ? divider.bounds.minX : divider.bounds.minY
            let length = columns ? divider.bounds.width : divider.bounds.height
            // Split geometry rounds down to screen points.
            return (coordinate - origin + 0.001) / length
        }
    }

    let id: String
    var name: String
    var root: ZoneNode

    // Zone IDs are reused across presets ("left", "right", …) so stacks stay put when switching
    // between layouts that share a zone. Split IDs only need to be unique within one layout.
    static let fullScreen = Self(id: "full-screen", name: "Full Screen", root: .zone("main"))
    static let halves = Self(id: "equal-halves", name: "Equal Halves",
                             root: .split(id: "main", axis: .columns, fraction: 0.5, first: .zone("left"), second: .zone("right")))
    static let wideRight = Self(id: "wide-right", name: "Narrow Left / Wide Right",
                                root: .split(id: "main", axis: .columns, fraction: 0.4, first: .zone("left"), second: .zone("right")))
    static let wideLeft = Self(id: "wide-left", name: "Wide Left / Narrow Right",
                               root: .split(id: "main", axis: .columns, fraction: 0.6, first: .zone("left"), second: .zone("right")))
    static let thirds = Self(id: "three-columns", name: "Three Columns",
                             root: .split(id: "main", axis: .columns, fraction: 1.0 / 3, first: .zone("left"),
                                          second: .split(id: "rest", axis: .columns, fraction: 0.5,
                                                         first: .zone("center"), second: .zone("right"))))
    static let centerFocus = Self(id: "center-focus", name: "Wide Center",
                                  root: .split(id: "main", axis: .columns, fraction: 0.25, first: .zone("left"),
                                               second: .split(id: "rest", axis: .columns, fraction: 2.0 / 3,
                                                              first: .zone("center"), second: .zone("right"))))
    static let threeZones = Self(id: "three-zones", name: "Wide Left / Two Right",
                                 root: .split(id: "main", axis: .columns, fraction: 0.6, first: .zone("left"),
                                              second: .split(id: "right-split", axis: .rows, fraction: 0.5,
                                                             first: .zone("right"), second: .zone("lower-right"))))
    static let twoLeftWideRight = Self(id: "two-left-wide-right", name: "Two Left / Wide Right",
                                       root: .split(id: "main", axis: .columns, fraction: 0.4,
                                                    first: .split(id: "left-split", axis: .rows, fraction: 0.5,
                                                                  first: .zone("left"), second: .zone("lower-left")),
                                                    second: .zone("right")))
    static let quarters = Self(id: "four-quarters", name: "Four Quarters",
                               root: .split(id: "main", axis: .columns, fraction: 0.5,
                                            first: .split(id: "left-split", axis: .rows, fraction: 0.5,
                                                          first: .zone("left"), second: .zone("lower-left")),
                                            second: .split(id: "right-split", axis: .rows, fraction: 0.5,
                                                           first: .zone("right"), second: .zone("lower-right"))))
    static let rows = Self(id: "top-bottom", name: "Top and Bottom",
                           root: .split(id: "main", axis: .rows, fraction: 0.5, first: .zone("upper"), second: .zone("lower")))
    static let mainAndStrip = Self(id: "main-bottom-strip", name: "Tall Top / Short Bottom",
                                   root: .split(id: "main", axis: .rows, fraction: 0.7, first: .zone("upper"), second: .zone("lower")))
    static let sixGrid = Self(id: "six-grid", name: "Six Grid",
                              root: .split(id: "main", axis: .columns, fraction: 1.0 / 3,
                                           first: .split(id: "left-split", axis: .rows, fraction: 0.5,
                                                         first: .zone("left"), second: .zone("lower-left")),
                                           second: .split(id: "rest", axis: .columns, fraction: 0.5,
                                                          first: .split(id: "center-split", axis: .rows, fraction: 0.5,
                                                                        first: .zone("center"), second: .zone("lower-center")),
                                                          second: .split(id: "right-split", axis: .rows, fraction: 0.5,
                                                                         first: .zone("right"), second: .zone("lower-right")))))
    /// Built-in layouts, most common first. Users can customize them in place; see `LayoutLibrary.overrides`.
    static let presets = [halves, wideRight, wideLeft, thirds, centerFocus, threeZones, twoLeftWideRight,
                          quarters, rows, mainAndStrip, sixGrid, fullScreen]
    private static let labelBounds = CGRect(x: 0, y: 0, width: 1000, height: 1000)
    static let maximumZones = 8

    var zones: [Zone] { geometry(in: Self.labelBounds).zones }

    func frame(for key: String, in bounds: CGRect) -> CGRect? {
        geometry(in: bounds).zones.first { $0.id == key }?.frame
    }

    func zone(at point: CGPoint, in bounds: CGRect) -> Zone? {
        geometry(in: bounds).zones.first { $0.frame.contains(point) }
    }

    func region(_ id: ZoneID, in bounds: CGRect) -> SnapRegion? {
        // A display's whole-screen stack (`ZoneID.screen`) belongs to the display, not to its layout: it is
        // always the whole usable area, whatever the layout's zones are.
        if id.isScreen { return SnapRegion(id: id, frame: bounds, title: "Whole Screen") }
        let members = geometry(in: bounds).zones.filter { id.keys.contains($0.id) }
        guard let first = members.first, members.count == id.keys.count else { return nil }
        let frame = members.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        let title = members.count == 1 ? first.title : "\(members.count) Zones"
        return SnapRegion(id: id, frame: frame, title: title)
    }

    func region(from anchor: ZoneID?, to point: CGPoint, on display: WindowDisplay) -> SnapRegion? {
        let zones = geometry(in: display.usableBounds).zones
        guard let hovered = zones.first(where: { $0.frame.contains(point) }) else { return nil }
        var members = [hovered]
        var frame = hovered.frame
        if let anchor, anchor.display == display.id,
           let first = zones.first(where: { $0.id == anchor.keys.first }), first.id != hovered.id {
            members.append(first)
            frame = frame.union(first.frame)
            // A window is rectangular. Include whole zones where the span
            // would otherwise cover only part of a neighboring zone.
            while let next = zones.first(where: { zone in
                !members.contains(where: { $0.id == zone.id }) && !frame.intersection(zone.frame).isEmpty
            }) {
                members.append(next)
                frame = frame.union(next.frame)
            }
        }
        let id = ZoneID(display: display.id, keys: members.map(\.id))
        return SnapRegion(id: id, frame: frame, title: members.count == 1 ? hovered.title : "\(members.count) Zones")
    }

    func geometry(in bounds: CGRect) -> (zones: [Zone], dividers: [Divider]) {
        let titles = root.titles
        var zones: [Zone] = []
        var dividers: [Divider] = []
        func visit(_ node: ZoneNode, in frame: CGRect) {
            switch node {
            case .zone(let id):
                zones.append(Zone(id: id, title: titles[zones.count], frame: frame))
            case .split(let id, let axis, let fraction, let first, let second):
                if axis == .columns {
                    let width = (frame.width * fraction).rounded(.down)
                    dividers.append(Divider(id: id, axis: axis, fraction: fraction, bounds: frame,
                                            coordinate: frame.minX + width))
                    visit(first, in: CGRect(x: frame.minX, y: frame.minY, width: width, height: frame.height))
                    visit(second, in: CGRect(x: frame.minX + width, y: frame.minY, width: frame.width - width, height: frame.height))
                } else {
                    let height = (frame.height * fraction).rounded(.down)
                    dividers.append(Divider(id: id, axis: axis, fraction: fraction, bounds: frame,
                                            coordinate: frame.minY + height))
                    visit(first, in: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height))
                    visit(second, in: CGRect(x: frame.minX, y: frame.minY + height, width: frame.width, height: frame.height - height))
                }
            }
        }
        visit(root, in: bounds)
        return (zones, dividers)
    }

    func resizeSeams(on display: WindowDisplay, occupied: Set<String>) -> [ZoneResizeSeam] {
        resizeSeams(on: display, groups: occupied.map { [$0] })
    }

    /// The boundaries a snapped window can be resized along. `groups` are the occupied areas: one zone,
    /// or the zones a window spans. A zone takes part on a divider when some group containing it ends
    /// on that divider, so a window across two zones moves with the divider beside it, but the divider
    /// running through the middle of that window offers nothing.
    func resizeSeams(on display: WindowDisplay, groups: [[String]]) -> [ZoneResizeSeam] {
        let geometry = geometry(in: display.usableBounds)
        // Each occupied area as a zone of its own: one zone, or the whole rectangle a window spans, so the
        // seam beside a spanning window is one line along its full edge.
        let areas = groups.compactMap { keys -> Zone? in
            region(ZoneID(display: display.id, keys: keys), in: display.usableBounds).map {
                Zone(id: keys.joined(separator: "+"), title: $0.title, frame: $0.frame)
            }
        }
        return geometry.dividers.flatMap { divider -> [ZoneResizeSeam] in
            let columns = divider.axis == .columns
            func ends(_ area: Zone, leadingSide: Bool) -> Bool {
                let edge = leadingSide ? (columns ? area.frame.maxX : area.frame.maxY) : (columns ? area.frame.minX : area.frame.minY)
                return edge == divider.coordinate
            }
            let leading = areas.filter { ends($0, leadingSide: true) }
            let trailing = areas.filter { ends($0, leadingSide: false) }
            let pairs = leading.flatMap { first in
                trailing.compactMap { second -> ZoneResizeSeam? in
                    let start = max(columns ? first.frame.minY : first.frame.minX,
                                    columns ? second.frame.minY : second.frame.minX,
                                    columns ? divider.bounds.minY : divider.bounds.minX)
                    let end = min(columns ? first.frame.maxY : first.frame.maxX,
                                  columns ? second.frame.maxY : second.frame.maxX,
                                  columns ? divider.bounds.maxY : divider.bounds.maxX)
                    guard end - start >= 24 else { return nil }
                    return ZoneResizeSeam(display: display.id, divider: divider, first: first, second: second,
                                          span: start...end)
                }
            }
            return Self.joiningEdges(pairs)
        }
    }

    /// Seams of one divider that share a window area on one side and meet end to end are one continuous
    /// edge (a window spanning two zones beside two windows): each gets that whole edge as `edge`, so the
    /// line and its grip run along all of it, with the grip in its middle.
    static func joiningEdges(_ seams: [ZoneResizeSeam]) -> [ZoneResizeSeam] {
        var group = Array(seams.indices)
        func root(_ i: Int) -> Int { group[i] == i ? i : root(group[i]) }
        for i in seams.indices {
            for j in seams.indices where j > i {
                let a = seams[i], b = seams[j]
                let shared = a.first.id == b.first.id || a.second.id == b.second.id
                let touching = a.span.lowerBound <= b.span.upperBound + 1 && b.span.lowerBound <= a.span.upperBound + 1
                if shared && touching { group[root(j)] = root(i) }
            }
        }
        return seams.indices.map { i in
            let members = seams.indices.filter { root($0) == root(i) }.map { seams[$0].span }
            var seam = seams[i]
            seam.edge = (members.map(\.lowerBound).min() ?? seam.span.lowerBound)...(members.map(\.upperBound).max() ?? seam.span.upperBound)
            return seam
        }
    }

    /// The divider that goes with the edge grabbed at `point`, for a window at `frame` that belongs to the zones `keys` (one,
    /// or those it spans). The window's own edge counts, wherever it is: one that was resized without its divider takes
    /// the divider along from there.
    /// - Parameter inset: how far a window sits below the top of that zone (the tab bar strip).
    func sharedEdge(at point: CGPoint, of frame: CGRect, zone keys: [String], in bounds: CGRect, inset: CGFloat = 0) -> SharedEdge? {
        let reach: CGFloat = 8
        guard let zone = region(ZoneID(display: "", keys: keys), in: bounds)?.frame else { return nil }
        func distance(_ edge: SharedEdge) -> CGFloat {
            let columns = edge.divider.axis == .columns
            let own = edge.leading ? (columns ? frame.minX : frame.minY) : (columns ? frame.maxX : frame.maxY)
            return abs((columns ? point.x : point.y) - own)
        }
        return dividers(ending: zone, in: bounds).compactMap { divider, leading -> SharedEdge? in
            let columns = divider.axis == .columns
            let along = columns ? point.y : point.x
            guard along > (columns ? frame.minY : frame.minX) + reach, along < (columns ? frame.maxY : frame.maxX) - reach else { return nil }
            // A window across several zones can end on two dividers in a row: the one beside the pointer.
            let place = columns ? min(max(along, zone.minY), zone.maxY) : min(max(along, zone.minX), zone.maxX)
            guard (columns ? divider.bounds.minY...divider.bounds.maxY : divider.bounds.minX...divider.bounds.maxX).contains(place) else { return nil }
            let edge = SharedEdge(divider: divider, leading: leading, inset: leading && !columns ? inset : 0)
            return distance(edge) <= reach ? edge : nil
        }.min { distance($0) < distance($1) }
    }

    /// The dividers that go along with a window of the zones `keys` resized from `before` to `after`, and where to: those its
    /// zone ends on at an edge that moved. None when both opposite edges moved (then it was moved, not resized).
    /// - Parameter pull: the pull at the window's own edge or corner. Only the edges it took along count.
    func dividersResized(zone keys: [String], from before: CGRect, to after: CGRect, pull: EdgePull? = nil, in bounds: CGRect,
                         inset: CGFloat = 0) -> [(divider: String, fraction: Double)] {
        guard let zone = region(ZoneID(display: "", keys: keys), in: bounds)?.frame else { return [] }
        return dividers(ending: zone, in: bounds).compactMap { divider, leading in
            let columns = divider.axis == .columns
            let first = columns ? after.minX - before.minX : after.minY - before.minY
            let last = columns ? after.maxX - before.maxX : after.maxY - before.maxY
            guard abs(leading ? first : last) > 2, abs(leading ? last : first) <= 2 else { return nil }
            if let pull, !pull.took(leading ? (columns ? .left : .top) : (columns ? .right : .bottom), from: before, to: after) { return nil }
            let coordinate = leading ? (columns ? after.minX : after.minY - inset) : (columns ? after.maxX : after.maxY)
            let origin = columns ? divider.bounds.minX : divider.bounds.minY
            return (divider.id, (coordinate - origin + 0.001) / (columns ? divider.bounds.width : divider.bounds.height))
        }
    }

    /// The dividers `zone` ends on, and whether it begins there (`leading`: its left or upper edge).
    private func dividers(ending zone: CGRect, in bounds: CGRect) -> [(divider: Divider, leading: Bool)] {
        geometry(in: bounds).dividers.flatMap { divider -> [(divider: Divider, leading: Bool)] in
            let columns = divider.axis == .columns
            // Another part of the layout can have a divider at the same height.
            let beside = columns ? divider.bounds.minY < zone.maxY && divider.bounds.maxY > zone.minY
                                 : divider.bounds.minX < zone.maxX && divider.bounds.maxX > zone.minX
            guard beside else { return [] }
            return [(columns ? zone.minX : zone.minY, true), (columns ? zone.maxX : zone.maxY, false)]
                .filter { $0.0 == divider.coordinate }.map { (divider, $0.1) }
        }
    }

    /// A zone of this layout, or an area over several, as a place on the screen.
    func place(of zone: ZoneID) -> ZonePlace? {
        region(zone, in: Self.labelBounds).map { ZonePlace(keys: zone.keys, frame: $0.frame) }
    }

    /// Where windows go when this layout takes over, for each of the places they come from.
    /// - A zone that this layout has too stays that zone. (Built-in layouts share their zones: "left" is left in all of them.)
    /// - Other windows go to the zone that takes up most of their old place. Of zones that take up the same, it is the one as far
    ///   on the way from the top left to the bottom right: left becomes top, and right becomes bottom.
    /// - Two that lay side by side don't share a zone while another one is empty that one of them reaches into.
    func zones(for places: some Sequence<ZonePlace>) -> [ZonePlace: [String]] {
        let zones = zones, own = Set(zones.map(\.id))
        let places = Set(places).sorted()
        func distance(_ place: ZonePlace, _ zone: Zone) -> CGFloat { abs(place.position - ZonePlace(keys: [zone.id], frame: zone.frame).position) }
        var result: [ZonePlace: [String]] = [:]
        for place in places {
            let best = zones.min { (-place.share(of: $0.frame), distance(place, $0)) < (-place.share(of: $1.frame), distance(place, $1)) }
            result[place] = own.isSuperset(of: place.keys) ? place.keys : [best!.id]
        }
        // One at a time, the shortest way first. The one further on moves, and the other keeps the zone.
        while true {
            let taken = Set(result.values.joined())
            let moves = places.reversed().filter { place in
                place.keys != result[place] && places.contains { result[$0] == result[place] && $0.share(of: place.frame) == 0 }
            }.flatMap { place in
                zones.filter { !taken.contains($0.id) && place.share(of: $0.frame) > 0 }.map { (place: place, zone: $0) }
            }
            guard let move = moves.min(by: { distance($0.place, $0.zone) < distance($1.place, $1.zone) }) else { return result }
            result[move.place] = [move.zone.id]
        }
    }

    var isValid: Bool {
        var ids: Set<String> = []
        var leafCount = 0
        func validate(_ node: ZoneNode, depth: Int) -> Bool {
            guard depth < Self.maximumZones else { return false }
            switch node {
            case .zone(let key):
                leafCount += 1
                return !key.isEmpty && ids.insert(key).inserted
            case .split(let id, _, let fraction, let first, let second):
                return !id.isEmpty && ids.insert(id).inserted && (0.15...0.85).contains(fraction)
                    && validate(first, depth: depth + 1) && validate(second, depth: depth + 1)
            }
        }
        return !id.isEmpty && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && validate(root, depth: 0) && (1...Self.maximumZones).contains(leafCount)
            && zones.allSatisfy { $0.frame.width >= 45 && $0.frame.height >= 45 }
    }
}

struct ZoneResizeSeam: Equatable, Sendable {
    struct ID: Equatable, Sendable {
        let display: String
        let divider: String
        let first: String
        let second: String
    }

    let display: String
    let divider: WindowLayout.Divider
    let first: WindowLayout.Zone
    let second: WindowLayout.Zone
    let span: ClosedRange<CGFloat>
    /// The whole continuous edge this seam is part of (see `WindowLayout.joiningEdges`); the line and its
    /// grip are drawn along it. `span` is still the stretch between this seam's two windows.
    var edge: ClosedRange<CGFloat>?

    var id: ID { ID(display: display, divider: divider.id, first: first.id, second: second.id) }
    var vertical: Bool { divider.axis == .columns }

    func distance(to point: CGPoint) -> CGFloat? {
        let along = vertical ? point.y : point.x
        guard along > span.lowerBound + 4, along < span.upperBound - 4 else { return nil }
        return abs((vertical ? point.x : point.y) - divider.coordinate)
    }

    func pointsBeside(_ point: CGPoint) -> (CGPoint, CGPoint) {
        let offset: CGFloat = 14
        if vertical {
            return (CGPoint(x: divider.coordinate - offset, y: point.y),
                    CGPoint(x: divider.coordinate + offset, y: point.y))
        }
        // Below a row divider the windows of a tab bar stack start under their strip: look below it.
        return (CGPoint(x: point.x, y: divider.coordinate - offset),
                CGPoint(x: point.x, y: divider.coordinate + offset + StackFrames.tabBarHeight))
    }
}

/// A stored layout, or nil if it can't be read: a later version may have stored something that this one doesn't know. So it
/// doesn't take the others along.
struct StoredLayout: Decodable {
    let layout: WindowLayout?

    init(from decoder: Decoder) {
        layout = try? WindowLayout(from: decoder)
    }
}

struct LayoutLibrary: Codable, Sendable {
    var saved: [WindowLayout] = []
    /// Customized built-in presets, keyed by preset ID. The built-in definition stays available for "Reset".
    var overrides: [String: WindowLayout] = [:]
    var selectedID = WindowLayout.halves.id

    init(saved: [WindowLayout] = [], overrides: [String: WindowLayout] = [:], selectedID: String = WindowLayout.halves.id) {
        self.saved = saved
        self.overrides = overrides
        self.selectedID = selectedID
    }

    // Decoded by hand so libraries saved before `overrides` existed still load.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        saved = try container.decodeIfPresent([StoredLayout].self, forKey: .saved)?.compactMap(\.layout) ?? []
        overrides = try container.decodeIfPresent([String: StoredLayout].self, forKey: .overrides)?.compactMapValues(\.layout) ?? [:]
        selectedID = try container.decodeIfPresent(String.self, forKey: .selectedID) ?? WindowLayout.halves.id
    }

    var layouts: [WindowLayout] { WindowLayout.presets.map { overrides[$0.id] ?? $0 } + saved }
    /// The layout chosen as the library's own last (`selectedID`). Displays without an assignment no longer use
    /// it (they use `unassigned`); it is kept for the one-time move to that (`WorkspaceLibrary.pinUnassigned`).
    var selected: WindowLayout {
        layouts.first(where: { $0.id == selectedID }) ?? .halves
    }

    /// The layout of a display that has no layout of its own: Equal Halves, as the user edited it.
    var unassigned: WindowLayout {
        layouts.first(where: { $0.id == WindowLayout.halves.id }) ?? .halves
    }

    static func isPreset(_ id: String) -> Bool {
        WindowLayout.presets.contains { $0.id == id }
    }

    func isCustomized(_ id: String) -> Bool { overrides[id] != nil }

    func nameAvailable(_ name: String) -> Bool {
        !name.isEmpty && !layouts.contains { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    mutating func update(_ layout: WindowLayout, select: Bool = true) {
        if let preset = WindowLayout.presets.first(where: { $0.id == layout.id }) {
            overrides[layout.id] = layout == preset ? nil : layout
        } else if let index = saved.firstIndex(where: { $0.id == layout.id }) {
            saved[index] = layout
        } else {
            saved.append(layout)
        }
        if select { selectedID = layout.id }
    }

    /// Deletes a saved layout, or restores a customized preset to its built-in definition.
    mutating func remove(_ id: String) {
        overrides[id] = nil
        saved.removeAll { $0.id == id }
        if !layouts.contains(where: { $0.id == selectedID }) { selectedID = WindowLayout.halves.id }
    }

    static func restore(from data: Data?, legacyName: String? = nil) -> Self {
        if let data, var library = try? JSONDecoder().decode(Self.self, from: data) {
            var ids = Set(WindowLayout.presets.map(\.id))
            library.overrides = library.overrides.filter { ids.contains($0.key) && $0.value.id == $0.key && $0.value.isValid }
            library.saved = library.saved.filter { $0.isValid && ids.insert($0.id).inserted }
            if !ids.contains(library.selectedID) { library.selectedID = WindowLayout.halves.id }
            return library
        }
        return Self(selectedID: WindowLayout.presets.first(where: { $0.name == legacyName })?.id ?? WindowLayout.halves.id)
    }
}

extension CGRect {
    /// True when a window at this frame is where it was asked to be at `target`, allowing for apps that
    /// size their windows in steps (a terminal's rows) or round to their own sizes: the same top-left
    /// corner, and at most `stepTolerance` smaller than asked, never larger.
    func approximates(_ target: CGRect, stepTolerance: CGFloat = 32) -> Bool {
        guard abs(minX - target.minX) <= 2, abs(minY - target.minY) <= 2 else { return false }
        return width <= target.width + 2 && width >= target.width - stepTolerance
            && height <= target.height + 2 && height >= target.height - stepTolerance
    }

    func matchesWindowFrame(_ other: CGRect, tolerance: CGFloat = 2) -> Bool {
        return abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(maxX - other.maxX) <= tolerance && abs(maxY - other.maxY) <= tolerance
    }
}

struct StackPillPlacement {
    static func approach(_ current: CGFloat, target: CGFloat, response: Double, elapsed: TimeInterval) -> CGFloat {
        let remaining = (current - target) * exp(-response * max(0, elapsed))
        return abs(remaining) <= 0.001 ? target : target + remaining
    }

    /// Where a pill sits in its zone until it is dragged (Settings → Window Stacks → Pill → Position): in the middle of
    /// the top, or upright (docked) halfway down the left or the right side.
    enum Position: String, CaseIterable, Sendable {
        case left, center, right

        var side: ZoneSide? {
            switch self {
            case .left: .left
            case .center: nil
            case .right: .right
            }
        }
    }

    /// The narrow border of its zone a pill is never dragged into. What is left is the room it has (`room`).
    static let border: CGFloat = 7
    /// The Offset setting: how far a pill keeps from the top of its zone, or from the side it is docked to.
    static let offsets: ClosedRange<CGFloat> = 0...100

    static func room(in zone: CGRect) -> CGRect { zone.insetBy(dx: border, dy: border) }

    /// The setting this placement started from. A drag (`remember`) and a dock win until it changes.
    private(set) var position: Position
    var offset: CGFloat
    /// The pill's middle, as a share of the room it has.
    private(set) var anchor: CGPoint
    /// The user has moved it along the top, or away from there.
    private(set) var isDragged = false
    var dock: ZoneSide?

    init(position: Position = .center, offset: CGFloat = border) {
        self.position = position
        self.offset = offset
        dock = position.side
        anchor = CGPoint(x: 0.5, y: position.side == nil ? 1 : 0.5)
    }

    /// The Position setting changed: the pill goes to the new spot, forgetting where it was dragged and
    /// any dock. Returns true when that happened.
    @discardableResult
    mutating func apply(_ position: Position) -> Bool {
        guard position != self.position else { return false }
        self = StackPillPlacement(position: position, offset: offset)
        return true
    }

    func center(in room: CGRect) -> CGPoint {
        CGPoint(x: room.minX + anchor.x * room.width, y: room.minY + anchor.y * room.height)
    }

    mutating func remember(_ center: CGPoint, in room: CGRect) {
        isDragged = true
        anchor = CGPoint(x: min(max((center.x - room.minX) / room.width, 0), 1),
                         y: min(max((center.y - room.minY) / room.height, 0), 1))
    }

    /// The frame of the pill at `size` in its zone (AppKit coordinates, y up): docked to `side`, or flat. It is never outside
    /// the zone, whatever the offset.
    /// - Parameter moving: where its middle is while it is dragged.
    func frame(size: CGSize, dock side: ZoneSide? = nil, moving: CGPoint? = nil, in room: CGRect) -> CGRect {
        let size = CGSize(width: min(size.width, room.width), height: min(size.height, room.height))
        let center = moving ?? center(in: room), further = offset - Self.border
        let x = switch side {
        case .left: min(room.minX + further, room.maxX - size.width)
        case .right: max(room.maxX - size.width - further, room.minX)
        case nil: min(max(center.x - size.width / 2, room.minX), room.maxX - size.width)
        }
        // Along the top, until it is dragged.
        let y = side == nil && moving == nil && !isDragged ? max(room.maxY - size.height - further, room.minY)
            : min(max(center.y - size.height / 2, room.minY), room.maxY - size.height)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    static func magnetizeCenter(_ center: CGPoint, in bounds: CGRect, dock: ZoneSide?,
                                captured: inout Bool) -> CGPoint {
        let offset = dock == nil ? center.x - bounds.midX : center.y - bounds.midY
        captured = abs(offset) <= (captured ? 18 : 10)
        guard captured else { return center }
        return dock == nil ? CGPoint(x: bounds.midX, y: center.y) : CGPoint(x: center.x, y: bounds.midY)
    }

    static func edgeGap(at x: CGFloat, on side: ZoneSide, in bounds: CGRect) -> CGFloat {
        side == .left ? x - bounds.minX : bounds.maxX - x
    }

    static func edgeCaptureDistance(expandedWidth: CGFloat, in bounds: CGRect) -> CGFloat {
        // Leave room to undock in zones where the horizontal pill fills most of the width.
        min(expandedWidth / 2 + 18, bounds.width * 0.35)
    }

    static func hoverBounds(_ frame: CGRect, expanded: Bool) -> CGRect {
        let inset: CGFloat = expanded ? 17 : 7
        return frame.insetBy(dx: -inset, dy: -inset)
    }
}

struct DisplayLayouts: Equatable, Sendable {
    var fallback: WindowLayout = .halves
    var assigned: [String: WindowLayout] = [:]

    func layout(for display: String) -> WindowLayout {
        assigned[display] ?? fallback
    }

    /// One divider of the layout on `display` moved to `fraction`: the layouts after that, and the changed one. The window
    /// code and the app go from one step of a drag to the next by this, so both have to come to the same.
    func resizing(display: String, divider: String, fraction: Double) -> (DisplayLayouts, WindowLayout)? {
        let original = layout(for: display)
        var changed = original
        changed.root = original.root.resizing(divider, to: fraction)
        guard changed != original, changed.isValid else { return nil }
        var result = self
        result.assigned[display] = changed
        return (result, changed)
    }
}

/// The display the Layout menu is about: the one in use, each time the menu opens. Picking another one there closes the menu, so that one
/// stays as long as the menu opens again within a minute.
struct MenuDisplay {
    static let stays = 60.0

    private(set) var id: String?
    private var pickedAt: Double?

    mutating func pick(_ id: String, at time: Double) {
        self.id = id
        pickedAt = time
    }

    mutating func open(window: String?, pointer: String?, among displays: [String], at time: Double) {
        if let id, let pickedAt, displays.contains(id), time - pickedAt < Self.stays {
            self.pickedAt = time
        } else {
            pickedAt = nil
            id = Self.inUse(window: window, pointer: pointer, among: displays)
        }
    }

    /// The one the window in front is on. Without a window, or while its app hasn't said, the one the pointer is on.
    static func inUse(window: String?, pointer: String?, among displays: [String]) -> String? {
        [window, pointer].compactMap { $0 }.first(where: displays.contains) ?? displays.first
    }
}

struct WorkspaceProfile: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    let assignments: [String: String]
}

struct WorkspaceLibrary: Codable, Sendable {
    var assignments: [String: String] = [:]
    var profiles: [WorkspaceProfile] = []

    func layouts(in library: LayoutLibrary, adjusted: [String: WindowLayout] = [:]) -> DisplayLayouts {
        let catalog = Dictionary(uniqueKeysWithValues: library.layouts.map { ($0.id, $0) })
        var assigned = assignments.compactMapValues { catalog[$0] }
        // A per-display adjustment refines the layout that display uses. It never replaces a different
        // layout, so a stale adjustment cannot bring an old layout back after the assignment changes.
        for (display, layout) in adjusted where (assigned[display] ?? library.unassigned).id == layout.id {
            assigned[display] = layout
        }
        // A display Multisway has no layout for (never seen, or never given one) uses Equal Halves.
        return DisplayLayouts(fallback: library.unassigned, assigned: assigned)
    }

    /// The layout id a display without an assignment uses (`layouts(in:)`), for `capturedAssignments`.
    static var unassignedID: String { WindowLayout.halves.id }

    /// Once, when displays without a layout of their own stopped following the library's selected layout and got
    /// Equal Halves instead: each connected display that has no assignment is pinned to the layout it showed until
    /// then (`shown`, the library's selected layout), so nothing on screen changes. Nothing is pinned when that
    /// was Equal Halves already, and existing assignments are never touched. Returns whether anything changed.
    @discardableResult
    mutating func pinUnassigned(_ displays: [String], shown: String) -> Bool {
        guard shown != Self.unassignedID else { return false }
        var changed = false
        for display in displays where assignments[display] == nil {
            assignments[display] = shown
            changed = true
        }
        return changed
    }

    func capturedAssignments(for displays: [WindowDisplay], fallback: String) -> [String: String] {
        var result = assignments
        for display in displays where result[display.id] == nil {
            result[display.id] = fallback
        }
        return result
    }

    func nameAvailable(_ name: String, excluding id: UUID? = nil) -> Bool {
        !name.isEmpty && !profiles.contains { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    static func restore(from data: Data?) -> Self {
        guard let data, let library = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return library
    }
}

// MARK: - Splitting a window out of its zone

/// Where a window split out of its stack goes: the right half or the lower half of its zone.
enum ZoneSplitSide: String, CaseIterable, Sendable {
    case right, below

    var axis: SplitAxis { self == .right ? .columns : .rows }
    var title: String { self == .right ? "Split Right" : "Split Below" }

    /// Whether a window whose known minimum size is `minimum` can't take `frame`, its half after this split.
    /// Only the dimension the split halves counts (width for Split Right, height for Split Below): a window
    /// already wider than its whole zone (Spotify, 1168 pt in a 1097 pt zone) keeps its own width either way,
    /// so it never stands in the way of Split Below.
    func blocks(minimum: CGSize, in frame: CGRect) -> Bool {
        self == .right ? minimum.width > frame.width + 2 : minimum.height > frame.height + 2
    }
}

extension ZoneNode {
    /// Replaces zone `key` with two halves along `axis`: `key` keeps the first (left or upper) half and
    /// `newKey` takes the second.
    func splitting(_ key: String, axis: SplitAxis, newKey: String, splitID: String) -> Self {
        switch self {
        case .zone(let id) where id == key:
            return .split(id: splitID, axis: axis, fraction: 0.5, first: self, second: .zone(newKey))
        case .split(let id, let direction, let fraction, let first, let second):
            return .split(id: id, axis: direction, fraction: fraction,
                          first: first.splitting(key, axis: axis, newKey: newKey, splitID: splitID),
                          second: second.splitting(key, axis: axis, newKey: newKey, splitID: splitID))
        default:
            return self
        }
    }
}

extension WindowLayout {
    /// Each half of a split zone must be at least this long, so the windows in it stay usable.
    static let minimumSplitLength: CGFloat = 240

    enum SplitProblem: Error, Equatable {
        case unknownZone, tooManyZones, tooSmall

        var reason: String {
            switch self {
            case .unknownZone: "That zone isn’t in this layout."
            case .tooManyZones: "This layout already has \(WindowLayout.maximumZones) zones."
            case .tooSmall: "This zone is too small to halve."
            }
        }
    }

    /// The layout with zone `key` halved: `key` keeps the left or upper half, `newKey` is the other.
    func splitting(_ key: String, side: ZoneSplitSide, newKey: String, splitID: String,
                   in bounds: CGRect) -> Result<WindowLayout, SplitProblem> {
        let zones = geometry(in: bounds).zones
        guard let zone = zones.first(where: { $0.id == key }) else { return .failure(.unknownZone) }
        guard zones.count < Self.maximumZones else { return .failure(.tooManyZones) }
        let length = side == .right ? zone.frame.width : zone.frame.height
        guard (length / 2).rounded(.down) >= Self.minimumSplitLength else { return .failure(.tooSmall) }
        var split = self
        split.root = root.splitting(key, axis: side.axis, newKey: newKey, splitID: splitID)
        guard split.isValid else { return .failure(.tooSmall) }
        return .success(split)
    }
}

// MARK: - Combining the zones on both sides of a divider

extension ZoneNode {
    /// The split with this id.
    func split(_ id: String) -> ZoneNode? {
        guard case .split(let splitID, _, _, let first, let second) = self else { return nil }
        return splitID == id ? self : first.split(id) ?? second.split(id)
    }

    /// The tree with split `id` replaced by `replacement`.
    func replacingSplit(_ id: String, with replacement: ZoneNode) -> ZoneNode {
        guard case .split(let splitID, let axis, let fraction, let first, let second) = self else { return self }
        if splitID == id { return replacement }
        return .split(id: splitID, axis: axis, fraction: fraction,
                      first: first.replacingSplit(id, with: replacement),
                      second: second.replacingSplit(id, with: replacement))
    }

    /// The id of the split whose two sides are exactly zone `key` and one other single zone.
    func pairSplit(of key: String) -> String? {
        guard case .split(let id, _, _, let first, let second) = self else { return nil }
        if case .zone(let a) = first, case .zone(let b) = second, a == key || b == key { return id }
        return first.pairSplit(of: key) ?? second.pairSplit(of: key)
    }
}

extension WindowLayout {
    /// Every zone on both sides of divider `id` merged into one. Together they always form a rectangle
    /// (the divider's split), so a divider with one zone on one side and two on the other combines all
    /// three. The first zone (left or uppermost) keeps its key, as the zone editor's Merge does; the
    /// others are returned in layout order.
    func combining(divider id: String) -> (layout: WindowLayout, kept: String, removed: [String])? {
        guard let split = root.split(id) else { return nil }
        let leaves = split.leaves
        guard let kept = leaves.first, leaves.count >= 2 else { return nil }
        var combined = self
        combined.root = root.replacingSplit(id, with: .zone(kept))
        return combined.isValid ? (combined, kept, Array(leaves.dropFirst())) : nil
    }
}
