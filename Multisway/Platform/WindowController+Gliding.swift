import AppKit
@preconcurrency import ApplicationServices
import os

/// What is known about an app's accessibility mode while Multisway moves its windows (`stopGliding`).
struct Gliding {
    /// When Multisway last moved or resized a window of the app.
    var lastWrite: TimeInterval
    /// When the app is asked for its mode again.
    var nextCheck: TimeInterval
    /// The mode was on, and is switched off for now.
    var isPaused = false
    /// It was asked to switch it on again and gave no answer. It may have done it all the same.
    var isAsked = false
    /// The mode is on and has to stay on, or the app was too busy to say.
    var mayGlide = false
}

/// All of them, for every queue that moves windows.
struct GlidingApps {
    var apps: [pid_t: Gliding] = [:]
    /// Multisway is about to quit: no app loses its mode any more.
    var isQuitting = false
}

// Assistants, dictation and similar tools switch an accessibility mode on in the apps they work with
// ("AXEnhancedUserInterface", not in Apple's headers). While it is on, macOS lets every window of that app glide to
// each new place and size, a quarter of a second each time. A window that is moved or resized step by step then trails
// the pointer, and a move that follows a resize replaces it, so the window stops half way. So the mode is switched off
// in an app while Multisway moves its windows, and on again `glideRest` after the last move, or when Multisway quits. If it is
// killed in that moment, the app gets the mode back when Multisway starts the next time.
extension WindowController {
    static let glidingMode = "AXEnhancedUserInterface"
    /// How long after its last move an app gets the mode back.
    static let glideRest: TimeInterval = 0.5
    /// An app is asked for its mode before a window of it is moved, and in a drag this often.
    static let glideCheck: TimeInterval = 1
    /// Moves closer together than this belong to one drag.
    static let glideStep: TimeInterval = 0.1
    /// An app too busy to answer is asked again after this.
    static let glideRetry: TimeInterval = 0.25
    /// How often an app that hangs is offered its mode again: after half a second at first, every ten seconds in the end.
    static let glideTries = 40

    /// Called before every move and resize of a window of app `pid`: switches the mode off if it is on. While VoiceOver
    /// or Switch Control runs, it is theirs and stays on: the windows glide then.
    func stopGliding(_ pid: pid_t) {
        let now = ProcessInfo.processInfo.systemUptime
        let asks = gliding.withLock { state in
            guard !state.isQuitting else { return false }
            var app = state.apps[pid] ?? Gliding(lastWrite: 0, nextCheck: 0)
            let inDrag = now - app.lastWrite < Self.glideStep
            app.lastWrite = now
            let asks = !inDrag || now >= app.nextCheck
            // Another queue that moves a window of the app meanwhile doesn't ask as well.
            if asks { app.nextCheck = now + Self.glideRetry }
            state.apps[pid] = app
            return asks
        }
        guard asks else { return }
        let element = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(element, 0.05)
        var value: CFTypeRef?
        let answer = AXUIElementCopyAttributeValue(element, Self.glidingMode as CFString, &value)
        let isOn = answer == .success && value as? Bool == true
        let switchesOff = isOn && !NSWorkspace.shared.isVoiceOverEnabled && !NSWorkspace.shared.isSwitchControlEnabled
        // The answer is an error even when it works, so it says nothing.
        if switchesOff { _ = AXUIElementSetAttributeValue(element, Self.glidingMode as CFString, kCFBooleanFalse) }
        let isNew = gliding.withLock { state in
            var app = state.apps[pid] ?? Gliding(lastWrite: now, nextCheck: 0)
            app.nextCheck = now + (answer == .cannotComplete ? Self.glideRetry : Self.glideCheck)
            app.mayGlide = answer == .cannotComplete || isOn && !switchesOff
            let isNew = switchesOff && !app.isPaused
            if isNew { app.isPaused = true }
            state.apps[pid] = app
            return isNew
        }
        guard isNew else { return }
        rememberPausedModes()
        log.notice("Gliding: pid \(pid, privacy: .public) is in the accessibility mode that lets its windows glide; switched off while they are moved")
        resumeGliding(pid, after: Self.glideRest)
    }

