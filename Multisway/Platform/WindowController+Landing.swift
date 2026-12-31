import AppKit
@preconcurrency import ApplicationServices
import os

/// A window that was asked for a new frame and wasn't there right away.
struct FollowedWindow {
    /// The stack it belongs to, and what is made of a size it keeps.
    struct Place {
        let id: WindowID
        var zone: ZoneID
        /// What its zone had for it when it was asked (`stackFrame`). The zone can want something else by the time it is there.
        let room: CGRect
        /// A size it keeps teaches its smallest size only.
        let minimumOnly: Bool
        /// Shown in the menu when the window keeps a size of its own.
        let note: String?
    }

    /// The user has just resized it with the right button: the dividers beside it go along when it has come to rest.
    struct Resized {
        let grab: PointerResize
        /// An app that answers quickly doesn't need `Landing`'s patience to show its smallest size.
        var watch: DragSizeWatch
    }

    let token = UUID()
    let window: WindowController.Window
    /// Nil for a window in no stack: it is only brought where it belongs.
    var place: Place?
    let revision: Int
    var landing: Landing
    var resized: Resized?
    /// Its app didn't answer the last time: it is given less time, and longer between two looks. The others wait meanwhile.
    var isSilent = false
    /// A layout wants it elsewhere, and its app hasn't said yet what it made of that. For its stack it is still where it was, so nothing can be
    /// concluded from where it is.
    var isUnderWay: Bool { landing.before == nil && place != nil && landing.display != nil }
}

// Windows on their way to a new frame. One that isn't there right after it was asked is looked at a few times until it is,
// or until it has come to rest at a size of its own (`Landing`). Meanwhile a stacked window is a member of its stack like
// any other, and nothing else is concluded from its frame. No window is ever sent back to where it was: an app that is
// only slow does what it was asked in the end, and the old frame written now would come after that.
extension WindowController {
    /// Follows a stacked window to its frame in `zone`.
    /// - Parameters:
    ///   - before: its size when it was asked. Nil when its app was too busy to say, and may not have been asked at all.
    ///   - room: what its zone had for it when `target` was worked out, if its stack has changed since.
    ///   - wasInside: it was asked from inside the display's usable area already (`ask`, `placeConfirmed`).
    func follow(_ id: WindowID, to target: CGRect, room: CGRect? = nil, from before: CGSize?, wasInside: Bool = false, in zone: ZoneID, zoneFrame: CGRect,
                on display: WindowDisplay, minimumOnly: Bool = false, note: String? = nil) {
        guard let window = windows[id] else { return }
        follow(window, to: target, from: before, wasInside: wasInside, zone: zoneFrame, on: display,
               place: .init(id: id, zone: zone, room: room ?? stackFrame(zone, zoneFrame: zoneFrame, for: id), minimumOnly: minimumOnly, note: note))
    }

    /// Follows a stacked window the user has just resized.
    func follow(_ window: Window, to target: CGRect, from before: CGSize?, resized: FollowedWindow.Resized, place: FollowedWindow.Place) {
        follow(window, to: target, from: before, zone: nil, on: nil, resized: resized, place: place)
    }

    /// Moves and resizes a window that isn't in a stack, and follows it when it takes a moment.
    func bring(_ window: Window, from original: CGRect, to target: CGRect, interactive: Bool = false) {
        guard place(window, from: original, at: target, interactive: interactive) == nil, displaysAreCurrent else { return }
        follow(window, to: target, from: original.size)
    }

    /// Follows a window that isn't in a stack.
    func follow(_ window: Window, to target: CGRect, from before: CGSize?) {
        follow(window, to: target, from: before, zone: nil, on: nil, place: nil)
    }

    private func follow(_ window: Window, to target: CGRect, from before: CGSize?, wasInside: Bool = false, isResizable: Bool? = nil, zone: CGRect?,
                        on display: WindowDisplay?, resized: FollowedWindow.Resized? = nil, place: FollowedWindow.Place?) {
        // What it was to get before is over, also when its app hasn't come to it yet.
        takeOver(window, waits: false)
        // Whether its app lets its size be changed. One that was too busy to say where the window is isn't asked this either. The others would wait for it.
        let isResizable = isResizable ?? (before == nil || Self.isResizable(window))
        let now = ProcessInfo.processInfo.systemUptime
        let landing = Landing(target: target, zone: zone, display: display, before: before, isResizable: isResizable,
                              isUnsure: before == nil || mayGlide(window.pid) || isUnanswered(window),
                              wasInside: wasInside, isKnownToKeep: before.map { isKnownToKeep($0, askedFor: target.size, place?.id) } ?? false,
                              mayLag: ownWrite(window)?.hasOthers(than: target.size, at: now) == true, at: now)
        let followed = FollowedWindow(window: window, place: place, revision: commandDisplayRevision, landing: landing, resized: resized)
        following[key(window)] = followed
        look(at: followed, after: 0.04)
    }

