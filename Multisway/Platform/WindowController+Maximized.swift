import AppKit
@preconcurrency import ApplicationServices
import os

// Stack maximized windows (Settings → Window Stacks → Behavior). A window that fills its display's
// usable area joins that display's whole-screen stack (`ZoneID.screen`), however it got there: ⌃⌥↩, the green
// button, a title-bar double-click, macOS Fill, or another window tool. The stack is an ordinary stack whose
// zone is the whole usable area (`WindowLayout.region`), so tabs, switching, refits, display recovery and saved
// stacks work as for a zone. The decisions are in `MaximizedStacks` (Core); this applies them to real windows.
//
// What is watched, all on events: the windows already in stacks (their own notifications), and, while the
// setting is on, the app in front (`watchFrontmostApp`). Nothing polls.
extension WindowController {
    var stacksMaximized: Bool { MaximizedWindowsPreference.stacksMaximized }

    // MARK: Maximize and back

    /// ⌃⌥↩ (and the green button, and a title-bar double-click) with Stack maximized windows on. A window in a zone
    /// goes to the whole-screen stack and remembers its zone; pressed again it goes back into that zone's stack.
    /// A loose window fills the screen and joins the stack, and goes back to where it was.
    func toggleMaximizeStacked(_ focused: Window, current: CGRect, display: WindowDisplay, layout: DisplayLayouts) {
        let id = id(for: focused)
        let zone = id.flatMap { stacks.zone(of: $0) }
        let member = id.flatMap { stacks.member($0) }
        func fillsScreen(_ zone: ZoneID) -> Bool? {
            region(of: zone, layout: layout).map { MaximizedStacks.fillsScreen($0.region.frame, usable: $0.display.usableBounds) }
        }
        // Back in a zone that is the whole screen, nothing would change to the eye.
        let returnZone = id.flatMap { zoneReturns[$0] }.flatMap { fillsScreen($0) == false ? $0 : nil }
        let zoneFillsScreen = zone.map { !$0.isScreen && fillsScreen($0) == true } ?? false
        let hasReturnFrame = maximizeReturns.contains { $0.window.matches(focused) }
        switch MaximizedStacks.toggle(inScreenStack: zone?.isScreen == true, returnZone: returnZone,
                                      hasReturnFrame: hasReturnFrame, zoneFillsScreen: zoneFillsScreen) {
        case .joinScreenStack:
            if zone == nil {
                maximizeReturns.removeAll { $0.window.matches(focused) }
                maximizeReturns.append((focused, current))
                if maximizeReturns.count > 24 { maximizeReturns.removeFirst() }
            }
            let screen = ZoneID.screen(display.id)
            let region = SnapRegion(id: screen, frame: display.usableBounds, title: "Whole Screen")
            snap(focused, from: current, to: region, display: display,
                 restoreSize: member?.restoreSize ?? current.size, motionRevision: nil)
            guard let joined = self.id(for: focused), stacks.zone(of: joined) == screen else { return }
            if let zone, zone != screen {
                zoneReturns[joined] = zone
                if stacks.selectedWindow(in: zone) == nil,
                   let next = stacks.candidate(in: zone, from: nil, direction: .next, skipping: []) {
                    stacks.mark(next, in: zone)
                }
            }
            log.notice("Maximized: pid \(focused.pid, privacy: .public)'s window joined the whole-screen stack of its display\(zone.map { " from \($0.keys.joined(separator: "+"))" } ?? "", privacy: .public)")
            notifyStackChanged()
        case .returnToZone(let back):
            guard let id, let place = region(of: back, layout: layout) else { return }
            zoneReturns[id] = nil
            snap(focused, from: current, to: place.region, display: place.display,
                 restoreSize: member?.restoreSize ?? current.size, motionRevision: nil)
            log.notice("Maximized: pid \(focused.pid, privacy: .public)'s window went back to \(back.keys.joined(separator: "+"), privacy: .public)")
        case .returnToFrame, .leaveStack:
            // Where it was before Multisway maximized it, else its last normal frame, else a frame of its own.
            let back = takeReturnFrame(for: focused, id: id, usable: display.usableBounds)
            if let id {
                leaveStack(focused, id: id, from: current, to: back, on: self.display(for: back, in: settledDisplays) ?? display,
                           reason: "un-maximized (Maximize)")
            } else {
                bring(focused, from: current, to: back)
            }
        case .alreadyFull:
            report("This window already fills the screen.")
        }
    }

