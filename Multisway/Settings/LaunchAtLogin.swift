import ServiceManagement

/// Registers Multisway as a login item through `SMAppService` (macOS 13+).
/// The system owns the state: read it back instead of mirroring it in UserDefaults,
/// because the user can also change it in System Settings ▸ General ▸ Login Items.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// True when the item is registered but the user still has to allow it in System Settings.
    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            guard SMAppService.mainApp.status != .enabled else { return }
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(Bundle.main.bundlePath, forKey: "loginItemPath")
        } else {
            guard SMAppService.mainApp.status != .notRegistered else { return }
            try SMAppService.mainApp.unregister()
        }
    }

    /// The login item opens the copy of Multisway that registered it. When that was another copy (a
    /// Debug build in Xcode's DerivedData, say), the login item still opened that copy after a restart.
    /// At launch an installed copy registers itself again once, so the login item opens this copy.
    /// Debug builds never do this, so running one doesn't take the login item over.
    static func claimForThisCopy() {
        #if !DEBUG
        let key = "loginItemPath"
        let path = Bundle.main.bundlePath
        guard SMAppService.mainApp.status == .enabled, UserDefaults.standard.string(forKey: key) != path else { return }
        do {
            try SMAppService.mainApp.unregister()
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(path, forKey: key)
        } catch {
            // Left as it was; the toggle in Settings registers this copy.
        }
        #endif
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
