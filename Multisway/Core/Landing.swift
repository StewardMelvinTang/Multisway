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
        /// It rests at another size than asked, and may have missed that or refused it only where it was. Ask once more.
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
    /// Its size when it was asked. Nil when its app was too busy to say: then the first one it shows.
    private(set) var before: CGSize?
    /// False for a window whose app says its size can't be changed.
    let isResizable: Bool
    /// It may not do what it was asked. While windows glide, a move that follows a resize replaces it, and the window stops
    /// half way or doesn't start. And a busy app can miss a request altogether.
    let isUnsure: Bool
    /// It was asked from inside the display's usable area already. Browser windows take no new size while they reach past it.
    let wasInside: Bool
    /// The size it has is the smallest it has shown before, so no late answer is expected of it.
    let isKnownToKeep: Bool
    /// It was asked for other sizes shortly before. What it shows first may be what its app made of those.
    let mayLag: Bool
    let began: Double

    private(set) var last: CGRect?
    /// When its size last changed, its app last didn't answer, or it was asked again inside.
    private(set) var stirred: Double
    /// Its size isn't the one it had when it was asked.
    private(set) var hasAnswered = false
    /// The size it rested at when it was asked once more.
    private(set) var kept: CGSize?
    private(set) var asked = 0
    /// It hadn't answered, and was asked once more.
    private(set) var isRepeated = false
    private(set) var moved = 0
    /// Asked again or moved just now: nothing is made of its frame until then.
    private(set) var pausedUntil = 0.0
    /// Since when it has been where it was asked to be.
    private(set) var arrived: Double?

    init(target: CGRect, zone: CGRect?, display: WindowDisplay?, before: CGSize?, isResizable: Bool = true, isUnsure: Bool = false,
         wasInside: Bool = false, isKnownToKeep: Bool = false, mayLag: Bool = false, at time: Double) {
        self.target = target
        self.zone = zone
        self.display = display
        self.before = before
        self.isResizable = isResizable
        self.isUnsure = isUnsure
        self.wasInside = wasInside
        self.isKnownToKeep = isKnownToKeep
        self.mayLag = mayLag
        began = time
        stirred = time
    }

    /// What the window's frame says now. Nil when its app doesn't answer. `isEarlier`: that is a size it was asked for
    /// before this one. Its app is slow and takes them in turn, so the new size is still to come.
    mutating func look(_ frame: CGRect?, isEarlier: Bool = false, at time: Double) -> Verdict {
        guard time - began < Self.limit else { return .givenUp }
        let next = Verdict.onItsWay(time - stirred < 0.75 ? 0.08 : 0.2)
        guard let frame else {
            stirred = time
            return next
        }
        let before = before ?? frame.size
        self.before = before
        func differs(_ a: CGSize, _ b: CGSize, by points: CGFloat) -> Bool {
            abs(a.width - b.width) > points || abs(a.height - b.height) > points
        }
        let stays = last.map { abs($0.minX - frame.minX) <= 0.5 && abs($0.minY - frame.minY) <= 0.5 } ?? false
        if differs(frame.size, last?.size ?? before, by: 0.5) { stirred = time }
        last = frame
        if differs(frame.size, before, by: 2) { hasAnswered = true }
        if frame.matchesWindowFrame(target) {
            arrived = arrived ?? time
            return !isUnsure || time - (arrived ?? time) >= Self.glide ? .landed : next
        }
        arrived = nil

        let hasSize = !differs(frame.size, target.size, by: 2)
        let answered = hasAnswered && !isEarlier || hasSize || !isResizable
        let rested = time - stirred
        // It hasn't answered, and would reach past the usable area at its place. Browser windows take no new size out there.
        // So it goes inside, with all of its size, and is asked once more. Also when it was asked inside before, but its app said
        // nothing (nobody knows whether it got that) or gave it an earlier size since, and that may be what reaches past.
        let inside = answered || isRepeated || wasInside && !isUnsure && !hasAnswered ? nil : display.flatMap {
            StackFrames.stagingOrigin(observed: frame, target: target, usable: $0.usableBounds)
        }
        let place = if let zone, let display { StackFrames.keptSizeFrame(size: frame.size, target: target, zone: zone, on: display).origin }
            else { target.origin }
        // Asked inside, it would reach past the usable area at its place, and a slow browser window would miss its new size there.
        let waitsInside = wasInside && !isUnsure && !isKnownToKeep && display.map {
            StackFrames.overflows(CGRect(origin: place, size: frame.size), usable: $0.usableBounds) && !StackFrames.overflows(frame, usable: $0.usableBounds)
        } ?? false
        // At its new size it only has to stand still. With another one it may still be on its way there.
        let isStuck = inside != nil && !isUnsure && !(hasAnswered && isEarlier)
        let wait = answered || isStuck ? Self.rest : waitsInside ? Self.patience : Self.lineUp
        guard stays, time >= pausedUntil, hasSize || rested >= wait else { return next }
        func isOff(_ place: CGPoint) -> Bool { abs(frame.minX - place.x) > 2 || abs(frame.minY - place.y) > 2 }
        if isUnsure, isResizable, !hasSize, asked < Self.retries, kept.map({ differs(frame.size, $0, by: 2) }) ?? true {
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
        let hasMissedIt = !answered && !isRepeated && (asked == 0 || inside != nil) && !frame.approximates(target)
        let spot = hasMissedIt ? inside ?? place : place
        if isOff(spot), moved < Self.retries {
            moved += 1
            pausedUntil = time + Self.rest
            return .misplaced(spot)
        }
        if hasMissedIt {
            isRepeated = true
            asked += 1
            pausedUntil = time + Self.rest
            // Its app gets as much time for that as it had for the first request.
            if inside != nil { stirred = time }
            return .unfinished
        }
        if frame.approximates(target) { return .landed }
        return rested >= (!answered ? Self.patience : mayLag ? Self.lineUp : Self.rest) ? .keepsOwnSize : next
    }
}

