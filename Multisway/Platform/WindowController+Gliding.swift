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
        var app = gliding[pid] ?? Gliding(lastWrite: 0, nextCheck: 0)
        let inDrag = now - app.lastWrite < Self.glideStep
        app.lastWrite = now
        defer { gliding[pid] = app }
        guard !inDrag || now >= app.nextCheck else { return }
        let element = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(element, 0.05)
        var value: CFTypeRef?
        let answer = AXUIElementCopyAttributeValue(element, Self.glidingMode as CFString, &value)
        app.nextCheck = now + (answer == .cannotComplete ? Self.glideRetry : Self.glideCheck)
        guard answer == .success, value as? Bool == true,
              !NSWorkspace.shared.isVoiceOverEnabled, !NSWorkspace.shared.isSwitchControlEnabled else { return }
        // The answer is an error even when it works, so it says nothing.
        _ = AXUIElementSetAttributeValue(element, Self.glidingMode as CFString, kCFBooleanFalse)
        guard !app.isPaused else { return }
        app.isPaused = true
        log.notice("Gliding: pid \(pid, privacy: .public) is in the accessibility mode that lets its windows glide; switched off while they are moved")
        resumeGliding(pid, after: Self.glideRest)
    }

    private func resumeGliding(_ pid: pid_t, after delay: TimeInterval, tries: Int = 0) {
        queue.asyncAfter(deadline: .now() + delay) {
            guard let app = self.gliding[pid], app.isPaused else { return }
            let left = app.lastWrite + Self.glideRest - ProcessInfo.processInfo.systemUptime
            if left > 0.005 { self.resumeGliding(pid, after: left) } else { self.resumeGliding(pid) }
        }
    }

    /// Gives an app its mode back, if Multisway switched it off.
    private func resumeGliding(_ pid: pid_t) {
        guard gliding.removeValue(forKey: pid)?.isPaused == true else { return }
        let element = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        _ = AXUIElementSetAttributeValue(element, Self.glidingMode as CFString, kCFBooleanTrue)
    }

    /// Multisway quits: every app gets its mode back now.
    func resumeGlidingNow() {
        queue.sync { for pid in Array(self.gliding.keys) { self.resumeGliding(pid) } }
    }
}