    /// Where an un-maximized window goes (`MaximizedStacks.returnFrame`): the frame from before Multisway maximized it
    /// (used up), else its last normal frame, else its known size centred or three quarters of the screen.
    func takeReturnFrame(for window: Window, id: WindowID?, usable: CGRect) -> CGRect {
        let remembered = maximizeReturns.lastIndex { $0.window.matches(window) }.map { maximizeReturns.remove(at: $0).frame }
        return MaximizedStacks.returnFrame(remembered: remembered, lastNormal: lastNormal.frame(for: key(window)),
                                           restoreSize: id.flatMap { stacks.member($0)?.restoreSize }, usable: usable)
    }

    func key(_ window: Window) -> WindowKey { WindowKey(pid: window.pid, element: window.element) }

    /// Stack maximized windows or Green button maximizes is on: then the last normal frames are kept and the app in front
    /// is watched.
    var maximizedFeaturesOn: Bool {
        stacksMaximized || MaximizedWindowsPreference.greenButton
    }

    /// Remembers `frame` as the window's last normal frame when it is one (`LastNormalFrames.isNormal`). A frame equal
    /// to a display's whole bounds is native full screen. No Accessibility call.
    func recordNormal(_ window: Window, frame: CGRect) {
        guard maximizedFeaturesOn else { return }
        let fullScreen = settledDisplays.contains { frame.matchesWindowFrame($0.bounds, tolerance: 2) }
        lastNormal.record(frame, for: key(window), at: ProcessInfo.processInfo.systemUptime,
                          displays: settledDisplays.map(\.usableBounds), isFullScreen: fullScreen)
    }

    /// Records the last normal frame of a window that just got the focus (or of the app's focused window, for `pid`),
    /// before another tool may maximize it. One frame read; only while one of those two settings is on.
    func noteFocusedFrame(_ element: AXUIElement? = nil, pid: pid_t? = nil) {
        guard maximizedFeaturesOn, displaysAreReady else { return }
        var owner: pid_t = pid ?? 0
        let target = element ?? pid.flatMap { attribute(application($0), kAXFocusedWindowAttribute, as: AXUIElement.self) }
        guard let target, owner != 0 || AXUIElementGetPid(target, &owner) == .success,
              let window = standardWindow(target, pid: owner), !appWork.has(key(window)), let frame = readFrame(of: window) else { return }
        recordNormal(window, frame: frame)
    }

    /// Our own green-button click or title-bar double-click: it toggles (`MaximizedStacks.click`). A whole-screen
    /// member, or a window that fills the screen anyway, is restored; anything else is maximized through ⌃⌥↩'s
    /// command. A whole-screen member restores the way ⌃⌥↩ does (back into the zone it came from, if any).
    func toggleFromTitleBar(_ window: Window, displays: [WindowDisplay], layout: DisplayLayouts) {
        guard case .frame(let current) = frame(of: window), let display = display(for: current, in: displays) else { return }
        let id = id(for: window)
        let zone = id.flatMap { stacks.zone(of: $0) }
        switch MaximizedStacks.click(inScreenStack: zone?.isScreen == true,
                                     fillsScreen: MaximizedStacks.fillsScreen(current, usable: display.usableBounds), option: false) {
        case .maximize, .fullScreen:
            toggleMaximize(window, displays: displays, layout: layout, fromTitleBar: true)
        case .restore:
            if zone?.isScreen == true {
                toggleMaximizeStacked(window, current: current, display: display, layout: layout)
            } else if let id, let member = stacks.member(id), !member.frame.matchesWindowFrame(current) {
                // A zone's window maximized out of rotation (Stack maximized windows off): back into its zone.
                if !bringBackToZone(id, from: current) {
                    _ = place(window, from: current, at: member.frame)
                    _ = reconcile(id)
                }
                notifyStackChanged()
            } else {
                bring(window, from: current, to: takeReturnFrame(for: window, id: id, usable: display.usableBounds))
            }
        }
    }

    /// A window that was maximized (or somewhere else) while its zone changed goes to where the zone is now. It was waiting for that
    /// (`pendingRecovery`). Returns false, and does nothing, for one that wasn't, or whose zone has no place now.
    @discardableResult
    func bringBackToZone(_ id: WindowID, from observed: CGRect) -> Bool {
        guard pendingRecovery.contains(id), let zone = stacks.zone(of: id), let place = zonePlace(zone) else { return false }
        pendingRecovery.remove(id)
        // In rotation again from here on, also while it is on its way: the next line or layout takes it along.
        stacks.updateFrame(of: id, in: zone, to: stackFrame(zone, zoneFrame: place.frame, for: id), keepingPlaced: true)
        // Its app gets time to answer. One that is slow would still be busy with this when the next layout asks it.
        fitExactly(id, from: observed, interactive: false)
        return true
    }

