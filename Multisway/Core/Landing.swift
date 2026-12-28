import CoreGraphics

/// Follows a window that was asked for a new frame and isn't there yet.
///
/// Nearly every window takes a new frame at once. One that doesn't is either still on its way (its app is busy, applies
/// a new size late, or macOS lets its windows glide), or it keeps a size of its own (a smallest size, a fixed one). At
/// first the two look the same. So nothing is decided until the window has come to rest: a slow window taken for one
/// that refuses would be remembered as unable to shrink, and moved about while its new size is still coming.
struct Landing: Equatable, Sendable {
    enum Verdict: Equatable, Sendable {
        /// It is where it was asked to be, give or take its app's size steps.
        case landed
        /// Nothing is certain yet: look again after so many seconds.
        case onItsWay(Double)
        /// It rests at another size than asked, and glides. Ask once more: a move that follows a resize replaces it then,
        /// and the window stops half way, or doesn't start.
        case unfinished
        /// It rests, but not where a window of its size belongs. Move it there and look again.
        case misplaced(CGPoint)
        /// It has come to rest at a size of its own.
        case keepsOwnSize
        /// Its app hasn't answered, or the window hasn't come to rest, for `limit`: left alone.
        case givenUp
    }

    /// A window that has changed its size and then kept it this long has given its answer.
    static let rest = 0.2
    /// A window whose size hasn't changed at all is lined up with its zone after this, and may still take the size.
    static let lineUp = 0.6
    /// A window whose size hasn't changed for this long keeps it.
    static let patience = 2.5
    /// Nothing is followed for longer than this.
    static let limit = 10.0
    /// While a window glides, its app names the frame it is on the way to as the one it has. So it has to name it this long.
    static let glide = 0.35
    /// How often a window that rests is asked again for its size, or moved.
    static let retries = 3

    let target: CGRect
    /// The whole zone, and its display: where the window goes when it keeps a size of its own. Nil for a window in no
    /// zone, which goes to `target`'s corner whatever its size.
    let zone: CGRect?
    let display: WindowDisplay?
    /// Its size when it was asked.
    let before: CGSize
    /// False for a window whose app says its size can't be changed.
    let isResizable: Bool
    /// macOS lets the windows of its app glide, or may do so.
    let glides: Bool
    let began: Double

    private(set) var last: CGRect?
    /// When its size last changed, its app last didn't answer, or it was asked again inside.
    private(set) var stirred: Double
    /// Its size isn't the one it had when it was asked.
    private(set) var hasAnswered = false
    /// The size it rested at when it was asked once more.
    private(set) var kept: CGSize?
    private(set) var asked = 0
    private(set) var moved = 0
    /// Asked again or moved just now: nothing is made of its frame until then.
    private(set) var pausedUntil = 0.0
    /// Since when it has been where it was asked to be.
    private(set) var arrived: Double?

    init(target: CGRect, zone: CGRect?, display: WindowDisplay?, before: CGSize, isResizable: Bool = true, glides: Bool = false,
         at time: Double) {
        self.target = target
        self.zone = zone
        self.display = display
        self.before = before
        self.isResizable = isResizable
        self.glides = glides
        began = time
        stirred = time
    }

    /// What the window's frame says now. Nil when its app doesn't answer.
    mutating func look(_ frame: CGRect?, at time: Double) -> Verdict {
        guard time - began < Self.limit else { return .givenUp }
        let next = Verdict.onItsWay(time - stirred < 0.75 ? 0.08 : 0.2)
        guard let frame else {
            stirred = time
            return next
        }
        func differs(_ a: CGSize, _ b: CGSize, by points: CGFloat) -> Bool {
            abs(a.width - b.width) > points || abs(a.height - b.height) > points
        }
        let stays = last.map { abs($0.minX - frame.minX) <= 0.5 && abs($0.minY - frame.minY) <= 0.5 } ?? false
        if differs(frame.size, last?.size ?? before, by: 0.5) { stirred = time }
        last = frame
        if differs(frame.size, before, by: 2) { hasAnswered = true }
        if frame.matchesWindowFrame(target) { return .landed }

        let hasSize = !differs(frame.size, target.size, by: 2)
        let answered = hasAnswered || hasSize || !isResizable
        let rested = time - stirred
        // At its new size it only has to stand still. With another one it may still be on its way there.
        guard stays, time >= pausedUntil, hasSize || rested >= (answered ? Self.rest : Self.lineUp) else { return next }
        func isOff(_ place: CGPoint) -> Bool { abs(frame.minX - place.x) > 2 || abs(frame.minY - place.y) > 2 }
        let place = if let zone, let display { StackFrames.keptSizeFrame(size: frame.size, target: target, zone: zone, on: display).origin }
            else { target.origin }
        if glides, isResizable, !hasSize, asked < Self.retries, kept.map({ differs(frame.size, $0, by: 2) }) ?? true {
            // First to its place: macOS keeps a part of every window on the display, and one that sticks out gets another
            // size than it was asked for.
            if isOff(target.origin), isOff(place), moved < Self.retries {
                moved += 1
                pausedUntil = time + Self.rest
                return .misplaced(target.origin)
            }
            kept = frame.size
            asked += 1
            pausedUntil = time + Self.rest
            return .unfinished
        }
        if isOff(place), moved < Self.retries {
            moved += 1
            pausedUntil = time + Self.rest
            return .misplaced(place)
        }
        if frame.approximates(target) { return .landed }
        return rested >= (answered ? Self.rest : Self.patience) ? .keepsOwnSize : next
    }
}
