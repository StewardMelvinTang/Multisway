import AppKit
@preconcurrency import ApplicationServices
import os

/// A window that was asked for a new frame and wasn't there right away.
struct FollowedWindow {
    /// The stack it belongs to, and what is made of a size it keeps.
    struct Place {
        let id: WindowID
        let zone: ZoneID
        /// What its zone had for it when it was asked (`stackFrame`). The zone can want something else by the time it is there.
        let room: CGRect
        /// A size it keeps teaches its smallest size only.
        let minimumOnly: Bool
        /// Shown in the menu when the window keeps a size of its own.
        let note: String?
    }

    let token = UUID()
    let window: WindowController.Window
    /// Nil for a window in no stack: it is only brought where it belongs.
    let place: Place?
    let revision: Int
    var landing: Landing
}

// Windows on their way to a new frame. One that isn't there right after it was asked is looked at a few times until it is,
// or until it has come to rest at a size of its own (`Landing`). Meanwhile a stacked window is a member of its stack like
// any other, and nothing else is concluded from its frame. No window is ever sent back to where it was: an app that is
// only slow does what it was asked in the end, and the old frame written now would come after that.
extension WindowController {
    /// Follows a stacked window to its frame in `zone`.
    func follow(_ id: WindowID, to target: CGRect, from before: CGSize, in zone: ZoneID, zoneFrame: CGRect,
                on display: WindowDisplay, minimumOnly: Bool = false, note: String? = nil) {
        guard let window = windows[id] else { return }
        follow(window, to: target, from: before, zone: zoneFrame, on: display,
               place: .init(id: id, zone: zone, room: stackFrame(zone, zoneFrame: zoneFrame, for: id), minimumOnly: minimumOnly, note: note))
    }

    /// Moves and resizes a window that isn't in a stack, and follows it when it takes a moment.
    func bring(_ window: Window, from original: CGRect, to target: CGRect, interactive: Bool = false) {
        guard place(window, from: original, at: target, interactive: interactive) == nil, displaysAreCurrent else { return }
        follow(window, to: target, from: original.size, zone: nil, on: nil, place: nil)
    }

    private func follow(_ window: Window, to target: CGRect, from before: CGSize, zone: CGRect?, on display: WindowDisplay?,
                        place: FollowedWindow.Place?) {
        var settable = DarwinBoolean(true)
        let answer = AXUIElementIsAttributeSettable(window.element, kAXSizeAttribute as CFString, &settable)
        let landing = Landing(target: target, zone: zone, display: display, before: before,
                              isResizable: answer != .success || settable.boolValue, at: ProcessInfo.processInfo.systemUptime)
        let followed = FollowedWindow(window: window, place: place, revision: commandDisplayRevision, landing: landing)
        following[key(window)] = followed
        look(at: followed, after: 0.04)
    }

    /// Whether the stacked window is on its way to `target` already.
    func isOnItsWay(_ id: WindowID, to target: CGRect) -> Bool {
        windows[id].flatMap { following[key($0)] }?.landing.target.matchesWindowFrame(target) == true
    }

    private func look(at followed: FollowedWindow, after delay: TimeInterval) {
        let key = key(followed.window), token = followed.token
        queue.asyncAfter(deadline: .now() + delay) {
            guard let followed = self.following[key], followed.token == token else { return }
            self.look(at: followed)
        }
    }