    /// A zone (or the whole-screen stack) as it is now on its display.
    func region(of zone: ZoneID, layout: DisplayLayouts) -> (region: SnapRegion, display: WindowDisplay)? {
        guard let display = settledDisplays.first(where: { $0.id == zone.display }),
              let region = layout.layout(for: display.id).region(zone, in: display.usableBounds),
              !region.frame.isEmpty else { return nil }
        return (region, display)
    }

    /// The stack a snap into `region` joins: with the setting on, a span over every zone of its display's layout
    /// is the whole-screen stack (`MaximizedStacks.stackZone`).
    func stackRegion(for region: SnapRegion) -> SnapRegion {
        guard region.id.keys.count > 1, let layout = settledLayouts else { return region }
        let keys = layout.layout(for: region.id.display).zones.map(\.id)
        let id = MaximizedStacks.stackZone(for: region.id, layoutKeys: keys, enabled: stacksMaximized)
        return id == region.id ? region : SnapRegion(id: id, frame: region.frame, title: "Whole Screen")
    }

    // MARK: Membership

    /// Called by `reconcile` for a member seen away from its member frame. Returns true when this handled it:
    /// a zone's member that something maximized moved to the whole-screen stack, or a whole-screen member that
    /// no longer fills the screen left it (and rejoined the zone it came from, or another display's whole-screen
    /// stack, when it now fills that).
    func reconcileMaximized(_ id: WindowID, window: Window, observed: CGRect, zone: ZoneID,
                            place: (frame: CGRect, display: WindowDisplay), answered: Bool) -> Bool {
        let usable = place.display.usableBounds
        if zone.isScreen {
            // In native full screen (its own Space) it stays as it is until it comes back: nothing is fitted.
            if isFullScreen(window) { return true }
            // Another toggle maximized it again after Multisway placed it below the strip (macOS Zoom or Fill from a
            // title-bar double-click, Vorssaint, Supercharge): its click meant "restore" (`restoresOnFullFrame`).
            // The whole screen is only as much larger as the strip is high, which could as well be an app's size step: it
            // counts as Multisway's own doing when it asked for exactly that.
            let asked = ownWrite(window)?.includes(observed.size, at: ProcessInfo.processInfo.systemUptime) == true
            if let placed = stacks.member(id)?.frame,
               MaximizedStacks.restoresOnFullFrame(observed, placed: placed, usable: usable, answered: answered && asked),
               let layout = settledLayouts {
                log.notice("Maximized: pid \(window.pid, privacy: .public)'s window below the tab bar was made to fill the whole screen by another toggle; taken as restore")
                toggleMaximizeStacked(window, current: observed, display: place.display, layout: layout)
                notifyStackChanged()
                return true
            }
            guard MaximizedStacks.leaves(observed, usable: usable, answered: answered, isFullScreen: false) else { return false }
            let back = zoneReturns.removeValue(forKey: id)
            if let back, let home = zonePlace(back), StackFrames.isPlaced(observed, zone: home.frame) {
                stacks.place(id, in: back, frame: observed)
                log.notice("Maximized: pid \(window.pid, privacy: .public)'s window is back on \(back.keys.joined(separator: "+"), privacy: .public) and rejoined its stack")
                notifyStackChanged()
                return true
            }
            let restoreSize = stacks.member(id)?.restoreSize ?? observed.size
            remove(id, reason: "no longer fills the screen (un-maximized, resized or moved)")
            if let other = settledDisplays.first(where: {
                $0.id != place.display.id && MaximizedStacks.fillsScreen(observed, usable: $0.usableBounds)
            }) {
                joinScreenStack(window, frame: observed, display: other, restoreSize: restoreSize)
            }
            notifyStackChanged()
            return true
        }
        guard moveToScreenStack(id, window: window, observed: observed, zone: zone, zoneFrame: place.frame,
                                displays: settledDisplays, layout: settledLayouts, answered: answered) else { return false }
        notifyStackChanged()
        return true
    }

