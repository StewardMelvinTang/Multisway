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
        var zones: [Zone] = []
        var dividers: [Divider] = []
        func visit(_ node: ZoneNode, in frame: CGRect, horizontal: String?, vertical: String?) {
            switch node {
            case .zone(let id):
                let title = [vertical, horizontal].compactMap { $0 }.joined(separator: " ")
                zones.append(Zone(id: id, title: title.isEmpty ? "Full" : title, frame: frame))
            case .split(let id, let axis, let fraction, let first, let second):
                if axis == .columns {
                    let width = (frame.width * fraction).rounded(.down)
                    dividers.append(Divider(id: id, axis: axis, fraction: fraction, bounds: frame,
                                            coordinate: frame.minX + width))
                    visit(first, in: CGRect(x: frame.minX, y: frame.minY, width: width, height: frame.height),
                          horizontal: "Left", vertical: vertical)
                    visit(second, in: CGRect(x: frame.minX + width, y: frame.minY, width: frame.width - width, height: frame.height),
                          horizontal: "Right", vertical: vertical)
                } else {
                    let height = (frame.height * fraction).rounded(.down)
                    dividers.append(Divider(id: id, axis: axis, fraction: fraction, bounds: frame,
                                            coordinate: frame.minY + height))
                    visit(first, in: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height),
                          horizontal: horizontal, vertical: "Upper")
                    visit(second, in: CGRect(x: frame.minX, y: frame.minY + height, width: frame.width, height: frame.height - height),
                          horizontal: horizontal, vertical: "Lower")
                }
            }
        }
        visit(root, in: bounds, horizontal: nil, vertical: nil)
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
        let frames = groups.compactMap { keys -> (keys: [String], frame: CGRect)? in
            region(ZoneID(display: display.id, keys: keys), in: display.usableBounds).map { (keys, $0.frame) }
        }
        return geometry.dividers.flatMap { divider -> [ZoneResizeSeam] in
            let columns = divider.axis == .columns
            func ends(_ zone: Zone, leadingSide: Bool) -> Bool {
                let edge: (CGRect) -> CGFloat = { rect in
                    leadingSide ? (columns ? rect.maxX : rect.maxY) : (columns ? rect.minX : rect.minY)
                }
                return edge(zone.frame) == divider.coordinate
                    && frames.contains { $0.keys.contains(zone.id) && edge($0.frame) == divider.coordinate }
            }
            let leading = geometry.zones.filter { ends($0, leadingSide: true) }
            let trailing = geometry.zones.filter { ends($0, leadingSide: false) }
            return leading.flatMap { first in
                trailing.compactMap { second in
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
        }
    }

    /// - Parameter topInset: how far a window sits below the top of the zone with this key (the tab
    ///   bar strip); the window's frame is matched, and its top edge grabbed, that far down.
    func sharedEdge(at point: CGPoint, of frame: CGRect, in bounds: CGRect,
                    topInset: (String) -> CGFloat = { _ in 0 }) -> SharedEdge? {
        sharedEdge(at: point, of: frame, in: bounds, spans: [], topInset: { topInset($0[0]) })
    }

    /// - Parameters:
    ///   - spans: the zone groups that windows span (two or more keys each). A window that fills one of
    ///     them can be resized along the dividers its outer edges lie on, like a window in one zone.
    ///   - topInset: how far a window sits below the top of the zone or span with these keys.
    func sharedEdge(at point: CGPoint, of frame: CGRect, in bounds: CGRect, spans: [[String]],
                    topInset: ([String]) -> CGFloat) -> SharedEdge? {
        let reach: CGFloat = 8
        let geometry = geometry(in: bounds)
        let areas = geometry.zones.map { (keys: [$0.id], frame: $0.frame) } + spans.compactMap { keys in
            region(ZoneID(display: "", keys: keys), in: bounds).map { (keys: keys, frame: $0.frame) }
        }
        guard let zone = areas.first(where: { area in
            let inset = topInset(area.keys)
            return CGRect(x: area.frame.minX, y: area.frame.minY + inset, width: area.frame.width,
                          height: area.frame.height - inset).matchesWindowFrame(frame)
        }) else { return nil }
        let inset = topInset(zone.keys)
        return geometry.dividers.compactMap { divider -> SharedEdge? in
            let columns = divider.axis == .columns
            let along = columns ? point.y : point.x
            let across = columns ? point.x : point.y
            let low = columns ? zone.frame.minY + inset : zone.frame.minX
            let high = columns ? zone.frame.maxY : zone.frame.maxX
            let leading = columns ? zone.frame.minX : zone.frame.minY
            let trailing = columns ? zone.frame.maxX : zone.frame.maxY
            let span = columns ? divider.bounds.minY...divider.bounds.maxY : divider.bounds.minX...divider.bounds.maxX
            // The window's own edge: the top one is `inset` below a row divider above the zone.
            let edge = !columns && divider.coordinate == leading ? divider.coordinate + inset : divider.coordinate
            guard along > low + reach, along < high - reach, span.contains(along),
                  abs(across - edge) <= reach,
                  divider.coordinate == leading || divider.coordinate == trailing else { return nil }
            let isLeading = divider.coordinate == leading
            return SharedEdge(divider: divider, leading: isLeading, inset: isLeading && !columns ? inset : 0)
        }.min { first, second in
            func distance(_ edge: SharedEdge) -> CGFloat {
                abs((edge.divider.axis == .columns ? point.x : point.y) - edge.divider.coordinate - edge.inset)
            }
            return distance(first) < distance(second)
        }
    }

    func destination(for source: ZoneID, on display: String, from oldLayout: Self?) -> ZoneID {
        let matching = ZoneID(display: display, keys: source.keys)
        if region(matching, in: Self.labelBounds) != nil { return matching }
        if let old = oldLayout?.region(source, in: Self.labelBounds)?.frame,
           let replacement = zone(at: CGPoint(x: old.midX, y: old.midY), in: Self.labelBounds) {
            return ZoneID(display: display, key: replacement.id)
        }
        return ZoneID(display: display, key: zones[0].id)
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
        return (CGPoint(x: point.x, y: divider.coordinate - offset),
                CGPoint(x: point.x, y: divider.coordinate + offset))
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
        saved = try container.decodeIfPresent([WindowLayout].self, forKey: .saved) ?? []
        overrides = try container.decodeIfPresent([String: WindowLayout].self, forKey: .overrides) ?? [:]
        selectedID = try container.decodeIfPresent(String.self, forKey: .selectedID) ?? WindowLayout.halves.id
    }

    var layouts: [WindowLayout] { WindowLayout.presets.map { overrides[$0.id] ?? $0 } + saved }
    var selected: WindowLayout {
        layouts.first(where: { $0.id == selectedID }) ?? .halves
    }

    static func isPreset(_ id: String) -> Bool {
        WindowLayout.presets.contains { $0.id == id }
    }

    func isCustomized(_ id: String) -> Bool { overrides[id] != nil }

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

    var anchor = CGPoint(x: 0.5, y: 1)
    var dock: ZoneSide?

    func center(in bounds: CGRect) -> CGPoint {
        CGPoint(x: bounds.minX + anchor.x * bounds.width,
                y: bounds.minY + anchor.y * bounds.height)
    }

    mutating func remember(_ center: CGPoint, in bounds: CGRect) {
        anchor = CGPoint(x: min(max((center.x - bounds.minX) / bounds.width, 0), 1),
                         y: min(max((center.y - bounds.minY) / bounds.height, 0), 1))
    }

    static func frame(size: CGSize, near center: CGPoint, dock: ZoneSide? = nil,
                      in bounds: CGRect) -> CGRect {
        let size = CGSize(width: min(size.width, bounds.width), height: min(size.height, bounds.height))
        let x = switch dock {
        case .left: bounds.minX
        case .right: bounds.maxX - size.width
        case nil: min(max(center.x - size.width / 2, bounds.minX), bounds.maxX - size.width)
        }
        let y = min(max(center.y - size.height / 2, bounds.minY), bounds.maxY - size.height)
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

    func resizing(display: String, divider: String, fraction: Double) -> (DisplayLayouts, WindowLayout)? {
        let original = layout(for: display)
        var changed = original
        changed.root = original.root.resizing(divider, to: fraction)
        guard changed != original, changed.isValid else { return nil }
        var result = self
        if WindowLayout.presets.contains(where: { $0.id == changed.id }) {
            result.assigned[display] = changed
        } else {
            if result.fallback.id == changed.id { result.fallback = changed }
            result.assigned = result.assigned.mapValues { $0.id == changed.id ? changed : $0 }
        }
        return (result, changed)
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
        for (display, layout) in adjusted where (assigned[display] ?? library.selected).id == layout.id {
            assigned[display] = layout
        }
        return DisplayLayouts(fallback: library.selected, assigned: assigned)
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
