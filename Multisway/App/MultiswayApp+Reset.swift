import AppKit

// Starting over: Settings → About → Reset Multisway….
extension MultiswayApp {
    /// Deletes all that Multisway has stored and opens it again, as on the first day. macOS keeps its permission, so only
    /// the welcome screen comes up. No window is touched.
    func reset() {
        // It has to quit for this: everything in memory comes from what is deleted.
        startsOver = true
        Self.restart { self.startsOver = false }
    }

    /// The last thing before Multisway quits, so nothing is saved after it.
    func forgetEverything() {
        windows.stopSavingStacks()
        // The login item belongs to macOS and would outlive the settings.
        try? LaunchAtLogin.setEnabled(false)
        if let domain = Bundle.main.bundleIdentifier { Self.deleteSettings(in: domain) }
    }

    /// Everything Multisway stores is in its settings: the shortcuts, layouts, workspaces and stacks too.
    static func deleteSettings(in domain: String) {
        UserDefaults.standard.removePersistentDomain(forName: domain)
        CFPreferencesAppSynchronize(domain as CFString)
    }

    /// Quits, and opens Multisway again once it is gone. `failed` is called if that isn't possible: then it goes on running.
    static func restart(orElse failed: @escaping @MainActor () -> Void = {}) {
        let later = Process()
        later.executableURL = URL(filePath: "/bin/sh")
        // Opened while this one is still there, macOS would only bring this one forward. An update that waited for the end is
        // installed first, and Sparkle's installer would close what opens meanwhile. Neither takes this long. If the app has
        // been moved, macOS still finds it by its identifier.
        later.arguments = ["-c", """
            n=0; while kill -0 $1 2>/dev/null && [ $n -lt 100 ]; do sleep 0.1; n=$((n+1)); done
            n=0; while /usr/bin/pgrep -qf "Sparkle.* $2" && [ $n -lt 120 ]; do sleep 0.5; n=$((n+1)); done
            /usr/bin/open "$0" || /usr/bin/open -b "$2"
            """, Bundle.main.bundlePath, "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundleIdentifier ?? ""]
        guard (try? later.run()) != nil else { return failed() }
        // Not from inside the click or the alert that asked for it.
        MainLoop.run {
            NSApplication.shared.terminate(nil)
            // Still here: something refused to quit.
            later.terminate()
            failed()
        }
    }
}