    /// Moves a zone's member that something maximized, now at `observed`, to the whole-screen stack of the display it
    /// fills: its own, or another one it was taken to (`MaximizedStacks.screenJoined`). Returns whether it moved.
    func moveToScreenStack(_ id: WindowID, window: Window, observed: CGRect, zone: ZoneID, zoneFrame: CGRect,
                           displays: [WindowDisplay], layout: DisplayLayouts?, answered: Bool) -> Bool {
        guard stacksMaximized, !zone.isScreen, let layout,
              displays.contains(where: { MaximizedStacks.fillsScreen(observed, usable: $0.usableBounds) }) else { return false }
        let screens = displays.map { display in
            MaximizedStacks.Screen(id: display.id, usable: display.usableBounds,
                                   zones: layout.layout(for: display.id).geometry(in: display.usableBounds).zones.map(\.frame))
        }
        guard let target = MaximizedStacks.screenJoined(observed, home: zone.display, zone: zoneFrame, screens: screens,
                                                        isFullScreen: false, answered: answered, enabled: true),
              !isFullScreen(window), !AppExceptions.excludes(pid: window.pid, .autoJoin) else { return false }
        // Back to its zone when it is un-maximized, on the same display only: a window taken to another display goes
        // back to where it was on that one.
        zoneReturns[id] = target == zone.display ? zone : nil
        stacks.place(id, in: .screen(target), frame: observed)
        if stacks.selectedWindow(in: zone) == nil,
           let next = stacks.candidate(in: zone, from: nil, direction: .next, skipping: []) {
            stacks.mark(next, in: zone)
        }
        log.notice("Maximized: pid \(window.pid, privacy: .public)'s window in \(zone.keys.joined(separator: "+"), privacy: .public) fills \(target == zone.display ? "the screen" : "another display", privacy: .public) now; it moved to that display's whole-screen stack")
        return true
    }

    func isFullScreen(_ window: Window) -> Bool {
        attribute(window.element, "AXFullScreen", as: Bool.self) == true
    }

    /// Adds a window that isn't in a stack to `display`'s whole-screen stack, where it is.
    func joinScreenStack(_ window: Window, frame: CGRect, display: WindowDisplay, restoreSize: CGSize? = nil) {
        let id = WindowID()
        windows[id] = window
        observe(window)
        stacks.place(id, in: .screen(display.id), frame: frame, restoreSize: restoreSize ?? frame.size)
        log.notice("Maximized: pid \(window.pid, privacy: .public)'s window fills the screen; it joined the whole-screen stack")
    }

    /// Whether an untracked window at `frame` on `display` joins its whole-screen stack (`MaximizedStacks.joins`).
    func screenStack(for window: Window, frame: CGRect, on display: WindowDisplay, layout: DisplayLayouts) -> ZoneID? {
        guard stacksMaximized, !AppExceptions.excludes(pid: window.pid, .autoJoin), !debugExcludes(window.pid) else { return nil }
        let zones = layout.layout(for: display.id).geometry(in: display.usableBounds).zones.map(\.frame)
        guard MaximizedStacks.joins(frame, usable: display.usableBounds, isFullScreen: isFullScreen(window),
                                    zones: zones, enabled: true) else { return nil }
        return .screen(display.id)
    }

    /// Debug builds: while the command runner drives test apps, every other app's windows are left alone.
    func debugExcludes(_ pid: pid_t) -> Bool {
        #if DEBUG
        let testApps = Set(["MultiswayDebugPID", "MultiswayDebugPID2", "MultiswayDebugPID3"]
            .map { pid_t(LaunchArguments.current.integer(forKey: $0)) }.filter { $0 > 0 })
        return !testApps.isEmpty && !testApps.contains(pid)
        #else
        return false
        #endif
    }

    // MARK: Windows maximized outside Multisway

    /// A window that isn't in a stack moved or resized (its app is watched): looked at once it has settled, since
    /// macOS and other tools animate a maximize.
    func considerMaximized(_ element: AXUIElement) {
        guard maximizedFeaturesOn else { return }
        maximizeEventAt = ProcessInfo.processInfo.systemUptime
        addMaximizeCandidate(element)
        scheduleMaximizeCheck(looks: 0)
    }

    private func addMaximizeCandidate(_ element: AXUIElement) {
        guard !maximizeCandidates.contains(where: { CFEqual($0, element) }) else { return }
        maximizeCandidates.append(element)
        if maximizeCandidates.count > 16 { maximizeCandidates.removeFirst() }
    }