/// The sizes a window was asked for lately. A drag asks for thirty a second, and a slow app works through them one after
/// another: any of them can be what it shows now, long after the drag went on to others.
struct AskedSizes: Equatable, Sendable {
    /// How long a size may still be on its way.
    static let memory = 5.0
    /// The sizes asked for within this time are kept as one range.
    static let step = 0.25

    struct Range: Equatable, Sendable {
        let from: Double
        let isStep: Bool
        var smallest: CGSize
        var largest: CGSize

        func includes(_ size: CGSize) -> Bool {
            size.width >= smallest.width - 2 && size.width <= largest.width + 2
                && size.height >= smallest.height - 2 && size.height <= largest.height + 2
        }
    }

    /// When the window was last moved or resized, and the last size it was asked for, with when that was.
    private(set) var time: Double
    private(set) var size: CGSize?
    private(set) var sized = -Double.infinity
    private(set) var ranges: [Range] = []
    /// The app gave no answer to the last request: it is busy, and may never have got it.
    var isUnanswered = false
    /// When a busy app is asked again whether it is still busy.
    var nextQuestion = 0.0

    init(at time: Double) {
        self.time = time
    }

    /// - Parameter isStep: true for the many sizes of a drag, and for one on the way to another. They are kept as ranges. The size a window
    ///   is meant to get in the end is kept by itself, so nothing between it and others counts.
    mutating func note(_ asked: CGSize?, isStep: Bool = true, at now: Double) {
        time = now
        guard let asked else { return }
        size = asked
        sized = now
        if isStep, let last = ranges.last, last.isStep, now - last.from < Self.step {
            ranges[ranges.count - 1].smallest = CGSize(width: min(last.smallest.width, asked.width), height: min(last.smallest.height, asked.height))
            ranges[ranges.count - 1].largest = CGSize(width: max(last.largest.width, asked.width), height: max(last.largest.height, asked.height))
        } else {
            ranges.removeAll { now - $0.from > Self.memory + Self.step }
            ranges.append(Range(from: now, isStep: isStep, smallest: asked, largest: asked))
        }
    }

    /// Whether another size than `size` was asked for last and may still be on its way.
    func isAnswering(besides size: CGSize, at now: Double) -> Bool {
        guard let asked = self.size, now - sized < Self.memory else { return false }
        return abs(asked.width - size.width) > 2 || abs(asked.height - size.height) > 2
    }

    /// The window has the size it was asked for last, and shows each one at once: nothing earlier is on its way.
    mutating func settled() {
        ranges = size.map { [Range(from: sized, isStep: false, smallest: $0, largest: $0)] } ?? []
    }

    /// The window has given its answer to the size it was asked for last. What it was asked before that size came up for the first time
    /// isn't on its way any more.
    mutating func arrived() {
        guard let size, let first = ranges.firstIndex(where: { $0.includes(size) }) else { return }
        ranges.removeSubrange(..<first)
    }

    /// Whether `size` is no answer to `target`, but to a size the window was asked for before it: one of those, or clearly smaller than
    /// `target`. An app makes a size larger (its smallest one) or takes off a step, but not more.
    func isEarlier(_ size: CGSize, than target: CGSize, at now: Double) -> Bool {
        guard abs(size.width - target.width) > 2 || abs(size.height - target.height) > 2 else { return false }
        return includes(size, at: now)
            || (size.width < target.width - 32 || size.height < target.height - 32) && hasOthers(than: target, at: now)
    }

    /// Whether the window was to get another size than `target` within `memory`. Its answer to that may still come.
    func hasOthers(than target: CGSize, at now: Double) -> Bool {
        ranges.contains { !$0.isStep && now - $0.from <= Self.memory && !$0.includes(target) }
    }

    /// Whether the window shows a size it was to get before the last one: its app works through them, and the last one is still to come.
    /// The steps of a drag don't count. Any size among them can be the user's own.
    func isBehind(at size: CGSize, now: Double) -> Bool {
        isAnswering(besides: size, at: now) && ranges.contains { !$0.isStep && now - $0.from <= Self.memory && $0.includes(size) }
    }

    /// Whether `size` is one the window was asked for within `memory`, and not one its app has rounded.
    func includes(_ size: CGSize, at now: Double) -> Bool {
        ranges.contains { now - $0.from <= Self.memory + Self.step && $0.includes(size) }
    }

    /// Whether `size` lies between the sizes asked for within `memory`, give or take `tolerance`.
    func covers(_ size: CGSize, at now: Double, tolerance: CGFloat) -> Bool {
        let lately = ranges.filter { now - $0.from <= Self.memory + Self.step }
        guard let low = lately.map(\.smallest.width).min(), let high = lately.map(\.largest.width).max(),
              let short = lately.map(\.smallest.height).min(), let tall = lately.map(\.largest.height).max() else { return false }
        return size.width >= low - tolerance && size.width <= high + tolerance
            && size.height >= short - tolerance && size.height <= tall + tolerance
    }
}
