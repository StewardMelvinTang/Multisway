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
    static func score(_ saved: SavedStackWindow, _ open: OpenWindow) -> Int? {
        if saved.pid == open.pid, let a = saved.windowNumber, let b = open.windowNumber {
            return a == b ? 1_000 : nil
        }
        if let savedBundle = saved.bundleID, let openBundle = open.bundleID {
            guard savedBundle == openBundle else { return nil }
        } else if saved.pid != open.pid {
            return nil
        }
        let sameTitle = saved.title.map { !$0.isEmpty && $0 == open.title } ?? false
        let sameFrame = saved.frame.matchesWindowFrame(open.frame)
        guard sameTitle || sameFrame else { return nil }
        return (sameTitle ? 40 : 0) + (sameFrame ? 30 : 0) + (saved.pid == open.pid ? 10 : 0)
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
