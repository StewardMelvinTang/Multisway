import AppKit
import SwiftUI

@main
@MainActor
final class MultiswayApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let layoutKey = "windowLayout"
    private let permissionMessage = "Enable Accessibility in Settings to control windows."
    private let settings = ShortcutSettings()
    private let menu = NSMenu()
    private let statusMessage = NSMenuItem()
    private let layoutMenu = NSMenu(title: "Layout")
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var lastExternalPID: pid_t?
    private var lastWindowMessage: String?
    private var menuContext: (token: UUID, pid: pid_t?)?
    private lazy var windows = WindowController { [weak self] message in
        self?.lastWindowMessage = message
    }
    private lazy var shortcuts = GlobalShortcuts { [weak self] action in
        self?.perform(action.command)
    }

    static func main() {
        let application = NSApplication.shared
        let delegate = MultiswayApp()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = NSApplication.shared.setActivationPolicy(.accessory)
        rememberExternalApp(NSWorkspace.shared.frontmostApplication)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(activated(_:)),
                              name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(terminated(_:)),
                              name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.split.2x1",
                                    accessibilityDescription: "Multisway")
        item.button?.toolTip = "Multisway"
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item

        for action in ShortcutAction.allCases {
            if action == .next { menu.addItem(.separator()) }
            addMenuItem(action.title, #selector(windowAction(_:))).tag = action.rawValue
        }

        menu.addItem(.separator())
        let layoutItem = addMenuItem("Layout", nil)
        for (index, layout) in WindowLayout.allCases.enumerated() {
            let item = NSMenuItem(title: layout.rawValue, action: #selector(changeLayout(_:)), keyEquivalent: "")
            item.tag = index
            item.target = self
            layoutMenu.addItem(item)
        }
        layoutItem.submenu = layoutMenu
        menu.addItem(.separator())
        statusMessage.isEnabled = false
        menu.addItem(statusMessage)
        addMenuItem("Settings…", #selector(showSettings), key: ",")
        addMenuItem("Quit Multisway", #selector(quit), key: "q")

        settings.onChange = { [weak self] in self?.registerShortcuts() }
        registerShortcuts()
    }

    func applicationWillTerminate(_ notification: Notification) {
        shortcuts.stop()
    }

    func menuWillOpen(_ menu: NSMenu) {
        let context = (token: UUID(), pid: externalPID)
        menuContext = context
        windows.captureMenuTarget(context.token, pid: context.pid)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if AccessibilityPermission.isGranted {
            if lastWindowMessage == permissionMessage { lastWindowMessage = nil }
            statusMessage.title = lastWindowMessage ?? ""
        } else {
            statusMessage.title = permissionMessage
        }
        statusMessage.isHidden = statusMessage.title.isEmpty
        let layout = selectedLayout
        for (index, item) in layoutMenu.items.enumerated() {
            item.state = WindowLayout.allCases[index] == layout ? .on : .off
        }
    }

    private var externalPID: pid_t? {
        let front = NSWorkspace.shared.frontmostApplication
        rememberExternalApp(front)
        return front?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? lastExternalPID : front?.processIdentifier
    }

    private var selectedLayout: WindowLayout {
        UserDefaults.standard.string(forKey: layoutKey).flatMap(WindowLayout.init(rawValue:)) ?? .halves
    }

    private func perform(_ command: WindowCommand, fromMenu: Bool = false) {
        let context = fromMenu ? menuContext : nil
        if fromMenu && context == nil { return }
        let pid = fromMenu ? context?.pid : NSWorkspace.shared.frontmostApplication?.processIdentifier
        windows.perform(command, pid: pid, menuToken: context?.token, layout: selectedLayout,
                        displays: WindowDisplay.connected)
    }

    private func rememberExternalApp(_ app: NSRunningApplication?) {
        if let pid = app?.processIdentifier, pid != ProcessInfo.processInfo.processIdentifier {
            lastExternalPID = pid
        }
    }

    @objc private func activated(_ notification: Notification) {
        rememberExternalApp(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }

    @objc private func terminated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        if lastExternalPID == app.processIdentifier { lastExternalPID = nil }
        windows.appTerminated(app.processIdentifier)
    }

    @objc private func displayChanged() {
        windows.screenParametersChanged()
    }

    @discardableResult
    private func addMenuItem(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func windowAction(_ item: NSMenuItem) {
        guard let action = ShortcutAction(rawValue: item.tag) else { return }
        perform(action.command, fromMenu: true)
    }

    @objc private func changeLayout(_ item: NSMenuItem) {
        let layout = WindowLayout.allCases[item.tag]
        guard layout != selectedLayout else { return }
        UserDefaults.standard.set(layout.rawValue, forKey: layoutKey)
        if AccessibilityPermission.isGranted {
            perform(.layout(layout))
        }
    }

    private func registerShortcuts() {
        settings.unavailable = shortcuts.update(settings.digits)
    }

    @objc private func showSettings() {
        let window: NSWindow
        if let settingsWindow {
            window = settingsWindow
        } else {
            window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(shortcuts: settings)))
            window.title = "Multisway Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}
