import AppKit
import OSLog
import SwiftUI

// App activation, Space, sleep/wake, session and display-change handling.
extension MultiswayApp {
    @objc func activated(_ notification: Notification) {
        confirmScreenLock()
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        rememberExternalApp(app)
        if let pid = app?.processIdentifier, pid != ProcessInfo.processInfo.processIdentifier {
            // A tap on another app's window or the desktop: a pill a finger opened shrinks, before an unrelated
            // app hides it (`StackPill.focusMoved`).
            stackBar.focusMoved(to: pid, window: false)
        }
        if settingsWindow?.isKeyWindow != true, !showsBackgroundStacks {
            stackBar.hideIfUnrelated(to: app?.processIdentifier)
        }
        if !dividers.isDragging { dividers.invalidateHover() }
        if sessionActive && !screensAwake, app?.activationPolicy == .regular, CGDisplayIsAsleep(CGMainDisplayID()) == 0 {
            screensWoke()
        }
        if sessionActive && screensAwake {
            noticePermission()
            drag.refreshPermission()
            refreshPointerMove()
            let displays = WindowDisplay.connected
            if !displays.isEmpty && displays != lastDisplaySnapshot {
                displayChanged()
            } else if let pid = app?.processIdentifier {
                windows.retryRecovery(for: pid, layout: displayLayouts, displays: displays)
                if pid != ProcessInfo.processInfo.processIdentifier {
                    // Saved stack windows of this app that weren't found at launch.
                    windows.restorePendingStacks(pids: [pid], layout: displayLayouts, displays: displays)
                    // The activated app may publish or restore its window a moment later.
                    windows.adoptMatchingWindows(pids: [pid], layout: displayLayouts, displays: displays)
                    windows.adoptMatchingWindows(pids: [pid], layout: displayLayouts, displays: displays, after: 450)
                }
            }
        }
        if sessionActive && screensAwake, let pid = app?.processIdentifier,
           pid != ProcessInfo.processInfo.processIdentifier {
            // Mark the activated app's focused window in its stack at once (⌘-Tab, the Dock, a click),
            // and put stacks' selected windows back over that app's other windows that came forward too.
            windows.followFocus(pid: pid)
            windows.keepStacksCovered(activated: pid)
            // Stack maximized windows: the app in front is watched for a window that gets maximized.
            windows.watchFrontmostApp(pid)
            checkExposureSoon()
        }
        refreshStackBar()
        // The activated app raised its windows, maybe over another stack's tabs or its own pill.
        stackBar.orderSoon()
    }

    @objc func spaceChanged() {
        layoutEditor?.close()
        if sessionActive && screensAwake {
            stackBarRetries = max(stackBarRetries, 3)
            sessionRecoveryDeadline = max(sessionRecoveryDeadline, ProcessInfo.processInfo.systemUptime + 1.5)
            windows.recoverSpace(WindowDisplay.connected, layout: displayLayouts)
        }
        dividers.hide()
        stackBar.hide()
        drag.cancel()
        pointerMove.cancel()
        pointerResize.cancel()
        preview.clear()
        refreshStackBar()
    }

    @objc func launched(_ notification: Notification) {
        guard sessionActive && screensAwake,
              let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.activationPolicy == .regular else { return }
        // Apps restore their windows over the first second or two after launch.
        for delay in [600, 1_500, 3_000] {
            windows.restorePendingStacks(pids: [app.processIdentifier], layout: displayLayouts,
                                         displays: WindowDisplay.connected, after: delay)
            windows.adoptMatchingWindows(pids: [app.processIdentifier], layout: displayLayouts,
                                         displays: WindowDisplay.connected, after: delay)
        }
    }

