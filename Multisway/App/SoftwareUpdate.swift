import AppKit
import os
#if SPARKLE
import Sparkle
#endif

/// Software updates for the direct-download build, through Sparkle 2. The menu bar item's
/// **Check for Updates…** and **Settings → General → Updates** both go through this one object.
///
/// Debug and Release define `SPARKLE` and link Sparkle.framework. The AppStore configuration doesn't:
/// Sparkle is compiled out, `isAvailable` is false and the menu item and setting are not shown, since
/// the Mac App Store updates the app itself.
///
/// The updater starts only in a release, which has a feed address and a key in its Info.plist
/// (`UpdateConfiguration`). In every other build it stays off and the controls say why.
@MainActor
final class SoftwareUpdate: NSObject {
    static let shared = SoftwareUpdate()
    private static let log = Logger(subsystem: "com.multisway.app", category: "SoftwareUpdate")

    /// Why updates are off in this build, or nil once the updater has started.
    private(set) var unavailableReason: String?

    #if SPARKLE
    private var controller: SPUStandardUpdaterController?
    #endif

    /// True in builds that include Sparkle (Debug and Release), whether or not it is configured.
    var isAvailable: Bool {
        #if SPARKLE
        true
        #else
        false
        #endif
    }

    /// True once the updater has started with a valid feed and key.
    var isRunning: Bool {
        #if SPARKLE
        controller != nil
        #else
        false
        #endif
    }

    /// False while a check or an update is already in progress, or when the updater isn't running.
    var canCheckForUpdates: Bool {
        #if SPARKLE
        controller?.updater.canCheckForUpdates ?? false
        #else
        false
        #endif
    }

    /// Sparkle's own setting (`SUEnableAutomaticChecks` in the app's defaults).
    var automaticallyChecksForUpdates: Bool {
        get {
            #if SPARKLE
            controller?.updater.automaticallyChecksForUpdates ?? false
            #else
            false
            #endif
        }
        set {
            #if SPARKLE
            controller?.updater.automaticallyChecksForUpdates = newValue
            #endif
        }
    }

    /// Starts the updater once, at launch. Does nothing without Sparkle or without a feed.
    func start() {
        #if SPARKLE
        guard controller == nil else { return }
        let info = Bundle.main.infoDictionary ?? [:]
        switch UpdateConfiguration.validate(feedURL: info["SUFeedURL"] as? String,
                                            publicKey: info["SUPublicEDKey"] as? String) {
        case .failure(let problem):
            unavailableReason = problem.explanation
            Self.log.info("Updater not started: \(String(describing: problem), privacy: .public)")
        case .success:
            let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil,
                                                          userDriverDelegate: self)
            do {
                try controller.updater.start()
                self.controller = controller
                unavailableReason = nil
            } catch {
                unavailableReason = "The updater couldn’t start."
                Self.log.error("Updater failed to start: \(error.localizedDescription, privacy: .public)")
            }
        }
        #else
        unavailableReason = "Updates come from the Mac App Store."
        #endif
    }

    @objc func checkForUpdates(_ sender: Any?) {
        #if SPARKLE
        guard let controller else { return }
        // A menu bar app is never frontmost on its own; bring Sparkle's window forward with it.
        NSApplication.shared.activate()
        controller.checkForUpdates(sender)
        #endif
    }
}

#if SPARKLE
extension SoftwareUpdate: SPUStandardUserDriverDelegate {
    /// Multisway is a menu bar app (LSUIElement). Sparkle then shows a scheduled update without taking
    /// the focus from the app in use, instead of warning that a background app should handle it.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
#endif
