import AppKit
@preconcurrency import ApplicationServices
import os

// Size limits learned from apps, and what they mean for zones and dividers.
//
// macOS does not publish a window's minimum or maximum size. Multisway finds out when an app refuses a
// size, remembers it for a short while, and then:
// - gives that window the closest size the app allows (`fittedFrame`), so it is asked once, not on
//   every step of a drag, and
// - stops a divider where a window that currently fits its zone would have to go below its minimum
//   (`feasibleFraction`), instead of pushing the window and pulling it back.
extension WindowController {
    struct SizeLimit {
        var minimum = CGSize.zero
        var maximum = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
        var learned = 0.0
        /// Small overshoots not yet known to be minimums (`SizeMinimum`).
        var widthOvershoot: SizeMinimum.Overshoot?
        var heightOvershoot: SizeMinimum.Overshoot?
    }

    /// How long a learned limit is trusted. Apps change their limits (a sidebar opens, a tab bar
    /// appears), so an old one is tested again rather than believed forever.
    static let limitLifetime = 30.0
    /// Shortfalls up to this size are taken as an app's own size steps, never as a maximum size.
    static let stepTolerance: CGFloat = 32

    func limit(for id: WindowID) -> SizeLimit? {
        guard let limit = sizeLimits[id], ProcessInfo.processInfo.systemUptime - limit.learned < Self.limitLifetime
        else { return nil }
        return limit
    }

    /// A learned minimum that the window has since gone below (the user made it smaller, or the app
    /// relaxed its limit) is out of date: lower it to what the window is now. Reads the frame with a
    /// short timeout; no limit is learned here.
    func refreshLimit(_ id: WindowID) {
        guard let limit = limit(for: id), let window = windows[id],
              let current = readFrame(of: window, timeout: 0.1) else { return }
        var updated = limit
        if current.width < limit.minimum.width - 2 { updated.minimum.width = current.width }
        if current.height < limit.minimum.height - 2 { updated.minimum.height = current.height }
        guard updated.minimum != limit.minimum else { return }
        trace("limit: pid \(window.pid) is now \(current.size), below its learned minimum \(limit.minimum); lowered")
        sizeLimits[id] = updated
    }

    /// Records what `actual` says about the app's limits after it was asked for `requested`.
    /// Returns true when this taught us something new. A window a little larger than asked is rounding to
    /// its size steps until it shows otherwise (`SizeMinimum`); only a confirmed minimum changes its frame.
    @discardableResult
    func learnLimit(_ id: WindowID, requested: CGSize, actual: CGSize, minimumOnly: Bool = false) -> Bool {
        let known = self.limit(for: id)
        var limit = known ?? SizeLimit()
        let before = (limit.minimum, limit.maximum)
        switch SizeMinimum.learn(requested: requested.width, obtained: actual.width, earlier: limit.widthOvershoot,
                                 stepTolerance: Self.stepTolerance) {
        case .minimum(let width): limit.minimum.width = width; limit.widthOvershoot = nil
        case .overshoot(let overshoot): limit.widthOvershoot = overshoot
        case .none: limit.widthOvershoot = nil
        }
        switch SizeMinimum.learn(requested: requested.height, obtained: actual.height, earlier: limit.heightOvershoot,
                                 stepTolerance: Self.stepTolerance) {
        case .minimum(let height): limit.minimum.height = height; limit.heightOvershoot = nil
        case .overshoot(let overshoot): limit.heightOvershoot = overshoot
        case .none: limit.heightOvershoot = nil
        }
        // A window a little smaller than asked is an app sizing in steps (a terminal's rows), not a maximum;
        // learning one would keep it from growing back when its zone does.
        if !minimumOnly, actual.width < requested.width - Self.stepTolerance { limit.maximum.width = actual.width }
        if !minimumOnly, actual.height < requested.height - Self.stepTolerance { limit.maximum.height = actual.height }
        let taught = before.0 != limit.minimum || before.1 != limit.maximum || known == nil
        limit.learned = ProcessInfo.processInfo.systemUptime
        sizeLimits[id] = limit
        return taught
    }

    /// The frame a member should take for a zone: the zone itself, or, when the app will not take that
    /// size, the closest size it allows, lined up with the zone's top-left corner and kept on the display.
    /// `zoneFrame` is the whole zone when `zone` sits below a tab bar, which keeps the window below it.
    func fittedFrame(for id: WindowID, zone: CGRect, within zoneFrame: CGRect? = nil, on display: WindowDisplay) -> CGRect {
        guard let limit = limit(for: id) else { return zone }
        let size = CGSize(width: min(max(zone.width, limit.minimum.width), limit.maximum.width),
                          height: min(max(zone.height, limit.minimum.height), limit.maximum.height))
        if abs(size.width - zone.width) <= 2, abs(size.height - zone.height) <= 2 { return zone }
        return StackFrames.keptSizeFrame(size: size, target: zone, zone: zoneFrame ?? zone, on: display)
    }

    func dividerFraction(display: String, divider: String, in layouts: DisplayLayouts,
                         displays: [WindowDisplay]) -> Double? {
        guard let screen = displays.first(where: { $0.id == display }) else { return nil }
        return layouts.layout(for: display).geometry(in: screen.usableBounds).dividers
            .first { $0.id == divider }?.fraction
    }

    /// The fraction closest to `requested` that no window which currently fits its zone has recently
    /// refused. Windows that already keep their own size never hold a divider back.
    func feasibleFraction(_ requested: Double, display: String, divider: String, from previous: DisplayLayouts,
                          displays: [WindowDisplay]) -> Double {
        guard let screen = displays.first(where: { $0.id == display }),
              let current = dividerFraction(display: display, divider: divider, in: previous, displays: displays)
        else { return requested }
        let layout = previous.layout(for: display)
        var constrained: [(zone: ZoneID, limit: SizeLimit)] = []
        for zone in stacks.occupiedZones where zone.display == display {
            guard let zoneFrame = layout.region(zone, in: screen.usableBounds)?.frame else { continue }
            let frame = stackFrame(zone, zoneFrame: zoneFrame)
            for member in stacks.members(in: zone) {
                guard !member.isResized, !pendingRecovery.contains(member.id), member.frame.approximates(frame),
                      let limit = limit(for: member.id) else { continue }
                constrained.append((zone, limit))
            }
        }
        guard !constrained.isEmpty else { return requested }
        func allowed(_ fraction: Double) -> Bool {
            guard let (proposed, _) = previous.resizing(display: display, divider: divider, fraction: fraction)
            else { return true }
            let candidate = proposed.layout(for: display)
            return constrained.allSatisfy { item in
                guard let zoneFrame = candidate.region(item.zone, in: screen.usableBounds)?.frame else { return true }
                let size = stackFrame(item.zone, zoneFrame: zoneFrame).size
                return size.width >= item.limit.minimum.width - 1 && size.height >= item.limit.minimum.height - 1
                    && size.width <= item.limit.maximum.width + 1 && size.height <= item.limit.maximum.height + 1
            }
        }
        if allowed(requested) { return requested }
        var inside = current, outside = requested
        for _ in 0..<16 {
            let middle = (inside + outside) / 2
            if allowed(middle) { inside = middle } else { outside = middle }
        }
        return inside
    }
}
