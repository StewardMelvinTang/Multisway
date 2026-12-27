import CoreGraphics

/// A layout as three columns, each with an upper and a lower part. All built-in layouts are such, so five numbers describe
/// each: where the first and the second column end, and how tall the upper part of each is. The welcome screen turns one into
/// another by moving these numbers, and so zones never overlap on the way.
struct LayoutShape: Equatable, Sendable {
    /// 0…1. With fewer columns, some have no width: two are the first and the last, one is the first.
    private(set) var ends = (first: 1.0, second: 1.0)
    /// 0…1. A column that isn't divided has only an upper part.
    private(set) var upper = [1.0, 1, 1]

    /// A layout that isn't built like this, because somebody changed it, gives the built-in one with the same name.
    init(_ layout: WindowLayout) {
        guard let shape = Self(zones: layout.zones.map(\.frame)) else {
            self = WindowLayout.presets.first { $0.id == layout.id }.flatMap { Self(zones: $0.zones.map(\.frame)) } ?? Self()
            return
        }
        self = shape
    }

    private init() {}

    private init?(zones: [CGRect]) {
        guard let size = zones.reduce(nil, { $0?.union($1) ?? $1 })?.size else { return nil }
        let columns = Dictionary(grouping: zones, by: \.minX).sorted { $0.key < $1.key }.map { $0.value.sorted { $0.minY < $1.minY } }
        guard columns.count <= 3, columns.allSatisfy({ parts in parts.count <= 2 && parts.allSatisfy { $0.width == parts[0].width } }),
              columns.reduce(0, { $0 + $1[0].width }) == size.width else { return nil }
        let shares = columns.map { Double($0[0].height / size.height) }
        switch columns.count {
        case 1: upper = [shares[0], 1, 1]
        case 2:
            ends = (columns[0][0].maxX / size.width, columns[0][0].maxX / size.width)
            upper = [shares[0], 1, shares[1]]
        default:
            ends = (columns[0][0].maxX / size.width, columns[1][0].maxX / size.width)
            upper = shares
        }
    }

    private var widths: [Double] { [ends.first, ends.second - ends.first, 1 - ends.second] }

    /// The upper and the lower part of each column, from left to right, 0…1 each way. Some are empty.
    var cells: [CGRect] {
        zip([0, ends.first, ends.second], zip(widths, upper)).flatMap { x, column in
            [CGRect(x: x, y: 0, width: column.0, height: column.1), CGRect(x: x, y: column.1, width: column.0, height: 1 - column.1)]
        }
    }

    /// The number of the zone in each cell, as the app counts them. Nil in an empty one.
    var numbers: [Int?] {
        var last = 0
        return cells.map { cell in
            guard cell.width > 0.001, cell.height > 0.001 else { return nil }
            last += 1
            return last
        }
    }

    func mixed(with other: Self, _ amount: Double) -> Self {
        func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * amount }
        var shape = self
        shape.ends = (mix(ends.first, other.ends.first), mix(ends.second, other.ends.second))
        shape.upper = zip(upper, other.upper).map(mix)
        return shape
    }

    /// Where the way to `other` begins and ends. A column that opens or closes keeps its parts meanwhile.
    func path(to other: Self) -> (from: Self, to: Self) {
        var from = self, to = other
        for column in 0..<3 {
            if widths[column] < 0.001 {
                from.upper[column] = other.upper[column]
            } else if other.widths[column] < 0.001 {
                to.upper[column] = upper[column]
            }
        }
        return (from, to)
    }

    static func == (one: Self, other: Self) -> Bool { one.ends == other.ends && one.upper == other.upper }
}
