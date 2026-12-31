import Foundation
import os

/// How a drag of a line went, for the log.
struct DragPace {
    struct Window {
        let pid: pid_t
        var sizes = 0
        /// When it got its last size, or since when it waits for the first one.
        var last: Double
        var longestWait = 0.0
    }

    /// Steps further apart than this: the pointer rested in between.
    static let rest = 0.1

    private(set) var windows: [WindowID: Window] = [:]
    /// How long the line was moving.
    private(set) var moving = 0.0
    private var lastStep: Double?

    mutating func step(at time: Double) {
        // What came in after the drag before this one says nothing about it.
        if lastStep == nil { windows = [:] }
        let pause = time - (lastStep ?? -.infinity)
        if pause <= Self.rest { moving += pause } else { for id in windows.keys { windows[id]?.last = time } }
        lastStep = time
    }

    /// The window in front of a zone the line borders has got a size (`isNew`), or is to get one.
    mutating func note(_ id: WindowID, pid: pid_t, isNew: Bool, at time: Double) {
        var window = windows[id] ?? Window(pid: pid, last: time)
        if isNew {
            window.sizes += 1
            window.longestWait = max(window.longestWait, time - window.last)
            window.last = time
        }
        windows[id] = window
    }

    /// The longest it waited for a size, the one it is still waiting for included.
    func longestWait(of window: Window) -> Double {
        max(window.longestWait, (lastStep ?? window.last) - window.last)
    }
}

/// How long a layout took, for the log.
struct LayoutPace {
    let began: Double
    /// The window in front of each stack, and when they had all been asked. Then the same for all windows.
    let fronts: Set<WindowID>
    let frontsAsked: Double
    var all: (ids: Set<WindowID>, asked: Double)?
    /// When a window that wasn't there right away was last seen changing.
    var changed: [WindowID: Double] = [:]
}

// One line in the log for each drag of a line and each layout: how long it really took with the user's apps.
extension WindowController {
    func logDragPace() {
        defer { dragPace = DragPace() }
        guard dragPace.moving >= 0.2 else { return }
        let windows = dragPace.windows.values.sorted { $0.pid < $1.pid }.map {
            "pid \($0.pid) \(String(format: "%.0f", Double($0.sizes) / dragPace.moving)) (\(Int(dragPace.longestWait(of: $0) * 1000)) ms)"
        }
        let zones = Set(dragPace.windows.keys.compactMap { stacks.zone(of: $0) })
        let counts = zones.map { stacks.members(in: $0).count }.sorted().map(String.init)
        log.notice("Divider: moved for \(String(format: "%.1f", self.dragPace.moving), privacy: .public) s. Sizes a second in front (longest wait): \(windows.joined(separator: ", "), privacy: .public). Windows in the stacks: \(counts.joined(separator: ", "), privacy: .public)")
    }

    /// The windows of the layout chosen last that are still on their way are the ones that are followed.
    func noteLayoutPace() {
        guard let pace = layoutPace, let all = pace.all,
              all.ids.union(pace.fronts).allSatisfy({ id in windows[id].map { following[key($0)] == nil } ?? true }) else { return }
        layoutPace = nil
        func rest(_ ids: Set<WindowID>, asked: Double) -> Int {
            Int((max(asked, ids.compactMap { pace.changed[$0] }.max() ?? 0) - pace.began) * 1000)
        }
        log.notice("Layout: the \(pace.fronts.count, privacy: .public) window(s) in front were at rest \(rest(pace.fronts, asked: pace.frontsAsked), privacy: .public) ms after it was chosen, all \(all.ids.count, privacy: .public) after \(rest(all.ids, asked: all.asked), privacy: .public) ms")
    }
}
