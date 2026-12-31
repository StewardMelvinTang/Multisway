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

    /// Whether `size` is what the window makes of `target`, by the smallest size it has shown and give or take its size steps.
    /// However long ago that was: apps change their limits, but no late answer has to be expected of it.
    func isKnownToKeep(_ size: CGSize, askedFor target: CGSize, _ id: WindowID?) -> Bool {
        guard let least = id.flatMap({ sizeLimits[$0] })?.minimum else { return false }
        return (-2...Self.stepTolerance).contains(size.width - max(target.width, least.width))
            && (-2...Self.stepTolerance).contains(size.height - max(target.height, least.height))
    }

    /// A learned minimum that the window has since gone below (the user made it smaller, or the app
    /// relaxed its limit) is out of date: lower it to what the window is now. Reads the frame with a
    /// short timeout; no limit is learned here.
    func refreshLimit(_ id: WindowID) {
        guard limit(for: id) != nil, let window = windows[id],
              let current = readFrame(of: window, timeout: 0.1) else { return }
        lowerMinimum(id, toAtMost: current.size)
    }

    /// The window is at `size`: a learned minimum above it is out of date and comes down to it.
    func lowerMinimum(_ id: WindowID, toAtMost size: CGSize) {
        guard let limit = limit(for: id) else { return }
        var updated = limit
        if size.width < limit.minimum.width - 2 { updated.minimum.width = size.width }
        if size.height < limit.minimum.height - 2 { updated.minimum.height = size.height }
        guard updated.minimum != limit.minimum else { return }
        trace("limit: pid \(windows[id]?.pid ?? 0) is now \(size), below its learned minimum \(limit.minimum); lowered")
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

    /// A minimum a divider drag found (`DragSizeWatch`): the dimensions given (non-zero) become at least that.
    func learnMinimum(_ id: WindowID, _ minimum: CGSize) {
        var limit = self.limit(for: id) ?? SizeLimit()
        limit.minimum = CGSize(width: max(limit.minimum.width, minimum.width), height: max(limit.minimum.height, minimum.height))
        limit.learned = ProcessInfo.processInfo.systemUptime
        sizeLimits[id] = limit
    }

    func dividerFraction(display: String, divider: String, in layouts: DisplayLayouts,
                         displays: [WindowDisplay]) -> Double? {
        guard let screen = displays.first(where: { $0.id == display }) else { return nil }
        return layouts.layout(for: display).geometry(in: screen.usableBounds).dividers
            .first { $0.id == divider }?.fraction
    }

    /// The fraction closest to `requested` that no window which currently fits its zone has recently
    /// refused. Windows that already keep their own size never hold a divider back.
    /// `including`: windows whose limit counts even though they don't fit their zone now (after a drag, the
    /// window in front found to be at its minimum).
    func feasibleFraction(_ requested: Double, display: String, divider: String, from previous: DisplayLayouts,
                          displays: [WindowDisplay], including: Set<WindowID> = []) -> Double {
        let layout = previous.layout(for: display)
        guard let screen = displays.first(where: { $0.id == display }),
              let line = layout.geometry(in: screen.usableBounds).dividers.first(where: { $0.id == divider }) else { return requested }
        let current = line.fraction
        var constrained: [(zone: ZoneID, id: WindowID, limit: SizeLimit)] = []
        for zone in stacks.occupiedZones where zone.display == display {
            guard let zoneFrame = layout.region(zone, in: screen.usableBounds)?.frame else { continue }
            let frame = stackFrame(zone, zoneFrame: zoneFrame)
            for member in stacks.members(in: zone) {
                guard !member.isResized, !pendingRecovery.contains(member.id),
                      member.frame.approximates(frame) || including.contains(member.id),
                      let limit = limit(for: member.id) else { continue }
                constrained.append((zone, member.id, limit))
            }
        }
        guard !constrained.isEmpty else { return requested }
        func fits(_ item: (zone: ZoneID, id: WindowID, limit: SizeLimit), _ candidate: WindowLayout) -> Bool {
            guard let zoneFrame = candidate.region(item.zone, in: screen.usableBounds)?.frame else { return true }
            let size = stackFrame(item.zone, zoneFrame: zoneFrame).size
            // The line changes one of the two only. In the other one a window can be too large for its zone wherever the line is.
            return line.axis == .columns
                ? size.width >= item.limit.minimum.width - 1 && size.width <= item.limit.maximum.width + 1
                : size.height >= item.limit.minimum.height - 1 && size.height <= item.limit.maximum.height + 1
        }
        /// The layout with the divider at `fraction` (the current layout at the current fraction, where
        /// `resizing` has nothing to change).
        func layoutWithDivider(at fraction: Double) -> WindowLayout? {
            if abs(fraction - current) < 0.0001 { return previous.layout(for: display) }
            return previous.resizing(display: display, divider: divider, fraction: fraction)?.0.layout(for: display)
        }
        func allowed(_ fraction: Double) -> Bool {
            guard let candidate = layoutWithDivider(at: fraction) else { return true }
            return constrained.allSatisfy { fits($0, candidate) }
        }
        if allowed(requested) { return requested }
        // The layout may already be past a limit just learned (drag steps don't wait for windows): then the
        // end of the range that lets every window fit is the side to come back from.
        var anchor = current
        if !allowed(current) {
            // The nearest fraction, either side, where a valid layout lets every window fit.
            func valid(_ fraction: Double) -> Bool {
                guard let candidate = layoutWithDivider(at: fraction) else { return false }
                return constrained.allSatisfy { fits($0, candidate) }
            }
            for step in 1...80 {
                let delta = Double(step) * 0.01
                if valid(current + delta) { anchor = current + delta; break }
                if valid(current - delta) { anchor = current - delta; break }
            }
        }
        // Held by a limit already known: say which window, once per drag (a drag's samples come within 2 s).
        if let (proposed, _) = previous.resizing(display: display, divider: divider, fraction: requested) {
            let now = ProcessInfo.processInfo.systemUptime
            for item in constrained where !fits(item, proposed.layout(for: display)) {
                guard now - (limitHoldLogged[item.id] ?? -.infinity) > 2 else { limitHoldLogged[item.id] = now; continue }
                limitHoldLogged[item.id] = now
                log.notice("Divider: held by pid \(self.windows[item.id]?.pid ?? 0, privacy: .public)'s window, whose known size limits are \(Int(item.limit.minimum.width), privacy: .public)x\(Int(item.limit.minimum.height), privacy: .public) to \(item.limit.maximum.width.isFinite ? "\(Int(item.limit.maximum.width))" : "any", privacy: .public)x\(item.limit.maximum.height.isFinite ? "\(Int(item.limit.maximum.height))" : "any", privacy: .public)")
            }
        }
        var inside = anchor, outside = requested
        for _ in 0..<16 {
            let middle = (inside + outside) / 2
            if allowed(middle) { inside = middle } else { outside = middle }
        }
        return inside
    }
}
