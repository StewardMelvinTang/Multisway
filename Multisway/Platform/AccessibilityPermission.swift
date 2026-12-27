import AppKit
@preconcurrency import ApplicationServices
import os

extension WindowAccess {
    /// macOS's answer at this moment, a few microseconds from any thread. It can change at any time, so it isn't kept.
    static var current: WindowAccess {
        var everyApp: Bool?
        if #available(macOS 27.3, *) {
            everyApp = AXIsProcessTrustedWithOptions([allApps.key: allApps.value] as CFDictionary)
        }
        return WindowAccess(everyApp: everyApp, trusted: AXIsProcessTrusted())
    }

    /// The option that asks about every app together, instead of whether there is any app at all.
    @available(macOS 27.3, *)
    static var allApps: (key: String, value: String) {
        (kAXTrustedCheckOptionTargetBundleIdentifier as String, kAXTrustedCheckTargetAllApplications as String)
    }
}

@MainActor
enum AccessibilityPermission {
    static var isGranted: Bool { WindowAccess.current == .all }

    /// Asks macOS for access and opens the page in System Settings where it is given (`PermissionText.page`).
    ///
    /// Asking comes first. Before macOS 27.3 it puts Multisway in the page's list, with a dialog the first time. Since
    /// 27.3 it shows nothing and puts Multisway in the menu behind the page's + button.
    static func askAndOpenSettings() {
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        if #available(macOS 27.3, *) { options[WindowAccess.allApps.key] = WindowAccess.allApps.value }
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        // The address is still the page's old name. On macOS 27.3 it leads to System & App Protection Override, not
        // to the page now called Accessibility, which is for assistive apps.
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

extension PermissionGuide.Scene {
    static let settings = "com.apple.systempreferences"

    /// What System Settings has on screen now. The window list tells every app the owner, place and layer of each
    /// window. Titles would need a permission.
    static var current: Self {
        var scene = Self()
        guard let settings = NSRunningApplication.runningApplications(withBundleIdentifier: settings).first?.processIdentifier else { return scene }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = list.compactMap { entry -> (owner: pid_t, name: String, layer: Int, frame: CGRect)? in
            guard let owner = entry[kCGWindowOwnerPID as String] as? pid_t, let layer = entry[kCGWindowLayer as String] as? Int,
                  let bounds = entry[kCGWindowBounds as String] as? [String: CGFloat],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return (owner, entry[kCGWindowOwnerName as String] as? String ?? "", layer, frame)
        }
        // The main window is wider than any sheet on it.
        guard let main = windows.filter({ $0.owner == settings && $0.layer == 0 && $0.frame.width >= 650 && $0.frame.height >= 300 })
            .max(by: { $0.frame.width < $1.frame.width })?.frame else { return scene }
        scene.window = main
        for window in windows where window.owner != ProcessInfo.processInfo.processIdentifier {
            let frame = window.frame
            if ["SecurityAgent", "coreautha"].contains(window.name) {
                scene.password = scene.password || frame.width > 100
            } else if window.layer == NSWindow.Level.popUpMenu.rawValue {
                scene.menu = scene.menu || frame.intersects(main)
            } else if frame != main, frame.height > 100, frame.midX > main.minX, frame.midX < main.maxX,
                      window.owner == settings || isPrivacyPage(window.owner) {
                if window.layer == NSWindow.Level.modalPanel.rawValue, frame.width >= 650 {
                    scene.files = frame
                } else if window.layer == 0, frame.width < 650 {
                    // The question for the password can be a sheet as well, 260 points wide.
                    if frame.width < 300 { scene.alert = true } else { scene.sheet = frame }
                }
            }
        }
        return scene
    }

    /// Whether a process is the one that draws the Privacy & Security pages inside System Settings.
    private static func isPrivacyPage(_ process: pid_t) -> Bool {
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(process, &path, UInt32(path.count))
        return length > 0 && String(decoding: path.prefix(Int(length)), as: UTF8.self).hasSuffix("/SecurityPrivacyExtension")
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

    /// What this copy is allowed to do, as macOS reports it. None of these calls asks the user anything. Asked before
    /// the permission is there, the last two would keep their no until Multisway starts again.
    private static var access: String {
        let windows = WindowAccess.current
        guard windows == .all else { return "windows=\(windows)" }
        return "windows=all listen=\(CGPreflightListenEventAccess()) post=\(CGPreflightPostEventAccess())"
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

    /// Called by the filtering taps for every event. macOS holds an event (and every event after it, the
    /// pointer's moves included) until the tap answers; one answered late is logged, at most every 2 s. One with a mark
    /// was kept and sent again by Multisway or another tool: it is late, but the pointer didn't wait for it.
    static func answered(_ name: String, _ type: CGEventType, _ event: CGEvent) {
        let now = DispatchTime.now().uptimeNanoseconds
        guard event.timestamp > 0, now > event.timestamp else { return }
        let late = Double(now - event.timestamp) / 1_000_000
        guard late >= 150, late < 60_000 else { return }
        let time = ProcessInfo.processInfo.systemUptime
        guard time - (lastLate[name] ?? 0) >= 2 else { return }
        lastLate[name] = time
        let why = event.getIntegerValueField(.eventSourceUserData) == 0 ? "the pointer waited that long" : "it was kept and sent again"
        log.notice("Tap \(name, privacy: .public): type \(type.rawValue, privacy: .public) answered \(Int(late), privacy: .public) ms after it happened; \(why, privacy: .public)")
    }
    private static var lastLate: [String: Double] = [:]

    /// macOS turned a filtering tap off because it answered too slowly (the events waited meanwhile).
    static func timedOut(_ name: String) {
        log.notice("Tap \(name, privacy: .public): turned off by macOS for answering too slowly; turned back on")
    }

    /// Called before every `CGEvent.post`. The post itself reports nothing back.
    static func posting(_ name: String, _ type: CGEventType, to location: CGEventTapLocation) {
        log.notice("Post \(name, privacy: .public): type \(type.rawValue, privacy: .public) to \(location == .cghidEventTap ? "HID" : "session", privacy: .public); post=\(CGPreflightPostEventAccess(), privacy: .public)")
    }

    /// Called when a tap gives back what it kept from the apps.
    static func givingBack(_ name: String, _ events: [CGEvent], because reason: String) {
        let types = events.map { String($0.type.rawValue) }.joined(separator: ", ")
        log.notice("Tap \(name, privacy: .public): gives back type \(types, privacy: .public): \(reason, privacy: .public)")
    }

    /// Called when a press that a tap kept goes to nobody.
    static func dropping(_ name: String, because reason: String) {
        log.notice("Tap \(name, privacy: .public): drops the press it kept: \(reason, privacy: .public)")
    }

    /// Called when a tap sees an event Multisway posted itself (by its tag): proof that the post arrived.
    static func postArrived(_ name: String, seenBy tap: String, _ type: CGEventType) {
        log.notice("Post \(name, privacy: .public) arrived at tap \(tap, privacy: .public): type \(type.rawValue, privacy: .public)")
    }
}
