import CoreGraphics
import Foundation

/// A stacked window as it is remembered across a relaunch of Multisway: enough to find the same
/// window again among the windows that are open when Multisway starts.
struct SavedStackWindow: Codable, Equatable, Sendable {
    var bundleID: String?
    var pid: Int32
    /// The window server's number for the window. Stable while its app keeps running.
    var windowNumber: UInt32?
    var title: String?
    var frame: CGRect
    var restoreSize: CGSize
}

/// One stack: its zone, its windows in order, and which one was selected.
struct SavedStack: Codable, Equatable, Sendable {
    var display: String
    var keys: [String]
    var windows: [SavedStackWindow]
    var selected: Int?

    var zone: ZoneID? { keys.isEmpty ? nil : ZoneID(display: display, keys: keys) }
}

/// Every stack, as saved in UserDefaults under `key`.
struct SavedStacks: Codable, Equatable, Sendable {
    static let key = "savedStacks"
    var stacks: [SavedStack] = []
}

/// A window that is open now, as a candidate for a saved one.
struct OpenWindow: Equatable, Sendable {
    var bundleID: String?
    var pid: Int32
    var windowNumber: UInt32?
    var title: String?
    var frame: CGRect
}

/// Matching saved stack windows to the windows open now.
enum StackMemory {
    /// How sure it is that `open` is the saved window; nil when it isn't, or can't be told.
    /// - The same process and window number: certain. The same process with a different number is
    ///   a different window.
    /// - Otherwise it has to be the same app (bundle, or process when there is no bundle) and have the
    ///   same title or the same frame; both, or the same process, make it more likely.
    ///   Two saved windows with the same number (it was read ambiguously) are told apart by title and
    ///   frame, so the one that agrees with the window as it is now wins, not simply the first listed.
    static func score(_ saved: SavedStackWindow, _ open: OpenWindow) -> Int? {
        let sameTitle = saved.title.map { !$0.isEmpty && $0 == open.title } ?? false
        let sameFrame = saved.frame.matchesWindowFrame(open.frame)
        if saved.pid == open.pid, let a = saved.windowNumber, let b = open.windowNumber {
            return a == b ? 1_000 + (sameTitle ? 40 : 0) + (sameFrame ? 30 : 0) : nil
        }
        if let savedBundle = saved.bundleID, let openBundle = open.bundleID {
            guard savedBundle == openBundle else { return nil }
        } else if saved.pid != open.pid {
            return nil
        }
        guard sameTitle || sameFrame else { return nil }
        return (sameTitle ? 40 : 0) + (sameFrame ? 30 : 0) + (saved.pid == open.pid ? 10 : 0)
    }

    /// What `repair` changed.
    struct Repair: Equatable, Sendable {
        /// Saved windows whose window number another saved window also had: the number was cleared on
        /// all of them, so each is found by title and frame instead.
        var ambiguousNumbers = 0
        /// Saved frames that reached past their display's usable area, cut back to it.
        var clampedFrames = 0
    }

    /// Repairs stacks read at launch, before they are matched to open windows.
    /// - One window number, one window: a number listed for more than one saved window (of the same
    ///   process) says nothing about which one it is, and the first listed would win every match and
    ///   be moved into its zone. It is cleared on all of them.
    /// - A saved frame past the usable area of its display (`usable`, by display id) is clamped to it.
    static func repair(_ saved: SavedStacks, usable: [String: CGRect]) -> (stacks: SavedStacks, repair: Repair) {
        struct Key: Hashable { let pid: Int32; let number: UInt32 }
        var counts: [Key: Int] = [:]
        for stack in saved.stacks {
            for window in stack.windows {
                if let number = window.windowNumber { counts[Key(pid: window.pid, number: number), default: 0] += 1 }
            }
        }
        var result = saved
        var repair = Repair()
        for s in result.stacks.indices {
            let bounds = usable[result.stacks[s].display]
            for w in result.stacks[s].windows.indices {
                let window = result.stacks[s].windows[w]
                if let number = window.windowNumber, counts[Key(pid: window.pid, number: number), default: 0] > 1 {
                    result.stacks[s].windows[w].windowNumber = nil
                    repair.ambiguousNumbers += 1
                }
                if let bounds {
                    let clamped = clamp(window.frame, to: bounds)
                    if clamped != window.frame {
                        result.stacks[s].windows[w].frame = clamped
                        repair.clampedFrames += 1
                    }
                }
            }
        }
        return (result, repair)
    }

    /// `frame` moved onto `usable` where it lies past its top or left edge, and cut back where it reaches
    /// past its bottom or right edge. Its top-left corner stays where it was when that is on `usable`.
    static func clamp(_ frame: CGRect, to usable: CGRect) -> CGRect {
        guard !usable.isEmpty else { return frame }
        var result = frame
        result.origin.x = min(max(frame.minX, usable.minX), usable.maxX - 1)
        result.origin.y = min(max(frame.minY, usable.minY), usable.maxY - 1)
        result.size.width = min(frame.width, usable.maxX - result.minX)
        result.size.height = min(frame.height, usable.maxY - result.minY)
        return result
    }

    /// True when an open window at `frame`, saved in a stack whose zone is `savedZone`, is now placed in
    /// another zone (`others`) instead: restoring the saved stack must not pull it out of there. This is a
    /// window that moved to another stack after the save, or a sibling sharing one frame (a native tab).
    /// Judged with `StackFrames.isInZone`, so a window a few points off the other zone's corner counts too.
    static func belongsElsewhere(_ frame: CGRect, savedZone: CGRect, others: [CGRect]) -> Bool {
        !StackFrames.isInZone(frame, zone: savedZone) && others.contains { StackFrames.isInZone(frame, zone: $0) }
    }

    /// Window numbers for the stacked windows being saved (`candidates[i]`: the numbers of the on-screen
    /// windows that match member i by process and frame). A member gets a number only when exactly one
    /// window matches it and no other member claims that number too: members of one stack share a frame,
    /// and a hidden one (a native tab, a window behind another) would otherwise take the visible one's.
    static func uniqueNumbers(_ candidates: [[UInt32]]) -> [UInt32?] {
        var claims: [UInt32: Int] = [:]
        for numbers in candidates where numbers.count == 1 { claims[numbers[0], default: 0] += 1 }
        return candidates.map { numbers in
            numbers.count == 1 && claims[numbers[0]] == 1 ? numbers[0] : nil
        }
    }

    /// Pairs saved windows (by index) with open windows (by index), one to one, the surest pairs first.
    /// Ties go to the earlier saved window and the earlier open window, so the result is stable.
    static func match(_ saved: [SavedStackWindow], to open: [OpenWindow]) -> [Int: Int] {
        var pairs: [(score: Int, saved: Int, open: Int)] = []
        for (s, window) in saved.enumerated() {
            for (o, candidate) in open.enumerated() {
                if let score = score(window, candidate) { pairs.append((score, s, o)) }
            }
        }
        pairs.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.saved != rhs.saved { return lhs.saved < rhs.saved }
            return lhs.open < rhs.open
        }
        var result: [Int: Int] = [:]
        var taken: Set<Int> = []
        for pair in pairs where result[pair.saved] == nil && !taken.contains(pair.open) {
            result[pair.saved] = pair.open
            taken.insert(pair.open)
        }
        return result
    }
}
