import AppKit
import os
#if SPARKLE
import Sparkle
#endif

/// Software updates for the direct-download build, through Sparkle 2. The menu's **Update Available…**, **Check for Updates…**
/// on the About page and the switches in Settings → General all go through this one object.
///
/// Debug and Release define `SPARKLE` and link Sparkle.framework. The AppStore configuration doesn't:
/// Sparkle is compiled out, `isAvailable` is false and the settings are not shown, since
/// the Mac App Store updates the app itself.
///
/// The updater starts only in a release, which has a feed address and a key in its Info.plist
/// (`UpdateConfiguration`). In every other build it stays off and the controls say why. Settings hears from it when
/// Sparkle begins or ends a check, or changes one of the two settings itself.
@MainActor
final class SoftwareUpdate: NSObject, ObservableObject {
    static let shared = SoftwareUpdate()
    private static let log = Logger(subsystem: "com.multisway.app", category: "SoftwareUpdate")

    /// Why updates are off in this build, or nil once the updater has started.
    private(set) var unavailableReason: String?

    /// A newer version has been found and not skipped. The menu then offers it.
    private(set) var hasFoundUpdate = false

    #if SPARKLE
    private var updater: SPUUpdater?
    private var changes: [NSKeyValueObservation] = []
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
        updater != nil
        #else
        false
        #endif
    }

    /// False while a check or an update is already in progress, or when the updater isn't running.
    var canCheckForUpdates: Bool {
        #if SPARKLE
        updater?.canCheckForUpdates ?? false
        #else
        false
        #endif
    }

    /// Sparkle's own setting (`SUEnableAutomaticChecks` in the app's defaults).
    var automaticallyChecksForUpdates: Bool {
        get {
            #if SPARKLE
            updater?.automaticallyChecksForUpdates ?? false
            #else
            false
            #endif
        }
        set {
            #if SPARKLE
            updater?.automaticallyChecksForUpdates = newValue
            #endif
        }
    }

    /// Sparkle's own setting (`SUAutomaticallyUpdate`), off until it is turned on: a new version is downloaded without asking
    /// and installed when Multisway quits. Always false while automatic checks are off.
    var automaticallyInstallsUpdates: Bool {
        get {
            #if SPARKLE
            updater?.automaticallyDownloadsUpdates ?? false
            #else
            false
            #endif
        }
        set {
            #if SPARKLE
            updater?.automaticallyDownloadsUpdates = newValue
            #endif
        }
    }

    /// Starts the updater once, at launch. Does nothing without Sparkle or without a feed.
    func start() {
        #if SPARKLE
        guard updater == nil else { return }
        let info = Bundle.main.infoDictionary ?? [:]
        switch UpdateConfiguration.validate(feedURL: info["SUFeedURL"] as? String,
                                            publicKey: info["SUPublicEDKey"] as? String) {
        case .failure(let problem):
            unavailableReason = problem.explanation
            Self.log.info("Updater not started: \(String(describing: problem), privacy: .public)")
        case .success:
            let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main,
                                     userDriver: UpdateWindows(hostBundle: .main, delegate: self), delegate: self)
            do {
                try updater.start()
                self.updater = updater
                unavailableReason = nil
                changes = [\.canCheckForUpdates, \.automaticallyChecksForUpdates, \.automaticallyDownloadsUpdates].map {
                    // Sparkle changes them on the main thread only.
                    updater.observe($0) { [weak self] _, _ in MainActor.assumeIsolated { self?.objectWillChange.send() } }
                }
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
        guard let updater else { return }
        // A menu bar app is never frontmost on its own; bring Sparkle's window forward with it.
        NSApplication.shared.activate()
        updater.checkForUpdates()
        #endif
    }
}

#if SPARKLE
extension SoftwareUpdate: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { hasFoundUpdate = true }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) { hasFoundUpdate = false }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem,
                 state: SPUUserUpdateState) {
        if choice == .skip { hasFoundUpdate = false }
    }

    /// Now macOS asks for an administrator's password if this user may not replace the app. Sparkle waits for it on the main
    /// thread, and every click would wait too.
    func updater(_ updater: SPUUpdater, willExtractUpdate item: SUAppcastItem) {
        // Sparkle asks if the app or its folder can't be written to, and if the app belongs to somebody else.
        let app = Bundle.main.bundleURL, files = FileManager.default
        let isWritable = [app, app.deletingLastPathComponent()].allSatisfy { files.isWritableFile(atPath: $0.path) }
        let owner = try? files.attributesOfItem(atPath: app.path)[.ownerAccountID] as? uid_t
        if !isWritable || owner != getuid() { FilterTap.rest() }
    }
}

extension SoftwareUpdate: SPUStandardUserDriverDelegate {
    /// Multisway is a menu bar app (LSUIElement). Sparkle then shows a scheduled update without taking
    /// the focus from the app in use, instead of warning that a background app should handle it.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}

/// Sparkle's own windows. Three of its messages are alerts with a loop of their own, which Sparkle opens from the main
/// queue: an error, no newer version, and an update installed without a restart. While one of them waited for its OK,
/// the rest of Multisway would stand still (`MainLoop`).
final class UpdateWindows: SPUStandardUserDriver {
    override func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        showAlert { super.showUpdaterError(error, acknowledgement: acknowledgement) }
    }

    override func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        // If this Mac or its macOS is too old for the newest version, there is a button that opens the website.
        let reason = (error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
        let mayOpenPage = reason.map { $0.int32Value >= SPUNoUpdateFoundReason.systemIsTooOld.rawValue } ?? false
        showAlert(handsBackFocus: !mayOpenPage) { super.showUpdateNotFoundWithError(error, acknowledgement: acknowledgement) }
    }

    override func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        // After a restart there is no message.
        guard !relaunched else { return super.showUpdateInstalledAndRelaunched(relaunched, acknowledgement: acknowledgement) }
        showAlert { super.showUpdateInstalledAndRelaunched(relaunched, acknowledgement: acknowledgement) }
    }

    private func showAlert(handsBackFocus: Bool = true, _ alert: @escaping () -> Void) {
        nonisolated(unsafe) let alert = alert
        MainLoop.openAlert {
            // The answer to a click some seconds ago. Whoever has gone on in another app or on another Space still sees it in
            // front of everything, but goes on typing there.
            MainLoop.run(after: 0) {
                let app = NSApplication.shared, window = app.modalWindow
                if app.isHidden { app.unhideWithoutActivation() }
                window?.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                window?.orderFrontRegardless()
            }
            alert()
            if handsBackFocus { (NSApplication.shared.delegate as? MultiswayApp)?.handBackFocus() }
        }
    }
}
#endif