    private static func isResizable(_ window: Window) -> Bool {
        var settable = DarwinBoolean(true)
        return AXUIElementIsAttributeSettable(window.element, kAXSizeAttribute as CFString, &settable) != .success || settable.boolValue
    }

    /// A layout was chosen. Its stacked windows are followed from then on, and each app is asked on its own queue (`send`): the windows in front at once,
    /// the ones behind them when those are there (`look`).
    func bringAlong(_ window: Window, _ place: FollowedWindow.Place, to target: CGRect, zoneFrame: CGRect, on display: WindowDisplay) {
        follow(window, to: target, from: nil, zone: zoneFrame, on: display, place: place)
        if stacks.selectedWindow(in: place.zone) == place.id { send(window) }
    }

    /// How long the windows behind and the tab bars wait for the ones in front.
    static let headStart = 0.3

    /// Whether a window in front of its stack hasn't said yet what it made of the layout that was just chosen.
    var frontsAreUnderWay: Bool {
        let now = ProcessInfo.processInfo.systemUptime
        return stacks.occupiedZones.compactMap(stacks.selectedWindow).compactMap { windows[$0] }.contains { window in
            following[key(window)].map { $0.isUnderWay && now - $0.landing.began < Self.headStart } == true
        }
    }

    /// Has a stacked window that is followed asked for its frame on its app's queue. So nobody waits for an app but its own windows, and one that is
    /// still at work on an earlier layout goes on with the newest. Until it has answered, the window is left alone here (`look`).
    func send(_ window: Window, behind: Bool = false) {
        guard let followed = following[key(window)], let display = followed.landing.display else { return }
        let target = followed.landing.target
        askedFrames[key(window)] = target
        appWork.want(of: key(window), behind: behind) { _, _, isWanted in
            let isHidden = NSRunningApplication(processIdentifier: window.pid)?.isHidden == true
            let reading = isHidden ? .parked : Self.frame(of: window.element, timeout: 0.25, checkingParked: true)
            var current: CGRect?, isResizable = true, isCutOff = false
            if case .frame(let observed) = reading {
                isResizable = Self.isResizable(window)
                current = self.request(target, of: window, from: observed, on: display, patience: 0.25) {
                    isCutOff = isCutOff || !isWanted() || self.displayState.withLock { $0.revision != followed.revision } || !self.permissionAvailable()
                    return !isCutOff
                }
            }
            // Someone took it out of here before its app was asked for everything. That is no answer, and it is sent again (`look`).
            guard !isCutOff else { return true }
            let now = ProcessInfo.processInfo.systemUptime
            self.queue.async { [current, isResizable] in self.answered(followed, reading, current: current, isResizable: isResizable, at: now) }
            return true
        }
    }

    /// The app of a window that was sent has answered. Unless something else has placed the window since, or it is asked for something newer.
    private func answered(_ sent: FollowedWindow, _ reading: FrameRead, current: CGRect?, isResizable: Bool, at time: TimeInterval) {
        guard displaysAreReady, let followed = following[key(sent.window)], followed.token == sent.token, isCurrent(followed),
              !isHeld(sent.window) else { return }
        commandDisplayRevision = followed.revision
        conclude(followed, reading, current: current, isResizable: isResizable, at: time)
    }

    /// The app of a stacked window that is followed has said where it was (`reading`), and what it had once it was asked for its frame (`current`).
    private func conclude(_ followed: FollowedWindow, _ reading: FrameRead, current: CGRect?, isResizable: Bool? = nil, at time: TimeInterval) {
        guard let place = followed.place, let zoneFrame = followed.landing.zone, let display = followed.landing.display else { return }
        // It is asked again (`look`).
        if case .unavailable = reading { return }
        following[key(followed.window)] = nil
        layoutPace?.changed[place.id] = time
        if case .frame(let observed) = reading {
            let isThere = conclude(place, from: observed, to: followed.landing.target, current: current, zoneFrame: zoneFrame, on: display, isResizable: isResizable)
            if isThere == true { refitIfWantedElsewhere(place) }
        } else {
            pendingRecovery.insert(place.id)
            // Minimized or its app hidden: no tab, no room for the strip.
            if case .parked = reading { unshown.insert(place.id) }
        }
        let isWaiting = pendingRecovery.contains(place.id)
        if isWaiting, let layout = settledLayouts { retryRecovery(layout, displays: settledDisplays, revision: followed.revision) }
        // Where a window behind another one is changes nothing one can see.
        if isWaiting || stacks.selectedWindow(in: place.zone) == place.id { notifyStackChanged() }
    }

