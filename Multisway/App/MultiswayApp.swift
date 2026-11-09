import AppKit
import SwiftUI

@main
@MainActor
final class MultiswayApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let layoutKey = "layoutLibrary"
    private lazy var layouts = LayoutLibrary.restore(from: UserDefaults.standard.data(forKey: layoutKey),
                                                     legacyName: UserDefaults.standard.string(forKey: "windowLayout"))
    private let workspaceKey = "workspaceLibrary"
    private lazy var workspaces = WorkspaceLibrary.restore(from: UserDefaults.standard.data(forKey: workspaceKey))
    private var adjustedPresets: [String: WindowLayout] = [:]
    private var layoutDisplayID: String?
    private let workspaceMenu = NSMenu(title: "Workspaces")
    private var layoutSavePending = false
    private var layoutEditor: NSWindow?
    private var snapItems: [NSMenuItem] = []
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
    private lazy var stackBar = StackBar(readBadges: { [weak self] pids, completion in
        self?.windows.readDockBadges(for: pids, completion: completion)
    })
    private var stackBarRequest: UUID?
    private var showingDragPreview = false
    private var menuIsOpen = false
    private var sessionActive = true
    private var screensAwake = true
    private var sessionNeedsRecovery = false
    private var sessionRecoveryDeadline = 0.0
    private var stackBarRetries = 0
    private var displayRecoveryRequest: Int?
    private var lastDisplaySnapshot: [WindowDisplay] = []
    private var switcherRequest: UUID?
    private var menuContext: (token: UUID, pid: pid_t?)?
    private lazy var windows = WindowController(stackChanged: { [weak self] in
        self?.refreshStackBar()
    }, displayChanged: { [weak self] in
        self?.displayChanged()
    }, status: { [weak self] message in
        self?.lastWindowMessage = message
    }, seamsChanged: { [weak self] seams in
        self?.receiveResizeSeams(seams)
    }, linkedLayoutChanged: { [weak self] previous, proposed, display, changed in
        self?.acceptLinkedLayout(previous: previous, proposed: proposed, display: display, changed: changed)
    })
    private lazy var dividers = ZoneDividers(onResize: { [weak self] display, id, fraction, completion in
        guard let self else { completion(); return }
        self.resizeLayout(display: display, divider: id, to: fraction, completion: completion)
    }, onDismiss: { [weak self] in
        self?.refreshStackBar()
    }, onGrab: { [weak self] in
        self?.drag.cancel()
        self?.dismissSwitcher()
    }, onSettled: { [weak self] in
        guard let self else { return }
        if self.layoutSavePending { self.persistLayouts() }
        self.refreshStackBar()
    }, validate: { [weak self] seam, first, second, done in
        guard let self else { done(false); return }
        self.validateResizeSeam(seam, first: first, second: second, completion: done)
    })
    private lazy var drag = TitleBarDragMonitor(windows: windows, layout: { [weak self] in
        self?.displayLayouts ?? DisplayLayouts()
    }, preview: { [weak self] zone, display in
        self?.updatePreview(zone, display: display)
    }, edgeFinished: { [weak self] in
        guard let self else { return }
        if self.layoutSavePending { self.persistLayouts() }
        self.refreshStackBar()
    }, edgeFeedback: { [weak self] start, current in
        self?.showNativeResizeFeedback(start: start, current: current)
    })
    private lazy var pointerMove = PointerMoveMonitor(windows: windows, layout: { [weak self] in
        self?.displayLayouts ?? DisplayLayouts()
    }, preview: { [weak self] zone, display in
        self?.updatePreview(zone, display: display)
    }, onGrab: { [weak self] in
        guard let self else { return }
        self.drag.cancel()
        self.dismissSwitcher()
        self.refreshStackBar()
    }, onEnd: { [weak self] in
        self?.refreshStackBar()
    })

    private func validateResizeSeam(_ seam: ZoneResizeSeam, first: CGWindowID, second: CGWindowID,
                                    completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        windows.confirmResizeSeam(seam, first: first, second: second, completion: completion)
    }

    private func receiveResizeSeams(_ seams: [ZoneResizeSeam]) {
        dividers.updateSeams(seams)
        refreshAutomaticDividers()
    }

    private func showNativeResizeFeedback(start: CGPoint?, current: CGPoint?) {
        dividers.nativeResizeFeedback(start: start, current: current)
    }

    private func refreshAutomaticDividers() {
        dividers.setAutomaticEnabled(layoutEditor == nil && sessionActive && screensAwake && !menuIsOpen && !showingDragPreview
                                     && !switcher.isVisible && !pointerMove.isMoving
                                     && AccessibilityPermission.isGranted)
    }

    private func updatePreview(_ zone: WindowLayout.Zone?, display: String?) {
        let showing = zone != nil
        if showing != showingDragPreview {
            showingDragPreview = showing
            if showing { dismissSwitcher() }
            refreshStackBar()
        }
        preview.update(zone: zone, display: display)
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
        workspace.addObserver(self, selector: #selector(spaceChanged),
                              name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            workspace.addObserver(self, selector: #selector(screensSlept), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspace.addObserver(self, selector: #selector(screensWoke), name: name, object: nil)
        }
        workspace.addObserver(self, selector: #selector(sessionResigned),
                              name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(sessionResumed),
                              name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(accessibilityDisplayOptionsChanged),
                              name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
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
        applyAppearance(AppAppearance.current)

        menu.addItem(.separator())
        for action in ShortcutAction.allCases.dropFirst(2) {
            addMenuItem(action.title, #selector(windowAction(_:))).tag = action.rawValue
        }

        menu.addItem(.separator())
        addMenuItem("Layout", nil).submenu = layoutMenu
        addMenuItem("Workspaces", nil).submenu = workspaceMenu
        rebuildLayoutMenus()
        rebuildWorkspaceMenu()
        menu.addItem(.separator())
        statusMessage.isEnabled = false
        menu.addItem(statusMessage)
        addMenuItem("Settings…", #selector(showSettings), key: ",")
        addMenuItem("Quit Multisway", #selector(quit), key: "q")

        settings.onChange = { [weak self] in self?.registerShortcuts() }
        registerShortcuts()
        switcher.onDismiss = { [weak self] in self?.refreshStackBar() }
        drag.refreshPermission()
        windows.startDisplayObservation()
        displayChanged()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if layoutSavePending { persistLayouts() }
        windows.stopDisplayObservation()
        shortcuts.stop()
        drag.stop()
        pointerMove.stop()
        dividers.setAutomaticEnabled(false)
        dividers.hide()
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        refreshStackBar()
        dismissSwitcher()
        drag.cancel()
        pointerMove.cancel()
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
        refreshPointerMove()
        if AccessibilityPermission.isGranted {
            if lastWindowMessage == permissionMessage { lastWindowMessage = nil }
            statusMessage.title = lastWindowMessage ?? ""
        } else {
            statusMessage.title = permissionMessage
        }
        statusMessage.isHidden = statusMessage.title.isEmpty
        if let item = layoutMenu.item(withTag: -1) {
            item.title = dividers.isVisible ? "Finish Resizing Zones" : "Resize Zones"
            item.isEnabled = AccessibilityPermission.isGranted && sessionActive && screensAwake
        }
    }

    private var externalPID: pid_t? {
        let front = NSWorkspace.shared.frontmostApplication
        rememberExternalApp(front)
        return front?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? lastExternalPID : front?.processIdentifier
    }

    private var layoutDisplay: String? {
        let displays = WindowDisplay.connected
        return displays.first(where: { $0.id == layoutDisplayID })?.id ?? displays.first?.id
    }

    private var displayLayouts: DisplayLayouts {
        workspaces.layouts(in: layouts, adjusted: adjustedPresets)
    }

    private var selectedLayout: WindowLayout {
        layoutDisplay.map { displayLayouts.layout(for: $0) } ?? layouts.selected
    }

    private func perform(_ command: WindowCommand, fromMenu: Bool = false) {
        let context = fromMenu ? menuContext : nil
        if fromMenu && context == nil { return }
        let pid = fromMenu ? context?.pid : NSWorkspace.shared.frontmostApplication?.processIdentifier
        dismissSwitcher()
        drag.cancel()
        pointerMove.cancel()
        let displays = WindowDisplay.connected
        if case .showStack = command {
            let request = UUID()
            switcherRequest = request
            windows.perform(command, pid: pid, menuToken: context?.token, layout: displayLayouts, displays: displays) {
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
                        self.refreshAutomaticDividers()
                    }
                }
            }
        } else {
            windows.perform(command, pid: pid, menuToken: context?.token, layout: displayLayouts, displays: displays)
        }
    }

    private func refreshStackBar(retryingFocus: Bool = false) {
        refreshAutomaticDividers()
        stackBarRequest = nil
        guard !dividers.isDragging else { return }
        let settings = settingsWindow.flatMap { $0.isKeyWindow ? $0 : nil }
        guard layoutEditor == nil, sessionActive, screensAwake, !menuIsOpen, !showingDragPreview, !switcher.isVisible, !pointerMove.isMoving,
              settings != nil || UserDefaults.standard.object(forKey: "showAutomaticStackBar") as? Bool != false,
              AccessibilityPermission.isGranted else {
            stackBar.hide()
            return
        }
        let request = UUID()
        stackBarRequest = request
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(60)) { [weak self] in
            guard let self, self.stackBarRequest == request else { return }
            if let settings {
                self.windows.visibleStacks(layout: self.displayLayouts, displays: WindowDisplay.connected) { [weak self, weak settings] snapshots in
                    guard let self, let settings, settings.isKeyWindow, self.stackBarRequest == request else { return }
                    self.stackBar.update(snapshots, below: settings) { [weak self] zone, id in
                        self?.windows.selectStackWindow(id, in: zone, origin: self?.externalPID)
                    }
                }
                return
            }
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            self.windows.activeStack(pid: pid, layout: self.displayLayouts, displays: WindowDisplay.connected) {
                [weak self] snapshot in
                guard let self, self.stackBarRequest == request,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                if snapshot == nil, !retryingFocus, self.stackBar.isShowingStack(for: pid) {
                    // The activated app can publish its focused AX window after the activation event.
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(70)) { [weak self] in
                        guard let self, self.stackBarRequest == request else { return }
                        self.refreshStackBar(retryingFocus: true)
                    }
                    return
                }
                if snapshot == nil, self.stackBarRetries > 0,
                   ProcessInfo.processInfo.systemUptime < self.sessionRecoveryDeadline {
                    self.stackBarRetries -= 1
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) { [weak self] in
                        guard let self, self.stackBarRequest == request else { return }
                        self.refreshStackBar()
                    }
                } else if snapshot != nil {
                    self.stackBarRetries = 0
                }
                self.stackBar.update(snapshot.map { [$0] } ?? []) { [weak self] zone, id in
                    self?.windows.selectStackWindow(id, in: zone, origin: pid)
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
        if settingsWindow?.isKeyWindow != true { stackBar.hideIfUnrelated(to: app?.processIdentifier) }
        if !dividers.isDragging { dividers.invalidateHover() }
        if sessionActive && !screensAwake, app?.activationPolicy == .regular, CGDisplayIsAsleep(CGMainDisplayID()) == 0 {
            screensWoke()
        }
        if sessionActive && screensAwake {
            drag.refreshPermission()
            refreshPointerMove()
            let displays = WindowDisplay.connected
            if !displays.isEmpty && displays != lastDisplaySnapshot {
                displayChanged()
            } else if let pid = app?.processIdentifier {
                windows.retryRecovery(for: pid, layout: displayLayouts, displays: displays)
            }
        }
        refreshStackBar()
    }

    @objc private func spaceChanged() {
        layoutEditor?.close()
        if sessionActive && screensAwake {
            stackBarRetries = max(stackBarRetries, 3)
            sessionRecoveryDeadline = max(sessionRecoveryDeadline, ProcessInfo.processInfo.systemUptime + 1.5)
            windows.recoverSpace(WindowDisplay.connected, layout: displayLayouts)
        }
        dividers.hide()
        stackBar.hide()
        dismissSwitcher()
        drag.cancel()
        pointerMove.cancel()
        preview.clear()
        refreshStackBar()
    }

    @objc private func terminated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        if lastExternalPID == app.processIdentifier { lastExternalPID = nil }
        windows.appTerminated(app.processIdentifier)
    }

    @objc private func screensSlept() {
        screensAwake = false
        suspendSessionPresentation()
    }

    @objc private func screensWoke() {
        screensAwake = true
        sessionNeedsRecovery = true
        if sessionActive { drag.refreshPermission() }
        displayChanged()
    }

    @objc private func sessionResigned() {
        sessionActive = false
        suspendSessionPresentation()
    }

    private func suspendSessionPresentation() {
        sessionNeedsRecovery = true
        sessionRecoveryDeadline = 0
        stackBarRetries = 0
        displayChanged()
        drag.stop()
        stackBar.resetPanel()
    }

    @objc private func sessionResumed() {
        sessionActive = true
        screensAwake = CGDisplayIsAsleep(CGMainDisplayID()) == 0
        sessionNeedsRecovery = true
        if screensAwake { drag.refreshPermission() }
        displayChanged()
    }

    @objc private func displayChanged() {
        layoutEditor?.close()
        let revision = windows.beginDisplayTransition()
        pointerMove.refresh(active: false)
        dividers.hide()
        dividers.updateSeams([])
        displayRecoveryRequest = revision
        stackBarRequest = nil
        drag.cancel()
        preview.clear()
        dismissSwitcher()
        stackBar.hide()
        guard sessionActive && screensAwake else { return }
        scheduleDisplayRecovery(revision, delay: 250, retries: 2)
    }

    private func scheduleDisplayRecovery(_ revision: Int, delay: Int, retries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self] in
            guard let self, self.displayRecoveryRequest == revision, self.sessionActive, self.screensAwake else { return }
            let displays = WindowDisplay.connected
            guard !displays.isEmpty else {
                if retries > 0 { self.scheduleDisplayRecovery(revision, delay: 350, retries: retries - 1) }
                return
            }
            self.lastDisplaySnapshot = displays
            self.refreshPointerMove()
            self.rebuildLayoutMenus()
            let resumedSession = self.sessionNeedsRecovery
            if resumedSession {
                self.drag.refreshPermission()
                self.stackBarRetries = 4
                self.sessionRecoveryDeadline = ProcessInfo.processInfo.systemUptime + 2.5
                self.sessionNeedsRecovery = false
            }
            let sessionIsSettling = ProcessInfo.processInfo.systemUptime < self.sessionRecoveryDeadline
            self.windows.recoverDisplays(displays, layout: self.displayLayouts, revision: revision,
                                         resumedSession: sessionIsSettling)
        }
    }

    private func refreshPointerMove() {
        pointerMove.refresh(active: layoutEditor == nil && sessionActive && screensAwake)
    }

    @objc private func accessibilityDisplayOptionsChanged() {
        stackBar.applyPreferences()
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

    private func rebuildLayoutMenus() {
        for item in snapItems { menu.removeItem(item) }
        let assigned = displayLayouts
        let displays = WindowDisplay.connected
        let layoutsOnScreen = displays.map { assigned.layout(for: $0.id) }
        let selected = selectedLayout
        let zones = selected.zones
        let uniform = layoutsOnScreen.allSatisfy { $0.id == selected.id && $0.zones.map(\.title) == zones.map(\.title) }
        let count = layoutsOnScreen.map { $0.zones.count }.max() ?? zones.count
        snapItems = (0..<count).map { index in
            let title: String
            if uniform, zones.indices.contains(index) {
                let zone = zones[index]
                title = zones.count == 2 && ["Left", "Right"].contains(zone.title)
                    ? "Snap \(zone.title)" : "Snap to Zone \(index + 1) · \(zone.title)"
            } else {
                title = "Snap to Zone \(index + 1)"
            }
            let item = NSMenuItem(title: title, action: #selector(snapToZone(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            menu.insertItem(item, at: index)
            return item
        }
        layoutMenu.removeAllItems()
        if displays.count > 1 {
            let item = NSMenuItem(title: "Display", action: nil, keyEquivalent: "")
            let displayMenu = NSMenu(title: "Display")
            displayMenu.appearance = menu.appearance
            for (index, display) in displays.enumerated() {
                let screens = NSScreen.screens
                let label = screens.indices.contains(index) ? screens[index].localizedName : "Display"
                let choice = NSMenuItem(title: "\(index + 1). \(label)", action: #selector(chooseDisplay(_:)), keyEquivalent: "")
                choice.target = self
                choice.representedObject = display.id
                choice.state = display.id == layoutDisplay ? .on : .off
                displayMenu.addItem(choice)
            }
            item.submenu = displayMenu
            layoutMenu.addItem(item)
            layoutMenu.addItem(.separator())
        }
        for layout in layouts.layouts {
            let item = NSMenuItem(title: layout.name, action: #selector(changeLayout(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = layout.id
            item.state = layout.id == selected.id ? .on : .off
            layoutMenu.addItem(item)
        }
        layoutMenu.addItem(.separator())
        let edit = NSMenuItem(title: "Edit Layouts…", action: #selector(showLayoutEditor), keyEquivalent: "")
        edit.target = self
        layoutMenu.addItem(edit)
        let resize = NSMenuItem(title: "Resize Zones", action: #selector(toggleDividers), keyEquivalent: "")
        resize.tag = -1
        resize.target = self
        layoutMenu.addItem(resize)
    }

    @objc private func snapToZone(_ item: NSMenuItem) {
        perform(.snapSlot(item.tag), fromMenu: true)
    }

    @objc private func chooseDisplay(_ item: NSMenuItem) {
        layoutDisplayID = item.representedObject as? String
        rebuildLayoutMenus()
    }

    @objc private func changeLayout(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String, let display = layoutDisplay else { return }
        guard id != selectedLayout.id || adjustedPresets[display] != nil else { return }
        adjustedPresets[display] = nil
        workspaces.assignments[display] = id
        applyLayout()
    }

    private func applyLayout() {
        dividers.hide()
        preview.clear()
        persistLayouts()
        persistWorkspaces()
        rebuildLayoutMenus()
        if AccessibilityPermission.isGranted { perform(.layout) }
    }

    private func persistLayouts() {
        if let data = try? JSONEncoder().encode(layouts) {
            UserDefaults.standard.set(data, forKey: layoutKey)
            layoutSavePending = false
        }
    }

    private func saveLayout(_ layout: WindowLayout, display: String) {
        layouts.update(layout, select: false)
        adjustedPresets[display] = nil
        workspaces.assignments[display] = layout.id
        applyLayout()
    }

    @objc private func showLayoutEditor() {
        if let layoutEditor {
            layoutEditor.makeKeyAndOrderFront(nil)
            return
        }
        let displays = WindowDisplay.connected
        let screens = NSScreen.screens
        guard let id = layoutDisplay, let display = displays.first(where: { $0.id == id }),
              let screen = screens.first(where: { $0.frame == WindowDisplay.appKitFrame(display.bounds) })
        else { return }
        dividers.hide()
        drag.cancel()
        pointerMove.cancel()
        dismissSwitcher()
        let templates = layouts.layouts.map { $0.id == adjustedPresets[id]?.id ? selectedLayout : $0 }
        let usable = WindowDisplay.appKitFrame(display.usableBounds)
        let canvas = CGRect(x: usable.minX - screen.frame.minX, y: screen.frame.maxY - usable.maxY,
                            width: usable.width, height: usable.height)
        let editor = LayoutEditor(templates: templates, initial: selectedLayout, canvasFrame: canvas,
                                  save: { [weak self] layout in
            guard let self, layout.isValid else { return }
            self.layoutEditor?.close()
            self.saveLayout(layout, display: id)
        }, cancel: { [weak self] in
            self?.layoutEditor?.close()
        })
        let window = LayoutEditorPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: true)
        let host = NSHostingView(rootView: editor)
        host.sizingOptions = []
        window.contentView = host
        window.title = "Multisway Layout Editor"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovable = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.delegate = self
        layoutEditor = window
        refreshPointerMove()
        refreshStackBar()
        RunLoop.main.perform(inModes: [.default]) { [weak self, weak window] in
            MainActor.assumeIsolated {
                guard let window, self?.layoutEditor === window else { return }
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    @objc private func toggleDividers() {
        if dividers.isVisible { dividers.hide(); return }
        guard sessionActive, screensAwake, AccessibilityPermission.isGranted else { return }
        drag.cancel()
        dismissSwitcher()
        dividers.show(displayLayouts, displays: WindowDisplay.connected)
    }

    private func resizeLayout(display: String, divider: String, to fraction: Double,
                              completion: @escaping @MainActor @Sendable () -> Void) {
        let previous = displayLayouts
        guard let (proposed, changed) = previous.resizing(display: display, divider: divider, fraction: fraction)
        else { completion(); return }
        windows.resizeZones(from: previous, to: proposed, displays: WindowDisplay.connected) { [weak self] accepted in
            defer { completion() }
            if accepted {
                self?.acceptLinkedLayout(previous: previous, proposed: proposed, display: display, changed: changed)
            }
        }
    }

    private func acceptLinkedLayout(previous: DisplayLayouts, proposed: DisplayLayouts, display: String,
                                    changed: WindowLayout) {
        guard displayLayouts == previous else { return }
        if WindowLayout.presets.contains(where: { $0.id == changed.id }) {
            adjustedPresets[display] = changed
        } else {
            layouts.update(changed, select: false)
            layoutSavePending = true
        }
        refreshStackBar()
        if dividers.isVisible { dividers.show(proposed, displays: WindowDisplay.connected) }
    }

    private func persistWorkspaces() {
        if let data = try? JSONEncoder().encode(workspaces) {
            UserDefaults.standard.set(data, forKey: workspaceKey)
        }
    }

    private func rebuildWorkspaceMenu() {
        workspaceMenu.removeAllItems()
        func action(_ title: String, _ selector: Selector, profile: UUID? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            item.target = self
            item.representedObject = profile?.uuidString
            return item
        }
        for profile in workspaces.profiles {
            workspaceMenu.addItem(action(profile.name, #selector(applyWorkspace(_:)), profile: profile.id))
        }
        if !workspaces.profiles.isEmpty { workspaceMenu.addItem(.separator()) }
        workspaceMenu.addItem(action("Save Current Workspace…", #selector(saveWorkspace)))
        if !workspaces.profiles.isEmpty {
            let manage = NSMenuItem(title: "Manage Workspaces", action: nil, keyEquivalent: "")
            let list = NSMenu(title: "Manage Workspaces")
            list.appearance = menu.appearance
            for profile in workspaces.profiles {
                let item = NSMenuItem(title: profile.name, action: nil, keyEquivalent: "")
                let submenu = NSMenu(title: profile.name)
                submenu.appearance = menu.appearance
                submenu.addItem(action("Rename…", #selector(renameWorkspace(_:)), profile: profile.id))
                submenu.addItem(action("Delete…", #selector(deleteWorkspace(_:)), profile: profile.id))
                item.submenu = submenu
                list.addItem(item)
            }
            manage.submenu = list
            workspaceMenu.addItem(manage)
        }
    }

    private func profileID(_ item: NSMenuItem) -> UUID? {
        (item.representedObject as? String).flatMap(UUID.init(uuidString:))
    }

    @objc private func applyWorkspace(_ item: NSMenuItem) {
        guard let id = profileID(item), let profile = workspaces.profiles.first(where: { $0.id == id }) else { return }
        adjustedPresets.removeAll()
        workspaces.assignments = profile.assignments
        applyLayout()
    }

    @objc private func saveWorkspace() {
        let assignments = workspaces.capturedAssignments(for: WindowDisplay.connected, fallback: layouts.selectedID)
        promptForWorkspaceName(existing: nil) { [weak self] name in
            guard let self else { return }
            self.workspaces.profiles.append(WorkspaceProfile(name: name, assignments: assignments))
            self.persistWorkspaces()
            self.rebuildWorkspaceMenu()
        }
    }

    @objc private func renameWorkspace(_ item: NSMenuItem) {
        guard let id = profileID(item), let profile = workspaces.profiles.first(where: { $0.id == id }) else { return }
        promptForWorkspaceName(existing: profile) { [weak self] name in
            guard let self, let index = self.workspaces.profiles.firstIndex(where: { $0.id == id }) else { return }
            self.workspaces.profiles[index].name = name
            self.persistWorkspaces()
            self.rebuildWorkspaceMenu()
        }
    }

    @objc private func deleteWorkspace(_ item: NSMenuItem) {
        guard let id = profileID(item), let profile = workspaces.profiles.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Delete “\(profile.name)”?"
        alert.informativeText = "The layouts and their current assignments will remain available."
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        NSApplication.shared.activate()
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        workspaces.profiles.removeAll { $0.id == id }
        persistWorkspaces()
        rebuildWorkspaceMenu()
    }

    private func promptForWorkspaceName(existing: WorkspaceProfile?, save: (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = existing == nil ? "Save Current Workspace" : "Rename Workspace"
        alert.informativeText = "A workspace saves layout assignments for your displays."
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 250, height: 24))
        field.placeholderString = "Workspace Name"
        field.setAccessibilityLabel("Workspace Name")
        field.stringValue = existing?.name ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        NSApplication.shared.activate()
        alert.window.initialFirstResponder = field
        while alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if workspaces.nameAvailable(name, excluding: existing?.id) {
                save(name)
                return
            }
            alert.informativeText = "Enter a unique workspace name."
        }
    }

    private func registerShortcuts() {
        settings.unavailable = shortcuts.update(settings.digits)
    }

    private func applyAppearance(_ appearance: AppAppearance) {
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

    @objc private func showSettings() {
        let window: NSWindow
        if let settingsWindow {
            window = settingsWindow
        } else {
            let view = SettingsView(shortcuts: settings, stackBarChanged: { [weak self] in
                self?.stackBar.restoreDismissed()
                self?.refreshStackBar()
            }, stackAppearanceChanged: { [weak self] in
                self?.stackBar.applyPreferences()
            }, pointerMoveChanged: { [weak self] in
                self?.refreshPointerMove()
            }, appearanceChanged: { [weak self] appearance in
                self?.applyAppearance(appearance)
            })
            window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Multisway Settings"
            window.delegate = self
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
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
        if notification.object as? NSWindow === layoutEditor {
            layoutEditor = nil
            DispatchQueue.main.async { [weak self] in
                self?.refreshPointerMove()
                self?.refreshStackBar()
            }
        }
        if notification.object as? NSWindow === settingsWindow {
            stackBar.hide()
            DispatchQueue.main.async { [weak self] in self?.refreshStackBar() }
        }
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}
