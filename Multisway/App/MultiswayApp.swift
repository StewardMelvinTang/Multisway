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
    private let preview = ZonePreview()
    private let switcher = StackSwitcher()
    private let stackBar = StackBar()
    private var stackBarRequest: UUID?
    private var showingDragPreview = false
    private var menuIsOpen = false
    private var switcherRequest: UUID?
    private var menuContext: (token: UUID, pid: pid_t?)?
    private lazy var windows = WindowController(stackChanged: { [weak self] in
        self?.refreshStackBar()
    }, status: { [weak self] message in
        self?.lastWindowMessage = message
    })
    private lazy var drag = TitleBarDragMonitor(windows: windows, layout: { [weak self] in
        self?.selectedLayout ?? .halves
    }, preview: { [weak self] side, frame in
        guard let self else { return }
        let showing = side != nil
        if showing != self.showingDragPreview {
            self.showingDragPreview = showing
            if showing { self.dismissSwitcher() }
            self.refreshStackBar()
        }
        self.preview.update(side: side, frame: frame)
    })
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
        workspace.addObserver(self, selector: #selector(spaceChanged),
                              name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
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
        switcher.onDismiss = { [weak self] in self?.refreshStackBar() }
        drag.refreshPermission()
    }

    func applicationWillTerminate(_ notification: Notification) {
        shortcuts.stop()
        drag.stop()
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        refreshStackBar()
        dismissSwitcher()
        drag.cancel()
        let context = (token: UUID(), pid: externalPID)
        menuContext = context
        windows.captureMenuTarget(context.token, pid: context.pid)
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        refreshStackBar()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        drag.refreshPermission()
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
        dismissSwitcher()
        drag.cancel()
        let displays = WindowDisplay.connected
        if case .showStack = command {
            let request = UUID()
            switcherRequest = request
            windows.perform(command, pid: pid, menuToken: context?.token, layout: selectedLayout, displays: displays) {
                [weak self] snapshot in
                // Wait for AppKit to leave its menu tracking run loop before taking key focus.
                RunLoop.main.perform(inModes: [.default]) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.switcherRequest == request else { return }
                        self.stackBar.hide()
                        self.stackBarRequest = nil
                        self.switcher.show(snapshot) { [weak self] id in
                            self?.windows.selectStackWindow(id, in: snapshot.zone, origin: self?.externalPID ?? pid)
                        }
                    }
                }
            }
        } else {
            windows.perform(command, pid: pid, menuToken: context?.token, layout: selectedLayout, displays: displays)
        }
    }

    private func refreshStackBar() {
        stackBarRequest = nil
        guard !menuIsOpen, !showingDragPreview, !switcher.isVisible,
              UserDefaults.standard.object(forKey: "showAutomaticStackBar") as? Bool != false,
              AccessibilityPermission.isGranted else {
            stackBar.hide()
            return
        }
        let request = UUID()
        stackBarRequest = request
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(60)) { [weak self] in
            guard let self, self.stackBarRequest == request else { return }
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            self.windows.activeStack(pid: pid, layout: self.selectedLayout, displays: WindowDisplay.connected) {
                [weak self] snapshot in
                guard let self, self.stackBarRequest == request,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                self.stackBar.update(snapshot) { [weak self] id in
                    guard let snapshot else { return }
                    self?.windows.selectStackWindow(id, in: snapshot.zone, origin: pid)
                }
            }
        }
    }

    private func dismissSwitcher() {
        switcherRequest = nil
        switcher.dismiss()
    }

    private func rememberExternalApp(_ app: NSRunningApplication?) {
        if let pid = app?.processIdentifier, pid != ProcessInfo.processInfo.processIdentifier {
            lastExternalPID = pid
        }
    }

    @objc private func activated(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        rememberExternalApp(app)
        stackBar.hideIfUnrelated(to: app?.processIdentifier)
        drag.refreshPermission()
        refreshStackBar()
    }

    @objc private func spaceChanged() {
        stackBar.hide()
        dismissSwitcher()
        drag.cancel()
        refreshStackBar()
    }

    @objc private func terminated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        if lastExternalPID == app.processIdentifier { lastExternalPID = nil }
        windows.appTerminated(app.processIdentifier)
    }

    @objc private func displayChanged() {
        windows.screenParametersChanged()
        drag.cancel()
        dismissSwitcher()
        stackBar.hide()
        refreshStackBar()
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
            window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(shortcuts: settings, stackBarChanged: { [weak self] in self?.refreshStackBar() })))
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
