import AppKit
import SwiftUI

// Shortcut registration, appearance, the Settings window and Quit.
extension MultiswayApp {
    func registerShortcuts() {
        settings.unavailable = shortcuts.update(settings.bindings)
        refreshShortcutHints()
    }

    func applyAppearance(_ appearance: AppAppearance) {
        let native = appearance.native
        NSApp.appearance = native
        statusItem?.button?.appearance = native
        func applyToMenu(_ menu: NSMenu) {
            menu.appearance = native
            for item in menu.items {
                if let submenu = item.submenu { applyToMenu(submenu) }
            }
        }
        applyToMenu(menu)
        stackBar.applyPreferences()
    }

    /// Shows or hides the status item. While hidden, opening the app again shows Settings.
    func applyMenuBarVisibility() {
        statusItem?.isVisible = MenuBarPreference.visible
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc func showSettings() {
        openSettings(pane: nil)
    }

    func openSettings(pane: SettingsPane?) {
        if let pane { settingsModel.pane = pane }
        let window: NSWindow
        if let settingsWindow {
            window = settingsWindow
        } else {
            var actions = SettingsActions()
            actions.stackBarChanged = { [weak self] in
                self?.stackBar.restoreDismissed()
                self?.refreshStackBar()
            }
            actions.stackAppearanceChanged = { [weak self] in self?.stackBar.applyPreferences() }
            actions.pointerMoveChanged = { [weak self] in self?.refreshPointerMove() }
            actions.appearanceChanged = { [weak self] appearance in self?.applyAppearance(appearance) }
            actions.autoJoinChanged = { [weak self] in
                guard let self, AutoStackPreference.enabled else { return }
                self.windows.adoptMatchingWindows(layout: self.displayLayouts, displays: WindowDisplay.connected)
            }
            actions.menuBarChanged = { [weak self] in self?.applyMenuBarVisibility() }
            actions.maximizedWindowsChanged = { [weak self] in self?.applyMaximizedWindows() }
            actions.highlightChanged = { [weak self] in
                self?.preview.clear()
                self?.dividers.invalidateHover()
            }
            actions.chooseLayout = { [weak self] id in self?.chooseLayout(id) }
            actions.chooseDisplay = { [weak self] id in self?.selectLayoutDisplay(id) }
            actions.pillModeChanged = { [weak self] in self?.applyPillVisibilityMode() }
            actions.stackStyleChanged = { [weak self] in self?.applyStackStyle() }
            actions.editLayouts = { [weak self] in self?.showLayoutEditor() }
            actions.showWelcome = { [weak self] in self?.showOnboarding() }
            let view = SettingsView(model: settingsModel, shortcuts: settings, actions: actions)
            window = Self.hostedWindow(size: SettingsView.windowSize, title: "Multisway Settings",
                                       miniaturizable: true, rootView: view)
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
        refreshStackBar()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if notification.object as? NSWindow === settingsWindow { refreshStackBar() }
    }

    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSWindow === settingsWindow {
            DispatchQueue.main.async { [weak self] in self?.refreshStackBar() }
        }
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        if closing === layoutEditor {
            layoutEditor = nil
            DispatchQueue.main.async { [weak self] in
                self?.refreshPointerMove()
                self?.refreshStackBar()
            }
        }
        if closing === settingsWindow {
            stackBar.hide()
            settings.isRecording = false
            // Drop the window and its SwiftUI hierarchy so Settings costs nothing while closed.
            settingsWindow = nil
            DispatchQueue.main.async { [weak self] in
                closing?.contentView = nil
                self?.refreshStackBar()
            }
        }
        if closing === onboardingWindow {
            OnboardingPreference.completed = true
            onboardingWindow = nil
            DispatchQueue.main.async { closing?.contentView = nil }
        }
    }

    @objc func quit() {
        NSApplication.shared.terminate(nil)
    }

    /// Settings → Window Stacks → Maximized Windows changed: the whole-screen stacks are formed or let go, windows
    /// that already fill the screen join, and the title-bar click tap is installed or removed.
    func applyMaximizedWindows() {
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        windows.maximizedStacksChanged(frontmost: frontmost == ProcessInfo.processInfo.processIdentifier ? externalPID : frontmost)
        if MaximizedWindowsPreference.stacksMaximized {
            windows.adoptMatchingWindows(layout: displayLayouts, displays: WindowDisplay.connected)
        }
        refreshPointerMove()
        refreshStackBar()
    }
}
