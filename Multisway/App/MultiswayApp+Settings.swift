import AppKit
import SwiftUI

// Shortcut registration, appearance, the Settings window and Quit.
extension MultiswayApp {
    func registerShortcuts() {
        settings.unavailable = shortcuts.update(settings.bindings)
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

    @objc func showPermissions() {
        openSettings(pane: .permissions)
    }

    /// When macOS has allowed Multisway since the last look, everything that waited for it starts: the event taps, and
    /// with the displays the chosen layouts and the saved stacks.
    func noticePermission() {
        let granted = AccessibilityPermission.isGranted
        defer { hadPermission = granted }
        guard granted, !hadPermission else { return }
        drag.refreshPermission()
        displayChanged()
    }

    func openSettings(pane: SettingsPane?) {
        if let pane { settingsModel.pane = pane }
        let window: NSWindow
        if let settingsWindow {
            window = settingsWindow
        } else {
            // It opens on the display in use, and starts with that one's layout.
            layoutDisplayID = displayInUse()
            rebuildLayoutMenus()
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
            actions.reset = { [weak self] in self?.reset() }
            let view = SettingsView(model: settingsModel, shortcuts: settings, actions: actions)
            window = Self.hostedWindow(size: SettingsView.windowSize, title: "Multisway Settings",
                                       miniaturizable: true, rootView: view)
            window.delegate = self
            Self.center(window, on: layoutDisplay)
            settingsWindow = window
        }
        present(window)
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
        let ownWindow = closing != nil && (closing === settingsWindow || closing === onboardingWindow)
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
        if ownWindow {
            // After the window has gone: back to a menu bar app once neither window is open.
            DispatchQueue.main.async { [weak self] in self?.updateDockPresence(showing: false) }
        }
    }

    @objc func quit() {
        NSApplication.shared.terminate(nil)
    }

    /// Stack maximized windows or Green button maximizes changed: the whole-screen stacks are formed or let go, windows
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

    // MARK: Dock icon and menu bar while Settings is open

    /// Multisway is a menu bar app (activation policy `.accessory`): no Dock icon, no menu bar. While Settings or the
    /// welcome window is open it is a regular app, with a Dock icon (a click on it brings Settings forward through
    /// `applicationShouldHandleReopen`) and a main menu, so the window can be found with ⌘-Tab and the Dock, and
    /// copy and paste work in its text fields. When the last of the two closes it goes back to `.accessory`, and the
    /// app that was in front before gets the focus back.
    func updateDockPresence(showing: Bool) {
        #if DEBUG
        if DebugSnapshots.directory != nil { return }
        #endif
        let open = showing || settingsWindow != nil || onboardingWindow != nil
        let app = NSApplication.shared
        if open {
            if app.mainMenu == nil || app.mainMenu?.items.isEmpty == true { app.mainMenu = Self.mainMenu(target: self) }
            if app.activationPolicy() != .regular { _ = app.setActivationPolicy(.regular) }
        } else if app.activationPolicy() != .accessory {
            let wasActive = app.isActive
            _ = app.setActivationPolicy(.accessory)
            if wasActive, let pid = lastExternalPID { AppActivation.bringForward(pid) }
        }
    }

    /// After an alert that no window of Multisway's stands behind: the app that was in front before gets the focus back.
    func handBackFocus() {
        guard NSApplication.shared.isActive, settingsWindow == nil, onboardingWindow == nil, layoutEditor == nil,
              let pid = lastExternalPID else { return }
        AppActivation.bringForward(pid)
    }

    /// The menu bar shown while Settings is open: Multisway (About, Settings…, Hide, Quit), Edit and Window.
    static func mainMenu(target: MultiswayApp) -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command,
                  target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }
        _ = submenu("Multisway", [
            item("About Multisway", #selector(MultiswayApp.showAbout), target: target),
            .separator(),
            item("Settings…", #selector(MultiswayApp.showSettings), ",", target: target),
            .separator(),
            item("Hide Multisway", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit Multisway", #selector(MultiswayApp.quit), "q", target: target),
        ])
        _ = submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        let window = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
        ])
        NSApplication.shared.windowsMenu = window
        return main
    }

    @objc func showAbout() {
        openSettings(pane: .about)
    }
}