    /// Looks 300 ms from now, again while the windows still move (the last report under 150 ms ago) or when one can't be
    /// decided yet (a press on its title bar isn't over, its app is busy laying itself out): `maximizeLooks` more
    /// times at most.
    private func scheduleMaximizeCheck(looks: Int) {
        guard !maximizeCheckScheduled else { return }
        maximizeCheckScheduled = true
        queue.asyncAfter(deadline: .now() + .milliseconds(300)) {
            self.maximizeCheckScheduled = false
            if looks < Self.maximizeLooks, ProcessInfo.processInfo.systemUptime - self.maximizeEventAt < 0.15 {
                self.scheduleMaximizeCheck(looks: looks + 1)
                return
            }
            let candidates = self.maximizeCandidates
            self.maximizeCandidates.removeAll()
            var joined = false
            for element in candidates {
                var pid: pid_t = 0
                // Its last normal frame, for un-maximizing it later; then, maximized, it may join a stack.
                if AXUIElementGetPid(element, &pid) == .success, let window = self.standardWindow(element, pid: pid),
                   !self.appWork.has(self.key(window)), let frame = self.readFrame(of: window) {
                    self.recordNormal(window, frame: frame)
                }
                switch self.adoptMaximized(element) {
                case true?: joined = true
                case false?: break
                case nil: if looks < Self.maximizeLooks { self.addMaximizeCandidate(element) }
                }
            }
            if joined { self.notifyStackChanged() }
            if !self.maximizeCandidates.isEmpty { self.scheduleMaximizeCheck(looks: looks + 1) }
        }
    }

    static let maximizeLooks = 4

    /// Adds an untracked window that fills a display to its whole-screen stack. Nil when it can't be told yet.
    private func adoptMaximized(_ element: AXUIElement) -> Bool? {
        guard stacksMaximized, let layout = settledLayouts, !settledDisplays.isEmpty, permissionAvailable() else { return false }
        guard displaysAreReady, ProcessInfo.processInfo.systemUptime >= sessionSettlingUntil, !screenLocked,
              dragTarget == nil, nativeDrag == nil, edgeResize == nil, pointerResize == nil else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success,
              !windows.values.contains(where: { CFEqual($0.element, element) }) else { return false }
        guard let window = standardWindow(element, pid: pid) else { return false }
        guard let frame = readFrame(of: window) else { return nil }
        guard let display = display(for: frame, in: settledDisplays),
              screenStack(for: window, frame: frame, on: display, layout: layout) != nil else { return false }
        joinScreenStack(window, frame: frame, display: display)
        return true
    }

    /// Watches the app in front for windows that get maximized while Stack maximized windows is on: its app-level
    /// move and resize notifications reach `receive`. The previous app in front stops being watched unless it has
    /// stacked windows.
    func watchFrontmostApp(_ pid: pid_t?) {
        queue.async {
            let wanted = self.maximizedFeaturesOn && pid != ProcessInfo.processInfo.processIdentifier ? pid : nil
            guard wanted != self.watchedApp else { return }
            let previous = self.watchedApp
            self.watchedApp = wanted
            if let previous { self.releaseObserverIfUnused(previous) }
            if let wanted, self.permissionAvailable() {
                _ = self.appObserver(for: wanted)
                self.noteFocusedFrame(pid: wanted)
            }
        }
    }