    private func look(at known: FollowedWindow) {
        var followed = known
        let window = followed.window, key = key(window), revision = followed.revision
        // Anything that changed this meanwhile places the window itself.
        guard displayState.withLock({ $0.ready && $0.revision == revision }), permissionAvailable(),
              followed.place.map({ stacks.zone(of: $0.id) == $0.zone && !pendingRecovery.contains($0.id) }) ?? (id(for: window) == nil) else {
            following[key] = nil
            return
        }
        if isHeld(window) {
            // A click on a stacked window, or a drag that ends with a look of its own. A window in no stack is the user's now.
            if followed.place == nil { following[key] = nil } else { look(at: followed, after: 0.2) }
            return
        }
        commandDisplayRevision = revision
        let now = ProcessInfo.processInfo.systemUptime
        let observed = readFrame(of: window, timeout: 0.1)
        let verdict = followed.landing.look(observed, at: now)
        following[key] = followed
        if let place = followed.place, let observed {
            stacks.updateFrame(of: place.id, in: place.zone, to: observed, keepingPlaced: verdict != .landed)
        }
        switch verdict {
        case .onItsWay(let delay):
            look(at: followed, after: delay)
        case .unfinished:
            _ = setSize(followed.landing.target.size, of: window)
            look(at: followed, after: 0.08)
        case .misplaced(let corner):
            _ = setPosition(corner, of: window)
            look(at: followed, after: 0.08)
        case .landed:
            following[key] = nil
            guard let place = followed.place else { return }
            // Its zone may want it elsewhere by now (a second window joined, and the tabs need their room).
            if let zone = zonePlace(place.zone)?.frame,
               !stackFrame(place.zone, zoneFrame: zone, for: place.id).matchesWindowFrame(followed.landing.target) { scheduleRefit([place.zone]) }
            notifyStackChanged()
        case .keepsOwnSize:
            following[key] = nil
            if let place = followed.place, let observed { keepOwnSize(window, at: observed, place, followed.landing) }
        case .givenUp:
            following[key] = nil
            log.notice("Fit: pid \(window.pid, privacy: .public)'s window hasn't come to rest at \(Self.text(followed.landing.target), privacy: .public) in \(Int(Landing.limit), privacy: .public) s; left as it is (\(Self.text(observed), privacy: .public))")
        }
    }

    /// The window has come to rest at a size of its own. It stays in its zone at that size, and isn't asked again until
    /// its frame or its zone changes.
    private func keepOwnSize(_ window: Window, at observed: CGRect, _ followed: FollowedWindow.Place, _ landing: Landing) {
        guard let place = zonePlace(followed.zone) else { return }
        let id = followed.id, usable = place.display.usableBounds
        var current = observed, fitted: CGRect?
        if landing.hasAnswered {
            // It sizes in steps and rounded up past the usable area (under the Dock).
            fitted = stepDown(window, from: observed, asked: landing.target, before: landing.before, usable: usable)
        } else if landing.isResizable {
            // It didn't change at all. Some windows only do from inside the usable area.
            let result = placeConfirmed(window, from: observed, at: landing.target, usable: usable, context: "follow")
            fitted = result.placed
            current = result.obtained ?? observed
        }
        guard displaysAreCurrent else { return }
        if let fitted {
            stacks.updateFrame(of: id, in: followed.zone, to: fitted)
            notifyStackChanged()
            return
        }
        current = settle(window, inZone: landing.target, of: place.frame, on: place.display) ?? current
        let corner = StackFrames.keptSizeFrame(size: current.size, target: landing.target, zone: place.frame, on: place.display)
        guard StackFrames.isInZone(current, zone: place.frame) || current.matchesWindowFrame(corner, tolerance: 4) else {
            remove(id, reason: "its app doesn't let it be moved into its zone")
            report("The window couldn’t be moved into the selected area.")
            return
        }
        learnLimit(id, requested: landing.target.size, actual: current.size, minimumOnly: followed.minimumOnly)
        lastRefit[id] = ProcessInfo.processInfo.systemUptime
        refusals[id] = (stackFrame(followed.zone, zoneFrame: place.frame), current)
        stacks.updateFrame(of: id, in: followed.zone, to: current)
        log.notice("Fit: pid \(window.pid, privacy: .public)'s window in \(followed.zone.keys.joined(separator: "+"), privacy: .public) keeps its own size (\(Self.text(current), privacy: .public) for \(Self.text(landing.target), privacy: .public))\(StackFrames.overflows(current, usable: usable) ? ", more than the room it has" : "", privacy: .public)")
        notifyStackChanged()
        if let note = followed.note { report(note) }
    }

    /// The user holds this window: a press on it (for a window in no stack, on any window of its app), a move or a resize.
    private func isHeld(_ window: Window) -> Bool {
        if dragTarget?.window.matches(window) == true || pointerResize?.window.matches(window) == true { return true }
        guard let id = id(for: window) else { return nativeDrag?.pid == window.pid }
        return edgeResize?.id == id || nativeDrag.map { nativeDragMatches($0, id: id) } == true
    }
}