    /// An app was hidden (⌘H) or shown again: its stacked windows stop or start showing as tabs.
    @objc func visibilityChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        windows.appVisibilityChanged(app.processIdentifier, hidden: notification.name == NSWorkspace.didHideApplicationNotification)
    }

    @objc func terminated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        if lastExternalPID == app.processIdentifier { lastExternalPID = nil }
        windows.appTerminated(app.processIdentifier)
    }

    /// Screen lock and screen saver. While either is on, windows can read as closed, so the window
    /// controller keeps them in their stacks; on the unlock it places them again, and the tabs follow.
    @objc func lockStateChanged(_ notification: Notification) {
        DebugSnapshots.event(notification.name.rawValue)
        guard let locked = screenLock.apply(notification.name.rawValue) else { return }
        windows.setScreenLocked(locked)
        guard !locked, sessionActive, screensAwake else { return }
        let displays = WindowDisplay.connected
        // Windows that an app re-created while the screen was locked rejoin by their frame.
        windows.adoptMatchingWindows(layout: displayLayouts, displays: displays, after: 900)
        checkExposureSoon()
        refreshStackBar()
    }

    /// A missed unlock or screen-saver-stop notification would leave windows waiting forever (no tabs, no
    /// divider grips). When the app thinks the screen is locked, check with the system on every app
    /// activation, wake and session change, and correct it.
    func confirmScreenLock() {
        guard screenLock.isLocked else { return }
        let systemLocked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
        let saverRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.ScreenSaver.Engine" }
        guard let locked = screenLock.confirm(systemLocked: systemLocked, screenSaverRunning: saverRunning) else { return }
        DebugSnapshots.event("screen lock corrected: \(locked ? "locked" : "unlocked")")
        windows.setScreenLocked(locked)
        if !locked {
            windows.adoptMatchingWindows(layout: displayLayouts, displays: WindowDisplay.connected, after: 900)
            checkExposureSoon()
        }
    }

    @objc func screensSlept() {
        DebugSnapshots.event("screensSlept")
        screensAwake = false
        suspendSessionPresentation()
    }

    @objc func screensWoke() {
        DebugSnapshots.event("screensWoke")
        confirmScreenLock()
        screensAwake = true
        sessionNeedsRecovery = true
        if sessionActive { drag.refreshPermission() }
        displayChanged()
    }

    @objc func sessionResigned() {
        DebugSnapshots.event("sessionResigned")
        sessionActive = false
        suspendSessionPresentation()
    }

    func suspendSessionPresentation() {
        sessionNeedsRecovery = true
        sessionRecoveryDeadline = 0
        stackBarRetries = 0
        displayChanged()
        drag.stop()
        stackBar.resetPanel()
    }

    @objc func sessionResumed() {
        DebugSnapshots.event("sessionResumed")
        confirmScreenLock()
        sessionActive = true
        screensAwake = CGDisplayIsAsleep(CGMainDisplayID()) == 0
        sessionNeedsRecovery = true
        if screensAwake { drag.refreshPermission() }
        displayChanged()
    }

    /// How far past the area the Dock reserves its magnified icons reach, toward the middle of the screen.
    static let dockReach: CGFloat = 40
    /// How long the pointer stays off a Dock that showed under it before that Dock counts as shown for good.
    static let dockFollowUp = 1.0
    /// How long a Dock hold can last while the pointer stays on it.
    static let dockHoldLimit = 300.0
    static let displayLog = Logger(subsystem: "com.multisway.app", category: "Displays")

    /// macOS changed the screens' parameters: a display, its resolution, the menu bar or the Dock. When the
    /// Dock comes out under the pointer only because Dock hiding was turned off for as long as the pointer is
    /// on it (an app showing previews of the Dock's windows does that), nothing changes: the windows, the tab
    /// bars and the dividers keep the usable area from before. Every other change recovers the displays.
    @objc func screenParametersChanged() {
        classifyScreenChange(recheck: true)
    }

    /// `recheck`: if the screens read as unchanged, read them again a moment later before recovering, in case
    /// the notification came before the usable area did. Nothing is hidden or cancelled meanwhile.
    func classifyScreenChange(recheck: Bool) {
        let live = WindowDisplay.live
        if recheck, WindowDisplay.dockHold == nil, displayRecoveryRequest == nil, sessionActive, screensAwake,
           !lastDisplaySnapshot.isEmpty, live == lastDisplaySnapshot {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
                self?.classifyScreenChange(recheck: false)
            }
            return
        }
        if let held = WindowDisplay.dockHold {
            if live == held.settled {
                Self.displayLog.notice("Displays: the Dock hid again; nothing to place")
                endDockHold()
                return
            }
            // The same Dock, still shown: another notification for it.
            if DockReveal.holds(held.hold, settled: held.settled, live: live) { return }
            endDockHold()
        }
        if displayRecoveryRequest == nil, sessionActive, screensAwake, !lastDisplaySnapshot.isEmpty,
           let hold = DockReveal.hoverReveal(settled: lastDisplaySnapshot, live: live, pointer: WindowDisplay.pointer,
                                             reach: Self.dockReach) {
            WindowDisplay.dockHold = (lastDisplaySnapshot, hold)
            let usable = live.first { $0.id == hold.display }?.usableBounds
            Self.displayLog.notice("Displays: the Dock showed at the \(hold.edge.rawValue, privacy: .public) edge with the pointer on it (\(WindowController.text(usable), privacy: .public)); windows keep their places until it hides or the pointer leaves it")
            watchDockHold(generation: dockHoldGeneration, started: ProcessInfo.processInfo.systemUptime, outsideSince: nil)
            return
        }
        displayChanged()
    }

    func endDockHold() {
        WindowDisplay.dockHold = nil
        dockHoldGeneration += 1
    }

    /// While the Dock is held, checks where the pointer is four times a second. Once it has been off the Dock
    /// for `dockFollowUp` and the Dock is still shown (Dock hiding really turned off, from the Dock's own menu
    /// say), the displays recover once. Nothing runs when no Dock is held.
    func watchDockHold(generation: Int, started: Double, outsideSince: Double?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
            guard let self, generation == self.dockHoldGeneration, let held = WindowDisplay.dockHold else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let pointer = WindowDisplay.pointer
            let outside = DockReveal.contains(held.hold.strip, pointer) ? nil : (outsideSince ?? now)
            guard now - started >= Self.dockHoldLimit || outside.map({ now - $0 >= Self.dockFollowUp }) == true else {
                self.watchDockHold(generation: generation, started: started, outsideSince: outside)
                return
            }
            let live = WindowDisplay.live
            self.endDockHold()
            guard live != held.settled else { return }
            let usable = live.first { $0.id == held.hold.display }?.usableBounds
            Self.displayLog.notice("Displays: the Dock stayed shown \(outside == nil ? "with the pointer on it" : "after the pointer left it", privacy: .public) (pointer \(Int(pointer.x), privacy: .public),\(Int(pointer.y), privacy: .public)); placing windows for \(WindowController.text(usable), privacy: .public)")
            self.displayChanged()
        }
    }

    @objc func displayChanged() {
        if WindowDisplay.dockHold != nil { endDockHold() }
        layoutEditor?.close()
        let revision = windows.beginDisplayTransition()
        pointerMove.refresh(active: false)
        pointerResize.refresh(active: false)
        dividers.hide()
        dividers.updateSeams([])
        displayRecoveryRequest = revision
        stackBarRequest = nil
        drag.cancel()
        preview.clear()
        stackBar.hide()
        guard sessionActive && screensAwake else { return }
        scheduleDisplayRecovery(revision, delay: 250, retries: 2)
    }

    func scheduleDisplayRecovery(_ revision: Int, delay: Int, retries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self] in
            guard let self, self.displayRecoveryRequest == revision, self.sessionActive, self.screensAwake else { return }
            let displays = WindowDisplay.connected
            guard !displays.isEmpty else {
                if retries > 0 { self.scheduleDisplayRecovery(revision, delay: 350, retries: retries - 1) }
                return
            }
            self.displayRecoveryRequest = nil
            self.lastDisplaySnapshot = displays
            self.hadPermission = AccessibilityPermission.isGranted
            self.refreshPointerMove()
            self.rebuildLayoutMenus()
            let resumedSession = self.sessionNeedsRecovery
            if resumedSession {
                self.drag.refreshPermission()
                self.stackBarRetries = 4
                self.sessionRecoveryDeadline = ProcessInfo.processInfo.systemUptime + 2.5
                self.sessionNeedsRecovery = false
            }
            let sessionIsSettling = ProcessInfo.processInfo.systemUptime < self.sessionRecoveryDeadline
            self.windows.recoverDisplays(displays, layout: self.displayLayouts, revision: revision,
                                         resumedSession: sessionIsSettling)
            // Once, at launch or when the permission arrives: rebuild the stacks saved when Multisway last quit,
            // before auto-join picks up windows on its own (both run in order on the window queue).
            if !self.stacksRestoreRequested, AccessibilityPermission.isGranted {
                self.stacksRestoreRequested = true
                self.windows.restoreSavedStacks(self.savedStacks(), layout: self.displayLayouts, displays: displays)
            }
            // Rebuild stacks from windows that already sit in a zone (launch, wake, display change).
            // A resumed session is still settling, so look again once windows have stopped moving.
            self.windows.adoptMatchingWindows(layout: self.displayLayouts, displays: displays)
            if sessionIsSettling {
                self.windows.adoptMatchingWindows(layout: self.displayLayouts, displays: displays, after: 1_600)
            }
        }
    }

    func refreshPointerMove() {
        let active = layoutEditor == nil && sessionActive && screensAwake
        pointerMove.refresh(active: active)
        pointerResize.refresh(active: active)
        titleBarClicks.refresh(active: active)
    }

    @objc func accessibilityDisplayOptionsChanged() {
        stackBar.applyPreferences()
    }
}