    /// Whether windows of app `pid` may glide to where they are moved.
    func mayGlide(_ pid: pid_t) -> Bool {
        gliding.withLock { $0.apps[pid]?.mayGlide == true }
    }

    private func resumeGliding(_ pid: pid_t, after delay: TimeInterval, tries: Int = 0) {
        queue.asyncAfter(deadline: .now() + delay) {
            guard let app = self.gliding.withLock({ $0.apps[pid] }), app.isPaused else { return }
            let left = app.lastWrite + Self.glideRest - ProcessInfo.processInfo.systemUptime
            if left > 0.005 { return self.resumeGliding(pid, after: left, tries: tries) }
            guard !self.resumeGliding(pid) else { return }
            guard tries < Self.glideTries else { self.gliding.withLock { $0.apps[pid] = nil }; return }
            self.resumeGliding(pid, after: min(10, Self.glideRest * pow(2, Double(tries))), tries: tries + 1)
        }
    }

    /// Gives an app its mode back, if Multisway switched it off. False when the app doesn't answer: macOS keeps only five
    /// requests for one that hangs, so it may never get this one.
    @discardableResult
    private func resumeGliding(_ pid: pid_t) -> Bool {
        guard let app = gliding.withLock({ $0.apps[pid] }), app.isPaused else {
            gliding.withLock { $0.apps[pid] = nil }
            return true
        }
        let element = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(element, app.isAsked ? 0.1 : 0.25)
        var value: CFTypeRef?
        // Some apps count how often they are asked.
        if app.isAsked, AXUIElementCopyAttributeValue(element, Self.glidingMode as CFString, &value) == .cannotComplete { return false }
        if value as? Bool != true,
           AXUIElementSetAttributeValue(element, Self.glidingMode as CFString, kCFBooleanTrue) == .cannotComplete {
            gliding.withLock { $0.apps[pid]?.isAsked = true }
            return false
        }
        gliding.withLock { $0.apps[pid] = nil }
        rememberPausedModes()
        return true
    }

    /// The apps whose mode is off right now, in case Multisway is killed meanwhile.
    private static let pausedModes = "pausedAccessibilityModes"

    func rememberPausedModes() {
        let paused = gliding.withLock { $0.apps.filter(\.value.isPaused).keys.sorted() }.map { "\($0) \(NSRunningApplication(processIdentifier: $0)?.bundleIdentifier ?? "")" }
        UserDefaults.standard.set(paused.isEmpty ? nil : paused.sorted(), forKey: Self.pausedModes)
    }

    /// At launch: gives the mode back to apps that were left without it, because Multisway was killed while it moved a window.
    func resumeGlidingAfterCrash() {
        let left = UserDefaults.standard.stringArray(forKey: Self.pausedModes) ?? []
        guard !left.isEmpty else { return }
        queue.async {
            for entry in left {
                // The same app still, not another one that has got its number since.
                let parts = entry.split(separator: " ", maxSplits: 1)
                guard let pid = parts.first.flatMap({ pid_t($0) }), let app = NSRunningApplication(processIdentifier: pid),
                      app.bundleIdentifier ?? "" == (parts.count > 1 ? String(parts[1]) : "") else { continue }
                self.gliding.withLock {
                    $0.apps[pid, default: Gliding(lastWrite: 0, nextCheck: 0)].isPaused = true
                    $0.apps[pid]?.isAsked = true
                }
                self.resumeGliding(pid, after: 0)
                self.log.notice("Gliding: pid \(pid, privacy: .public) gets its accessibility mode back; Multisway didn't quit properly the last time")
            }
            self.rememberPausedModes()
        }
    }

    /// Multisway quits: every app gets its mode back now, and none loses it again.
    func resumeGlidingNow() {
        queue.sync {
            let apps = self.gliding.withLock { state in
                state.isQuitting = true
                return Array(state.apps.keys)
            }
            for pid in apps { self.resumeGliding(pid) }
        }
    }
}
