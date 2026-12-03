import AppKit
@preconcurrency import ApplicationServices
import os

@MainActor
enum AccessibilityPermission {
    static var isGranted: Bool {
        AXIsProcessTrusted()
    }

    static func request() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// Opens System Settings ▸ Privacy & Security ▸ Accessibility.
    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Logs whether Multisway's event taps and posted events work, so a build that can't use them (an App
/// Sandbox build, or a Mac where a permission was taken away) says so instead of failing quietly.
/// Lines go to the unified log, subsystem `com.multisway.app`, category `EventAccess`:
///
///     log stream --level info --predicate 'subsystem == "com.multisway.app" && category == "EventAccess"'
@MainActor
enum EventAccess {
    private static let log = Logger(subsystem: "com.multisway.app", category: "EventAccess")
    /// Taps that have reported their first event since they were created.
    private static var heard: Set<String> = []

    static var isSandboxed: Bool { ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil }

    /// What this copy is allowed to do, as macOS reports it. None of these calls asks the user anything.
    private static var access: String {
        "accessibility=\(AXIsProcessTrusted()) listen=\(CGPreflightListenEventAccess()) post=\(CGPreflightPostEventAccess())"
    }

    static func logLaunch() {
        log.notice("Launch: \(Bundle.main.bundleIdentifier ?? "?", privacy: .public) sandboxed=\(isSandboxed, privacy: .public) \(access, privacy: .public)")
    }

    /// Called after every `CGEvent.tapCreate`, with its result (nil when macOS refused the tap).
    static func tapCreated(_ name: String, listenOnly: Bool, tap: CFMachPort?) {
        heard.remove(name)
        let result = tap.map { CGEvent.tapIsEnabled(tap: $0) ? "created, enabled" : "created, NOT enabled" } ?? "FAILED"
        log.notice("Tap \(name, privacy: .public) (\(listenOnly ? "listen-only" : "filter", privacy: .public)): \(result, privacy: .public); \(access, privacy: .public)")
    }

    /// Called from a tap's callback: logs the first event each tap receives, which shows that a tap macOS
    /// created is also being fed events.
    static func received(_ name: String, _ type: CGEventType) {
        guard !heard.contains(name) else { return }
        heard.insert(name)
        log.notice("Tap \(name, privacy: .public): first event, type \(type.rawValue, privacy: .public)")
    }

    /// Called before every `CGEvent.post`. The post itself reports nothing back.
    static func posting(_ name: String, _ type: CGEventType, to location: CGEventTapLocation) {
        log.notice("Post \(name, privacy: .public): type \(type.rawValue, privacy: .public) to \(location == .cghidEventTap ? "HID" : "session", privacy: .public); post=\(CGPreflightPostEventAccess(), privacy: .public)")
    }

    /// Called when a tap sees an event Multisway posted itself (by its tag): proof that the post arrived.
    static func postArrived(_ name: String, seenBy tap: String, _ type: CGEventType) {
        log.notice("Post \(name, privacy: .public) arrived at tap \(tap, privacy: .public): type \(type.rawValue, privacy: .public)")
    }
}