    /// Stops observing an app that has no stacked windows and isn't the app being watched.
    func releaseObserverIfUnused(_ pid: pid_t) {
        guard pid != watchedApp, !windows.values.contains(where: { $0.pid == pid }),
              let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    // MARK: The setting changing

    /// Stack maximized windows was turned on or off. Off: every whole-screen stack lets its windows go where they
    /// are (nothing moves), so Multisway behaves as before. On: spans over every zone become their display's
    /// whole-screen stack, and windows that already fill the screen join (the app then scans as at launch).
    func maximizedStacksChanged(frontmost: pid_t?) {
        queue.async {
            if self.stacksMaximized {
                guard let layout = self.settledLayouts else { return }
                self.joinScreenStacks(layout)
            } else {
                for zone in self.stacks.occupiedZones where zone.isScreen {
                    for member in self.stacks.members(in: zone) {
                        self.remove(member.id, reason: "Stack maximized windows was turned off")
                    }
                }
                self.zoneReturns.removeAll()
                self.maximizeCandidates.removeAll()
            }
            self.notifyStackChanged()
        }
        watchFrontmostApp(frontmost)
    }

    /// With the setting on, a stack over every zone of its display becomes the display's whole-screen stack.
    func joinScreenStacks(_ layout: DisplayLayouts) {
        for zone in stacks.occupiedZones where zone.keys.count > 1 {
            let keys = layout.layout(for: zone.display).zones.map(\.id)
            stacks.moveStack(from: zone, to: MaximizedStacks.stackZone(for: zone, layoutKeys: keys, enabled: stacksMaximized))
        }
    }

    // MARK: Clicks on the title bar (Green button maximizes, Double-click title bar to maximize)

    /// Concurrent: an app that hangs must not hold up the question to another one.
    static let hitQueue = DispatchQueue(label: "com.multisway.title-bar-hit", qos: .userInteractive, attributes: .concurrent)

    /// Counts the calls of `titleBarHit`. Only one press is asked about at a time, so nobody waits for an older one.
    private static let newestHit = OSAllocatedUnfairLock(initialState: 0)

    /// What is under a press at `point` (Quartz coordinates) in app `pid`'s window, and that window. An app that is too busy
    /// to answer is asked again until `patience` is over.
    func titleBarHit(at point: CGPoint, pid: pid_t, patience: TimeInterval,
                     completion: @escaping @MainActor @Sendable (TitleBarClick.Hit?, Window?) -> Void) {
        let deadline = DispatchTime.now() + patience - 0.02
        let number = Self.newestHit.withLock { $0 += 1; return $0 }
        @Sendable func ask(timeout: Float) {
            let answers = AppAnswers(timeout: timeout, until: deadline)
            let (hit, window) = titleBarHit(at: point, pid: pid, answers: answers)
            if answers.isMissing, DispatchTime.now() < deadline, Self.newestHit.withLock({ $0 == number }) {
                Self.hitQueue.asyncAfter(deadline: .now() + .milliseconds(20)) { ask(timeout: 0.15) }
            } else {
                // Half an answer is none: it could say that a window in full screen isn't.
                let answer = answers.isMissing ? nil : hit
                MainLoop.run { completion(answer, window) }
            }
        }
        // Its own queue: a placement waiting on the worker must not hold a click back.
        Self.hitQueue.async { ask(timeout: 0.06) }
    }

    /// Asked once, of the app's own element (the system-wide lookup can assert off the main thread). Touches no state.
    private func titleBarHit(at point: CGPoint, pid: pid_t, answers: AppAnswers) -> (TitleBarClick.Hit?, Window?) {
        guard permissionAvailable() else { return (nil, nil) }
        let app = AXUIElementCreateApplication(pid)
        let timeout = answers.timeout
        _ = AXUIElementSetMessagingTimeout(app, timeout)
        var found: AXUIElement?
        let error = AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &found)
        answers.note(error)
        guard error == .success, let element = found else { return (nil, nil) }
        _ = AXUIElementSetMessagingTimeout(element, timeout)
        var hit = TitleBarClick.Hit()
        hit.role = attribute(element, kAXRoleAttribute, as: String.self, answers: answers)
        hit.subrole = attribute(element, kAXSubroleAttribute, as: String.self, answers: answers)
        hit.enabled = attribute(element, kAXEnabledAttribute, as: Bool.self, answers: answers) ?? true
        let window = hit.role == kAXWindowRole ? element : attribute(element, kAXWindowAttribute, as: AXUIElement.self, answers: answers)
        if let window {
            _ = AXUIElementSetMessagingTimeout(window, timeout)
            hit.windowSubrole = attribute(window, kAXSubroleAttribute, as: String.self, answers: answers)
            hit.windowIsFullScreen = attribute(window, "AXFullScreen", as: Bool.self, answers: answers) == true
        }
        if let subrole = hit.subrole, TitleBarClick.greenButtonSubroles.contains(subrole) {
            // The answer is there already. This may not cost it its time.
            _ = AXUIElementSetMessagingTimeout(element, 0.05)
            hit.frame = frame(ofButton: element)
        }
        return (hit, window.map { Window(pid: pid, element: $0) })
    }

