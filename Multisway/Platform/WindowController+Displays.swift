import AppKit
@preconcurrency import ApplicationServices
import os

// Display reconfiguration, Space and session recovery, retries and app termination.
extension WindowController {
    static let displayCallback: CGDisplayReconfigurationCallBack = { _, flags, context in
        guard let context else { return }
        let controller = Unmanaged<WindowController>.fromOpaque(context).takeUnretainedValue()
        if flags.contains(.beginConfigurationFlag) {
            // Stop destructive AX reconciliation before macOS starts relocating windows.
            _ = controller.beginDisplayTransition()
        } else {
            DispatchQueue.main.async { controller.displayChanged() }
        }
    }

    func startDisplayObservation() {
        _ = CGDisplayRegisterReconfigurationCallback(Self.displayCallback, Unmanaged.passUnretained(self).toOpaque())
    }

    func stopDisplayObservation() {
        _ = CGDisplayRemoveReconfigurationCallback(Self.displayCallback, Unmanaged.passUnretained(self).toOpaque())
    }

    func beginDisplayTransition() -> Int {
        displayState.withLock {
            $0.revision += 1
            $0.ready = false
            return $0.revision
        }
    }

    func recoverDisplays(_ displays: [WindowDisplay], layout: DisplayLayouts, revision: Int,
                         resumedSession: Bool = false) {
        queue.async {
            guard !displays.isEmpty, self.displayState.withLock({ $0.revision == revision }) else { return }
            self.commandDisplayRevision = revision
            self.focusGeneration += 1
            self.recoveryGeneration += 1
            if resumedSession { self.sessionSettlingUntil = ProcessInfo.processInfo.systemUptime + 1.3 }
            // What windows refused, and the limits they showed, belong to the old usable area: the Dock coming
            // back gives a zone the frame it had before it hid, and a window that refused it once must be
            // asked again.
            self.refusals.removeAll()
            self.lastRefit.removeAll()
            self.overflowRefits.removeAll()
            self.sizeLimits.removeAll()
            // One that was still on its way is asked again.
            self.pendingRecovery.formUnion(self.following.values.compactMap { $0.place?.id })
            self.following.removeAll()
            if self.permissionAvailable() {
                self.reflow(layout, displays: displays, summary: true)
            } else if self.windows.isEmpty {
                self.settledDisplays = displays
                self.settledLayouts = layout
            } else {
                self.pendingRecovery.formUnion(self.windows.keys)
            }
            let settled = self.displayState.withLock {
                guard $0.revision == revision else { return false }
                $0.ready = true
                return true
            }
            if settled {
                self.notifyStackChanged()
                self.retryRecovery(layout, displays: displays, revision: revision)
                // Windows that took their new frames late, or not at all, are fitted once things settle.
                self.scheduleRefit(Set(self.stacks.occupiedZones), delay: 700)
            }
        }
    }

    func recoverSpace(_ displays: [WindowDisplay], layout: DisplayLayouts) {
        let revision = displayState.withLock { $0.revision }
        queue.async {
            guard self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }) else { return }
            self.sessionSettlingUntil = max(self.sessionSettlingUntil, ProcessInfo.processInfo.systemUptime + 0.65)
            let generation = self.recoveryGeneration
            self.queue.asyncAfter(deadline: .now() + .milliseconds(730)) {
                guard self.recoveryGeneration == generation, self.displaysAreReady,
                      self.displayState.withLock({ $0.revision == revision }), self.permissionAvailable() else { return }
                self.commandDisplayRevision = revision
                self.reflow(self.settledLayouts ?? layout, displays: displays, pendingOnly: true)
                self.notifyStackChanged()
            }
        }
    }

    func retryRecovery(for pid: pid_t, layout: DisplayLayouts, displays: [WindowDisplay]) {
        let revision = displayState.withLock { $0.revision }
        queue.async {
            guard self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
                  self.pendingRecovery.contains(where: { self.windows[$0]?.pid == pid }),
                  self.permissionAvailable() else { return }
            self.commandDisplayRevision = revision
            if self.settledDisplays == displays {
                self.reflow(self.settledLayouts ?? layout, displays: displays, pendingOnly: true, pid: pid)
            } else {
                self.reflow(layout, displays: displays)
            }
        }
    }

    func retryRecovery(_ layout: DisplayLayouts, displays: [WindowDisplay], revision: Int,
                               delay: Int = 450, retries: Int = 1) {
        // Locked: nothing can be decided about windows now; the unlock starts recovery again.
        guard !pendingRecovery.isEmpty, !screenLocked else { return }
        let generation = recoveryGeneration
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            guard self.recoveryGeneration == generation, self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
                  self.permissionAvailable() else { return }
            self.commandDisplayRevision = revision
            self.reflow(self.settledLayouts ?? layout, displays: displays, pendingOnly: self.settledDisplays == displays)
            if retries > 0, ProcessInfo.processInfo.systemUptime < self.sessionSettlingUntil {
                self.retryRecovery(layout, displays: displays, revision: revision, delay: 1000, retries: retries - 1)
            }
        }
    }

    /// The screen was locked (or the screen saver started), or it was unlocked again. After the unlock,
    /// windows that were waiting are placed again in one bounded pass with the usual follow-up retries,
    /// and only then can a window that is really gone be removed.
    func setScreenLocked(_ locked: Bool) {
        let revision = displayState.withLock { $0.revision }
        queue.async {
            guard self.screenLocked != locked else { return }
            self.screenLocked = locked
            self.trace("screen \(locked ? "locked" : "unlocked"), pending \(self.pendingRecovery.count)")
            guard !locked, !self.pendingRecovery.isEmpty else { return }
            self.recoveryGeneration += 1
            self.sessionSettlingUntil = max(self.sessionSettlingUntil, ProcessInfo.processInfo.systemUptime + 1.3)
            let generation = self.recoveryGeneration
            self.queue.asyncAfter(deadline: .now() + .milliseconds(300)) {
                guard self.recoveryGeneration == generation, !self.screenLocked, self.displaysAreReady,
                      self.displayState.withLock({ $0.revision == revision }), self.permissionAvailable(),
                      let layout = self.settledLayouts else { return }
                self.commandDisplayRevision = revision
                self.reflow(layout, displays: self.settledDisplays, pendingOnly: true)
                self.notifyStackChanged()
                self.retryRecovery(layout, displays: self.settledDisplays, revision: revision, retries: 2)
            }
        }
    }

    var displaysAreReady: Bool {
        displayState.withLock { $0.ready }
    }

    var displaysAreCurrent: Bool {
        displayState.withLock { $0.revision == commandDisplayRevision }
    }

    func appTerminated(_ pid: pid_t) {
        queue.async {
            self.adoptionScans[pid] = nil
            self.appWork.forget(pid)
            self.askedFrames = self.askedFrames.filter { $0.key.pid != pid }
            if self.gliding.withLock({ $0.apps.removeValue(forKey: pid) })?.isPaused == true { self.rememberPausedModes() }
            self.following = self.following.filter { $0.key.pid != pid }
            self.ownWrites.withLock { writes in writes = writes.filter { $0.key.pid != pid } }
            self.nearlyFull = self.nearlyFull.filter { $0.key.pid != pid }
            self.lastNormal.forget { $0.pid == pid }
            for id in self.windows.keys.filter({ self.windows[$0]?.pid == pid }) {
                self.remove(id, reason: "its app quit")
            }
        }
    }
}