    /// What becomes of a stacked window that was at `observed`, was asked for `target`, and had `current` after that (nil: its app hasn't said). True
    /// when it is there. If not, it is followed. Nil when it can't stay like this: then it waits to be placed again.
    @discardableResult
    func conclude(_ place: FollowedWindow.Place, from observed: CGRect, to target: CGRect, current: CGRect?, zoneFrame: CGRect, on display: WindowDisplay,
                  isResizable: Bool? = nil) -> Bool? {
        guard let window = windows[place.id] else { return nil }
        if let current, !display.hasReachableTitleBar(current) {
            pendingRecovery.insert(place.id)
            return nil
        }
        let isThere = current?.matchesWindowFrame(target) == true
        stacks.updateFrame(of: place.id, in: place.zone, to: current ?? target, keepingPlaced: !isThere)
        pendingRecovery.remove(place.id)
        if !isThere {
            follow(window, to: target, from: observed.size, wasInside: true, isResizable: isResizable, zone: zoneFrame, on: display, place: place)
        }
        return isThere
    }

    /// Whether nothing else has placed a window since it is followed.
    private func isCurrent(_ followed: FollowedWindow) -> Bool {
        displayState.withLock({ $0.revision == followed.revision }) && permissionAvailable()
            && followed.place.map({ stacks.zone(of: $0.id) == $0.zone && !pendingRecovery.contains($0.id) }) ?? (id(for: followed.window) == nil)
    }

    /// Whether the stacked window is on its way to `target` already, or the user has just given it another size: then its zone
    /// goes with it in a moment.
    func isOnItsWay(_ id: WindowID, to target: CGRect) -> Bool {
        guard let followed = windows[id].flatMap({ following[key($0)] }) else { return false }
        return followed.resized != nil || followed.landing.target.matchesWindowFrame(target)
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
        // The displays are changing: it is asked again after that (`recoverDisplays`).
        guard displaysAreReady else { return }
        // Anything that changed this meanwhile places the window itself.
        guard isCurrent(followed) else {
            following[key] = nil
            return
        }
        if isHeld(window) || followed.resized != nil && nativeDrag?.pid == window.pid {
            // A click on a stacked window, or a drag that ends with a look of its own. A window in no stack is the user's now.
            if followed.place == nil { following[key] = nil } else { look(at: followed, after: 0.2) }
            return
        }
        commandDisplayRevision = revision
        let now = ProcessInfo.processInfo.systemUptime
        // Its app's queue has it, and says so when it is done (`answered`). An app that hangs is given up like any other.
        if appWork.has(key), now - followed.landing.began < Landing.limit { return look(at: followed, after: 0.1) }
        let patience: Float = followed.isSilent ? 0.03 : 0.1, isUnderWay = followed.isUnderWay
        // It hasn't been sent yet, or someone took it out of there.
        if isUnderWay, askedFrames[key] == nil {
            let isBehind = followed.place.map { stacks.selectedWindow(in: $0.zone) != $0.id } == true
            if !isBehind || !frontsAreUnderWay { send(window, behind: isBehind) }
            return look(at: followed, after: 0.03)
        }
        if isUnderWay, let display = followed.landing.display {
            // Its app was too busy, and may not have been asked at all. Now it answers.
            let reading = frame(of: window, timeout: patience, checkingParked: true)
            if case .frame(let observed) = reading {
                return conclude(followed, reading, current: ask(window, from: observed, for: followed.landing.target, on: display), at: now)
            }
            if case .unavailable = reading {} else { return conclude(followed, reading, current: nil, at: now) }
        }
        let observed = isUnderWay ? nil : readFrame(of: window, timeout: patience)
        if let place = followed.place, followed.resized != nil, let observed, let last = followed.landing.last?.origin {
            // The user has moved it since.
            func isAt(_ point: CGPoint) -> Bool { hypot(observed.minX - point.x, observed.minY - point.y) <= 6 }
            guard isAt(last) || isAt(followed.landing.target.origin) else {
                following[key] = nil
                reconcileMovedByUser(place.id)
                return
            }
        }
        let isEarlier = observed.map { isEarlierAnswer($0.size, of: window, than: followed.landing.target.size) } ?? false
        if let observed, observed != followed.landing.last, let place = followed.place { layoutPace?.changed[place.id] = now }
        var verdict = followed.landing.look(observed, isEarlier: isEarlier, at: now)
        if let observed, case .onItsWay = verdict, let watch = followed.resized?.watch, watch.wait(at: now) < DragSizeWatch.confirm,
           followed.resized?.watch.observe(observed.size, asked: followed.landing.target.size, at: now, rest: .infinity) != nil {
            verdict = .keepsOwnSize
        }
        followed.isSilent = observed == nil
        if followed.isSilent, case .onItsWay(let delay) = verdict { verdict = .onItsWay(max(delay, 0.25)) }
        following[key] = followed
        if followed.resized == nil, let place = followed.place, let observed {
            stacks.updateFrame(of: place.id, in: place.zone, to: observed, keepingPlaced: verdict != .landed)
        }
        switch verdict {
        case .onItsWay(let delay):
            look(at: followed, after: delay)
        case .unfinished:
            _ = setSize(followed.landing.target.size, of: window)
            look(at: followed, after: 0.08)
        case .misplaced(let corner):
            // Its stack knows at once: a window that isn't where its stack has it doesn't count as the one in front.
            if setPosition(corner, of: window), followed.resized == nil, let place = followed.place, let observed {
                stacks.updateFrame(of: place.id, in: place.zone, to: CGRect(origin: corner, size: observed.size), keepingPlaced: true)
            }
            look(at: followed, after: 0.08)
        case .landed:
            following[key] = nil
            if followed.landing.hasAnswered { noteArrival(window) }
            guard let place = followed.place else { return }
            if let resized = followed.resized { return finish(resized, place, at: followed.landing.target) }
            refitIfWantedElsewhere(place)
            notifyStackChanged()
        case .keepsOwnSize:
            following[key] = nil
            guard let place = followed.place, let observed else { return }
            guard let resized = followed.resized else { return keepOwnSize(window, at: observed, place, followed.landing) }
            learnLimit(place.id, requested: followed.landing.target.size, actual: observed.size, minimumOnly: true)
            let kept = resized.grab.frame(of: observed.size)
            if !observed.matchesWindowFrame(kept) { _ = setPosition(kept.origin, of: window) }
            finish(resized, place, at: kept)
        case .givenUp:
            following[key] = nil
            if let place = followed.place, followed.resized != nil { _ = reconcile(place.id) }
            // Its app hangs. It does what it was asked when it wakes up, and then it is asked again.
            if let place = followed.place, followed.isSilent { pendingRecovery.insert(place.id) }
            log.notice("Fit: pid \(window.pid, privacy: .public)'s window hasn't come to rest at \(Self.text(followed.landing.target), privacy: .public) in \(Int(Landing.limit), privacy: .public) s; left as it is (\(Self.text(observed), privacy: .public))")
        }
    }