    /// For the log: the app whose window's green button probably lies at `point` when the press landed on something above it
    /// (`hit`), and what that was. Not called for a press on Multisway's own windows or the desktop. Off the main
    /// thread, after the press has passed.
    func coveredGreenButton(at point: CGPoint, by hit: CGWindowID?,
                            found: @escaping @MainActor @Sendable (pid_t, String) -> Void) {
        Self.hitQueue.async {
            let own = ProcessInfo.processInfo.processIdentifier
            let cover = hit.flatMap { self.windowServerInfo($0) }
            guard cover?.pid != own else { return }
            let listed = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] ?? []
            guard let window = listed.compactMap(Self.serverWindow).first(where: { $0.layer == 0 && $0.frame.contains(point) }),
                  window.pid != own, TitleBarClick.isLikelyGreenButton(at: point, frame: window.frame) else { return }
            let reason = cover.map {
                "the press is on \(NSRunningApplication(processIdentifier: $0.pid)?.localizedName ?? "pid \($0.pid)")'s window above it (layer \($0.layer))"
            } ?? "macOS didn't say which window is pressed, and a menu-level window lies over it"
            DispatchQueue.main.async { found(window.pid, reason) }
        }
    }

    /// The click the tap took over: maximize `target` through the same command as ⌃⌥↩ (`toggleMaximize`), or take it to
    /// native full screen (⌥-click on the green button). The window comes forward too, as a click on it would bring it.
    /// `fps`: the refresh rate of the screen the click is on (`refreshRate(at:)`): the animation writes at most that often.
    func performTitleBarClick(_ verdict: TitleBarClick.Verdict, on target: Window, layout: DisplayLayouts,
                              displays: [WindowDisplay], fps: Int) {
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        let pid = target.pid
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            self.report(nil)
            func failed(_ reason: String) {
                self.log.notice("Title bar: click on pid \(pid, privacy: .public)'s green button was taken over but nothing was done: \(reason, privacy: .public)")
            }
            guard self.displaysAreCurrent, self.displaysAreReady else { return failed("the displays are changing") }
            guard self.permissionAvailable() else { return failed("no permission") }
            if self.settledLayouts == nil || self.windows.isEmpty {
                self.settledDisplays = displays
                self.settledLayouts = layout
            }
            _ = AXUIElementSetMessagingTimeout(target.element, 0.25)
            switch verdict {
            case .fullScreen:
                self.takeOver(target)
                _ = AXUIElementSetAttributeValue(target.element, "AXFullScreen" as CFString, kCFBooleanTrue)
                self.log.notice("Title bar: ⌥-click on the green button of pid \(pid, privacy: .public)'s window: native full screen")
            case .maximize:
                guard let window = self.standardWindow(target.element, pid: pid) else { return failed("not a standard window") }
                // In front first, so the change (animated, with that option on) is seen.
                _ = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
                _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
                // The next move of this window is animated (`place`), once; newer input cancels it.
                self.animation = MaximizedWindowsPreference.animates ? (window, motionRevision, fps) : nil
                defer { self.animation = nil }
                self.toggleFromTitleBar(window, displays: displays, layout: layout)
                if NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
                    AppActivation.bringForward(pid)
                }
                self.log.notice("Title bar: click on pid \(pid, privacy: .public)'s window taken over: maximize or restore")
            case .pass, .swallow:
                break
            }
        }
    }

    // MARK: Animate maximize and restore

    /// Grows or shrinks `window` from `from` toward `to` over `FrameAnimation.duration`, then returns the frame it has
    /// (the caller's placement lands it exactly). Driven by time and paced by the display (`fps`, its refresh rate): a
    /// write starts at most once a refresh, goes where the curve says the window should be at that moment, and waits
    /// for nothing queued. A write that changes nothing is skipped, and so is half of one (a position or size that
    /// stays). Nothing happens with Reduce Motion, for a small change, or once newer input arrives (`revision`); a
    /// write that blocks past `FrameAnimation.hungWrite` ends this animation only. Logs one line per animation. On the
    /// worker queue, never the main thread.
    func animateFrame(_ window: Window, from: CGRect, to: CGRect, revision: Int, fps: Int) -> CGRect {
        guard !MotionPreference.reduce, FrameAnimation.worthAnimating(from: from, to: to),
              displayState.withLock({ $0.inputRevision == revision }) else { return from }
        // A hung app's write returns after this, and ends the animation.
        _ = AXUIElementSetMessagingTimeout(window.element, Float(FrameAnimation.hungWrite))
        defer { _ = AXUIElementSetMessagingTimeout(window.element, 0.25) }
        let interval = FrameAnimation.interval(fps: fps)
        let started = ProcessInfo.processInfo.systemUptime
        var current = from
        var lastStart: Double?
        var writes = 0, writing = 0.0, largestGap = 0.0
        var ended = "on time"
        while true {
            var now = ProcessInfo.processInfo.systemUptime
            let due = FrameAnimation.nextWrite(lastStart: lastStart, now: now, interval: interval)
            if due > now {
                Thread.sleep(forTimeInterval: due - now)
                now = ProcessInfo.processInfo.systemUptime
            }
            let elapsed = now - started
            // The last frame is left to the placement that follows, which checks it; no write that would end past it.
            guard FrameAnimation.startsWrite(elapsed: elapsed, expectedWrite: writes > 0 ? writing / Double(writes) : 0) else { break }
            guard displaysAreCurrent, displayState.withLock({ $0.inputRevision == revision }) else { ended = "newer input"; break }
            let next = FrameAnimation.frame(from: from, to: to, at: elapsed)
            if let lastStart { largestGap = max(largestGap, now - lastStart) }
            lastStart = now
            guard next != current else { continue }
            let moves = next.origin != current.origin, resizes = next.size != current.size
            switch FrameAnimation.order(from: current, to: next) {
            case .positionFirst:
                if moves { _ = setPosition(next.origin, of: window) }
                if resizes { _ = setSize(next.size, of: window) }
            case .sizeFirst:
                if resizes { _ = setSize(next.size, of: window) }
                if moves { _ = setPosition(next.origin, of: window) }
            }
            let took = ProcessInfo.processInfo.systemUptime - now
            writes += 1
            writing += took
            current = next
            if took > FrameAnimation.hungWrite { ended = "a write took \(Int(took * 1000)) ms"; break }
        }
        let total = ProcessInfo.processInfo.systemUptime - started
        log.notice("Animate: pid \(window.pid, privacy: .public): \(writes, privacy: .public) frames in \(Int(total * 1000), privacy: .public) ms at up to \(fps, privacy: .public) Hz, largest gap \(Int(largestGap * 1000), privacy: .public) ms, mean write \(String(format: "%.1f", writes > 0 ? writing / Double(writes) * 1000 : 0), privacy: .public) ms (\(ended, privacy: .public))")
        return readFrame(of: window, timeout: 0.1) ?? current
    }

    // MARK: Restore size when dragged

    /// A title-bar drag of a window that filled the screen when it was pressed (Green button maximizes → Restore size
    /// when dragged): the window takes back its earlier size as it starts to move, keeping the spot it was grabbed at
    /// under the pointer (`TitleBarDrag.restoredFrame`). Only when that size is known (`MaximizedStacks.dragRestoreSize`);
    /// a whole-screen member leaves its stack when the drag ends (it no longer fills the screen). Not for Shift drags
    /// into zones (the monitor doesn't ask) or moves from anywhere (they aren't title-bar drags).
    /// `completion(false)`: not decided yet (the window hasn't started to move with the pointer); ask again later.
    func restoreOnDrag(_ token: UUID, at point: CGPoint, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            var decided = true
            defer {
                let result = decided
                DispatchQueue.main.async { completion(result) }
            }
            guard MaximizedWindowsPreference.greenButton, MaximizedWindowsPreference.restoresOnDrag,
                  let native = self.nativeDrag, native.token == token, self.displaysAreReady, self.permissionAvailable(),
                  let display = self.settledDisplays.first(where: { $0.usableBounds.contains(native.gesture.start) }),
                  MaximizedStacks.fillsScreen(native.gesture.frame, usable: display.usableBounds),
                  let server = self.windowServerFrame(native.number, pid: native.pid) else { return }
            // Its own size still (macOS restores a window it tiled itself when it is dragged; then there is nothing
            // to do), and moving with the pointer: a press on a toolbar field or button that drags inside it isn't
            // a window drag.
            guard abs(server.width - native.gesture.frame.width) <= 2, abs(server.height - native.gesture.frame.height) <= 2 else { return }
            guard native.gesture.hasMoved(window: server, pointer: point) else { decided = false; return }
            guard let (window, _) = self.windowForDrag(server: (native.pid, server), deadline: .now() + .milliseconds(80)) else { return }
            let remembered = self.maximizeReturns.last { $0.window.matches(window) }?.frame
            guard let size = MaximizedStacks.dragRestoreSize(remembered: remembered, lastNormal: self.lastNormal.frame(for: self.key(window)),
                                                             usable: display.usableBounds) else { return }
            let target = native.gesture.restoredFrame(size: size, at: point, in: display.usableBounds)
            _ = self.setSize(size, of: window)
            _ = self.setPosition(target.origin, of: window)
            self.restoredDrags.insert(token)
            self.maximizeReturns.removeAll { $0.window.matches(window) }
            if let id = self.id(for: window) { self.zoneReturns[id] = nil }
            self.log.notice("Drag: pid \(native.pid, privacy: .public)'s maximized window took back its size \(Int(size.width), privacy: .public)x\(Int(size.height), privacy: .public) as it was dragged")
        }
    }

    /// The maximum refresh rate of the screen at `point` (Quartz coordinates), 60 when it can't be told.
    @MainActor
    static func refreshRate(at point: CGPoint) -> Int {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let flipped = CGPoint(x: point.x, y: top - point.y)
        let screen = NSScreen.screens.first { $0.frame.contains(flipped) } ?? NSScreen.main
        return screen.map { $0.maximumFramesPerSecond } ?? 60
    }
}