    /// The zone may want the window elsewhere by now: a second one joined, and the tabs need their room.
    private func refitIfWantedElsewhere(_ followed: FollowedWindow.Place) {
        guard let zone = zonePlace(followed.zone)?.frame,
              !stackFrame(followed.zone, zoneFrame: zone, for: followed.id).matchesWindowFrame(followed.room) else { return }
        scheduleRefit([followed.zone])
    }

    /// The window the user resized is at `frame` now.
    private func finish(_ resized: FollowedWindow.Resized, _ place: FollowedWindow.Place, at frame: CGRect) {
        if !takeDividersAlong(place.id, from: resized.grab.frame, to: frame) { _ = reconcile(place.id) }
        notifyStackChanged()
    }

    /// The window has come to rest at a size of its own. It stays in its zone at that size, and isn't asked again until
    /// its frame or its zone changes.
    private func keepOwnSize(_ window: Window, at observed: CGRect, _ followed: FollowedWindow.Place, _ landing: Landing) {
        guard let place = zonePlace(followed.zone) else { return }
        let id = followed.id, usable = place.display.usableBounds
        var current = observed
        // It sizes in steps and rounded up past the usable area (under the Dock).
        let fitted = stepDown(window, from: observed, asked: landing.target, before: .zero, usable: usable)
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
        if !isEarlierAnswer(current.size, of: window, than: landing.target.size) {
            learnLimit(id, requested: landing.target.size, actual: current.size, minimumOnly: followed.minimumOnly)
            noteArrival(window)
        }
        lastRefit[id] = (ProcessInfo.processInfo.systemUptime, followed.room)
        refusals[id] = (followed.room, current)
        stacks.updateFrame(of: id, in: followed.zone, to: current)
        refitIfWantedElsewhere(followed)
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
