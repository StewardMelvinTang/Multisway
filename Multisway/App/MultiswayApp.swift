import AppKit
import SwiftUI

// App coordinator. Owns UI state and connects the window controller, overlays and menus.
// Responsibilities are split across `MultiswayApp+*.swift` extensions; members are
// module-internal so those files can share them. Everything here is main-actor isolated.
@main
@MainActor
final class MultiswayApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let layoutKey = "layoutLibrary"
    lazy var layouts = LayoutLibrary.restore(from: UserDefaults.standard.data(forKey: layoutKey),
                                                     legacyName: UserDefaults.standard.string(forKey: "windowLayout"))
    let workspaceKey = "workspaceLibrary"
    lazy var workspaces = WorkspaceLibrary.restore(from: UserDefaults.standard.data(forKey: workspaceKey))
    /// Built-in layouts whose proportions were changed by dragging a divider, per display ID.
    /// Saved with the layouts, so each monitor keeps its own adjustment across relaunches and reconnects.
    let adjustedKey = "displayLayoutAdjustments"
    lazy var adjustedPresets: [String: WindowLayout] = {
        guard let data = UserDefaults.standard.data(forKey: adjustedKey),
              let stored = try? JSONDecoder().decode([String: WindowLayout].self, from: data) else { return [:] }
        return stored.filter { LayoutLibrary.isPreset($0.value.id) && $0.value.isValid }
    }()
    /// The latest app activation's follow-up exposure checks; a newer activation replaces them.
    var exposureFollowUp: UUID?
    var shownStackZones: Set<ZoneID> = []
    var layoutDisplayID: String?
    let workspaceMenu = NSMenu(title: "Workspaces")
    var layoutSavePending = false
    /// The saved stacks are restored once, at the first display recovery with the permission.
    var stacksRestoreRequested = false
    /// Whether macOS allowed Multisway when it last looked (`noticePermission`).
    var hadPermission = false
    /// Multisway is quitting to start over (`reset`).
    var startsOver = false
    /// Screen lock and screen saver, from system notifications.
    var screenLock = ScreenLockState()
    /// A live divider drag changed a layout that another display also uses.
    var layoutReflowPending = false
    var layoutEditor: NSWindow?
    var snapItems: [NSMenuItem] = []
    /// Present in builds with Sparkle (Debug and Release); enabled while the updater can check.
    var checkForUpdatesItem: NSMenuItem?
    let settings = ShortcutSettings()
    let menu = NSMenu()
    let statusMessage = NSMenuItem()
    let layoutMenu = NSMenu(title: "Layout")
    var statusItem: NSStatusItem?
    var settingsWindow: NSWindow?
    var onboardingWindow: NSWindow?
    let settingsModel = SettingsModel()
    var lastExternalPID: pid_t?
    var lastWindowMessage: String?
    let preview = ZonePreview()
    lazy var stackBar = StackBar(readBadges: { [weak self] pids, completion in
        self?.windows.readDockBadges(for: pids, completion: completion)
    })
    var stackBarRequest: UUID?
    var tabMenuRequest: UUID?
    var showingDragPreview = false
    var menuIsOpen = false
    var sessionActive = true
    var screensAwake = true
    var sessionNeedsRecovery = false
    var sessionRecoveryDeadline = 0.0
    var stackBarRetries = 0
    var displayRecoveryRequest: Int?
    var lastDisplaySnapshot: [WindowDisplay] = []
    /// Bumped when a Dock hold ends, so its pending pointer check stops.
    var dockHoldGeneration = 0
    var menuContext: (token: UUID, pid: pid_t?)?
    lazy var windows = WindowController(stackChanged: { [weak self] in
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
    lazy var dividers = ZoneDividers(onMenu: { [weak self] display, divider, view, point in
        self?.showDividerMenu(display: display, divider: divider, view: view, at: point)
    }, onResize: { [weak self] display, id, fraction, completion in
        guard let self else { completion(nil); return }
        self.resizeLayout(display: display, divider: id, to: fraction, completion: completion)
    }, onDismiss: { [weak self] in
        self?.refreshStackBar()
    }, onGrab: { [weak self] in
        self?.drag.cancel()
    }, onSettled: { [weak self] in
        guard let self else { return }
        self.finishLayoutDrag()
        self.refreshStackBar()
    }, validate: { [weak self] seam, first, second, done in
        guard let self else { done(nil); return }
        self.validateResizeSeam(seam, first: first, second: second, completion: done)
    })
    lazy var drag = TitleBarDragMonitor(windows: windows, layout: { [weak self] in
        self?.displayLayouts ?? DisplayLayouts()
    }, preview: { [weak self] region in
        self?.updatePreview(region)
    }, edgeFinished: { [weak self] in
        guard let self else { return }
        self.finishLayoutDrag()
        self.refreshStackBar()
    }, edgeFeedback: { [weak self] start, current in
        self?.showNativeResizeFeedback(start: start, current: current)
    })
    lazy var pointerMove = PointerMoveMonitor(windows: windows, layout: { [weak self] in
        self?.displayLayouts ?? DisplayLayouts()
    }, preview: { [weak self] region in
        self?.updatePreview(region)
    }, onGrab: { [weak self] in
        self?.drag.cancel()
        self?.refreshAutomaticDividers()
    }, onEnd: { [weak self] in
        self?.refreshStackBar()
    })

    /// Green button maximizes (Settings → Snapping & Movement → Maximizing).
    lazy var titleBarClicks = TitleBarClickMonitor(windows: windows, layout: { [weak self] in
        self?.displayLayouts ?? DisplayLayouts()
    })

    lazy var pointerResize = PointerResizeMonitor(windows: windows, onEnd: { [weak self] in
        self?.refreshStackBar()
    })

    /// True when stacks in the background show their tabs too: always in Tab bar style, and in Pill
    /// style when "Also show tabs for stacks in the background" is on. Uses the exposure check.
    var showsBackgroundStacks: Bool {
        stackBar.style == .tabBar || AlwaysShowPillsPreference.enabled
    }

    /// Applies `StackStylePreference` everywhere: the window controller re-places stacked windows once
    /// for the new style, the overlay rebuilds its panels, and the exposure check starts or stops.
    func applyStackStyle() {
        let style = StackStylePreference.current
        windows.setStackStyle(style)
        guard stackBar.style != style else { return }
        stackBar.style = style
        applyPillVisibilityMode()
    }

    /// The pill's and the tab bar's style button. Same setting as Settings → Window Stacks → Stack style.
    func toggleStackStyle() {
        StackStylePreference.current = StackStylePreference.current == .pill ? .tabBar : .pill
        applyStackStyle()
    }

    func validateResizeSeam(_ seam: ZoneResizeSeam, first: [CGWindowID], second: [CGWindowID],
                            completion: @escaping @MainActor @Sendable ((CGWindowID, CGWindowID)?) -> Void) {
        windows.confirmResizeSeam(seam, first: first, second: second, completion: completion)
    }

    func receiveResizeSeams(_ seams: [ZoneResizeSeam]) {
        dividers.updateSeams(seams)
        refreshAutomaticDividers()
    }

    func showNativeResizeFeedback(start: CGPoint?, current: CGPoint?) {
        dividers.nativeResizeFeedback(start: start, current: current)
    }

    func refreshAutomaticDividers() {
        dividers.setAutomaticEnabled(layoutEditor == nil && sessionActive && screensAwake && !menuIsOpen && !showingDragPreview
                                     && !pointerMove.isMoving
                                     && AccessibilityPermission.isGranted)
    }

    func updatePreview(_ region: SnapRegion?) {
        // The pills and tab bars stay visible while a zone is chosen; the preview is drawn above them.
        let showing = region != nil
        if showing != showingDragPreview {
            showingDragPreview = showing
            // The divider grips still step aside while a zone is being chosen.
            refreshAutomaticDividers()
        }
        preview.update(region)
    }

    lazy var shortcuts = GlobalShortcuts { [weak self] action in
        self?.handle(action, fromMenu: false)
    }
    let sendToStackMenu = NSMenu(title: "Send to Stack")
    var stackSummaries: [StackSummary] = []

    static func main() {
        let application = NSApplication.shared
        let delegate = MultiswayApp()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = NSApplication.shared.setActivationPolicy(.accessory)
        #if DEBUG
        if let directory = DebugSnapshots.directory {
            DebugSnapshots.run(app: self, directory: directory)
            return
        }
        #endif
        EventAccess.logLaunch()
        pinUnassignedDisplaysOnce()
        MenuWatch.shared.start()
        rememberExternalApp(NSWorkspace.shared.frontmostApplication)
        windows.watchFrontmostApp(NSWorkspace.shared.frontmostApplication?.processIdentifier)
        LaunchAtLogin.claimForThisCopy()
        SoftwareUpdate.shared.start()
        StackAppearance.seedTabBarOpacity()
        windows.resumeGlidingAfterCrash()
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
        workspace.addObserver(self, selector: #selector(visibilityChanged(_:)),
                              name: NSWorkspace.didHideApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(visibilityChanged(_:)),
                              name: NSWorkspace.didUnhideApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(launched(_:)),
                              name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        // Lets a click on one of an app's windows decide over that app focusing another of its windows.
        ClickRecorder.start()
        NotificationCenter.default.addObserver(self, selector: #selector(screenParametersChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Started while the screen is locked (a login item after a restart, or a reinstall): no
        // notification says so, so read it once.
        if (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true,
           let locked = screenLock.apply("com.apple.screenIsLocked") {
            windows.setScreenLocked(locked)
        }
        // Locking the screen and the screen saver send no workspace notification; these do.
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked",
                     "com.apple.screensaver.didstart", "com.apple.screensaver.didstop"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(lockStateChanged(_:)),
                                                                name: Notification.Name(name), object: nil)
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(named: "MenuBarIcon")
            ?? NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "Multisway")
        icon?.isTemplate = true
        icon?.accessibilityDescription = "Multisway"
        item.button?.image = icon
        item.button?.imagePosition = .imageOnly
        item.button?.setAccessibilityLabel("Multisway")
        item.button?.toolTip = "Multisway"
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item
        applyMenuBarVisibility()
        applyAppearance(AppAppearance.current)

        menu.addItem(.separator())
        for action in [HotKeyAction.next, .previous, .stackPicker] {
            let item = addMenuItem(action.title, #selector(windowAction(_:)))
            item.tag = Int(action.id)
            item.image = Self.menuSymbol(action == .stackPicker ? "ms.stack.switch.fill" : "ms.stack.switch")
        }
        let pullOut = addMenuItem("Pull Out of Stack", #selector(windowAction(_:)))
        pullOut.tag = Int(HotKeyAction.restore.id)
        pullOut.image = Self.menuSymbol("rectangle.portrait.and.arrow.right")
        let sendItem = addMenuItem("Send to Stack", nil)
        sendItem.submenu = sendToStackMenu
        sendItem.image = Self.menuSymbol("square.stack.3d.down.right")
        let moveItem = addMenuItem("Move Window", nil)
        moveItem.submenu = buildMoveMenu()
        moveItem.image = Self.menuSymbol("arrow.up.and.down.and.arrow.left.and.right")
        windows.stacksSummary = { [weak self] summaries in self?.stackSummaries = summaries }
        windows.dividerSettled = { [weak self] previous, proposed, display, changed in
            guard let self else { return }
            self.acceptLinkedLayout(previous: previous, proposed: proposed, display: display, changed: changed)
            self.finishLayoutDrag()
        }
        windows.selectionsChanged = { [weak self] selections in self?.stackBar.applySelections(selections) }
        windows.focusChanged = { [weak self] pid in self?.stackBar.focusMoved(to: pid, window: true) }
        let numbers = windows
        stackBar.readAnchors = { done in numbers.tabAnchors(completion: done) }
        if Self.persistsStacks {
            let key = Self.stackKey
            windows.saveStackData = { data in MultiswayApp.stackDefaults.set(data, forKey: key) }
        }

        menu.addItem(.separator())
        let layoutItem = addMenuItem("Layout", nil)
        layoutItem.submenu = layoutMenu
        layoutItem.image = Self.menuSymbol("rectangle.split.3x1")
        let workspaceItem = addMenuItem("Workspaces", nil)
        workspaceItem.submenu = workspaceMenu
        workspaceItem.image = Self.menuSymbol("rectangle.stack.badge.person.crop")
        rebuildLayoutMenus()
        rebuildWorkspaceMenu()
        menu.addItem(.separator())
        statusMessage.target = self
        statusMessage.action = #selector(showPermissions)
        menu.addItem(statusMessage)
        if SoftwareUpdate.shared.isAvailable {
            let item = NSMenuItem(title: "Check for Updates…", action: #selector(SoftwareUpdate.checkForUpdates(_:)),
                                  keyEquivalent: "")
            item.target = SoftwareUpdate.shared
            menu.addItem(item)
            checkForUpdatesItem = item
        }
        addMenuItem("Settings…", #selector(showSettings), key: ",")
        addMenuItem("Quit Multisway", #selector(quit), key: "q")

        settings.onChange = { [weak self] in self?.registerShortcuts() }
        settings.onRecordingChange = { [weak self] recording in self?.shortcuts.setSuspended(recording) }
        registerShortcuts()
        drag.refreshPermission()
        windows.startDisplayObservation()
        displayChanged()
        stackBar.onToggleStyle = { [weak self] in self?.toggleStackStyle() }
        stackBar.onTabMenu = { [weak self] zone, id, view, point in
            self?.showTabMenu(for: id, in: zone, view: view, at: point)
        }
        stackBar.onCloseWindow = { [weak self] zone, id in self?.windows.closeStackWindow(id, in: zone) }
        // A tab dragged out of its stack: the same zone picker as a Shift drag, and Send to Stack's move.
        stackBar.lift.layout = { [weak self] in self?.displayLayouts ?? DisplayLayouts() }
        stackBar.lift.preview = { [weak self] region in self?.updatePreview(region) }
        stackBar.lift.drop = { [weak self] _, id, target in
            guard let self else { return }
            self.drag.cancel()
            self.pointerMove.cancel()
            self.windows.sendStackWindow(id, to: target, layout: self.displayLayouts, displays: WindowDisplay.connected)
        }
        // Dropped close to a line between zones: the window leaves its stack and every zone.
        stackBar.lift.release = { [weak self] _, id, point in
            guard let self else { return }
            self.drag.cancel()
            self.pointerMove.cancel()
            self.windows.releaseStackWindow(id, at: point, displays: WindowDisplay.connected)
        }
        applyPillVisibilityMode()
        hadPermission = AccessibilityPermission.isGranted
        PermissionGuideWindow.shared.onAllowed = { [weak self] in
            guard let self else { return }
            self.noticePermission()
            // Back to the window the way began in.
            if let window = self.onboardingWindow ?? self.settingsWindow { self.present(window) }
        }
        if !OnboardingPreference.completed {
            showOnboarding()
        } else if !AccessibilityPermission.isGranted {
            // Nothing works without it, and nothing else would say so: no pills, no drags, no green button.
            showPermissions()
        }
        #if DEBUG
        DebugSnapshots.scheduleCommands(app: self)
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        // First, because a click waits for these taps, and the rest can take a moment. A press that the monitors give back
        // has to reach the apps, so the taps go before them.
        FilterTap.removeAll()
        pointerMove.stop()
        pointerResize.stop()
        titleBarClicks.stop()
        if layoutSavePending { persistLayouts() }
        windows.saveStacksNow()
        windows.stopDisplayObservation()
        shortcuts.stop()
        drag.stop()
        windows.resumeGlidingNow()
        dividers.setAutomaticEnabled(false)
        dividers.hide()
        if startsOver { forgetEverything() }
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        refreshStackBar()
        drag.cancel()
        pointerMove.cancel()
        pointerResize.cancel()
        let context = (token: UUID(), pid: externalPID)
        menuContext = context
        windows.captureMenuTarget(context.token, pid: context.pid)
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        noticePermission()
        refreshStackBar()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        drag.refreshPermission()
        refreshPointerMove()
        // While macOS doesn't allow Multisway to arrange windows, the line says so and leads to the Permissions page.
        let access = WindowAccess.current
        statusMessage.title = access == .all ? lastWindowMessage ?? "" : PermissionText.current.menuTitle(access)
        statusMessage.isEnabled = access != .all
        statusMessage.isHidden = statusMessage.title.isEmpty
        if let checkForUpdatesItem {
            checkForUpdatesItem.isEnabled = SoftwareUpdate.shared.canCheckForUpdates
            checkForUpdatesItem.toolTip = SoftwareUpdate.shared.unavailableReason
        }
        rebuildSendToStackMenu()
        refreshShortcutHints()
    }

    var externalPID: pid_t? {
        let front = NSWorkspace.shared.frontmostApplication
        rememberExternalApp(front)
        return front?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? lastExternalPID : front?.processIdentifier
    }

    var layoutDisplay: String? {
        let displays = WindowDisplay.connected
        return displays.first(where: { $0.id == layoutDisplayID })?.id ?? displays.first?.id
    }

    var displayLayouts: DisplayLayouts {
        workspaces.layouts(in: layouts, adjusted: adjustedPresets)
    }

    var selectedLayout: WindowLayout {
        layoutDisplay.map { displayLayouts.layout(for: $0) } ?? layouts.unassigned
    }

    /// One entry point for hotkeys and menu items. The stack picker is UI; everything else is a window command.
    func handle(_ action: HotKeyAction, fromMenu: Bool) {
        // The keys that opened the picker may still be held, and then the number of a tab arrives as a zone's shortcut.
        if case .snapZone(let number) = action, stackBar.pick(tab: number) { return }
        if action == .stackPicker {
            showStackPicker(fromMenu: fromMenu)
        } else {
            perform(action.command, fromMenu: fromMenu)
        }
    }

    /// Whether a shortcut or a menu command can do its work. While macOS doesn't allow it, the window that says so
    /// comes up instead.
    func permitted() -> Bool {
        if AccessibilityPermission.isGranted { return true }
        if layoutEditor != nil {
            NSSound.beep()
        } else if let onboardingWindow {
            // Its next pages ask for the permission.
            NSSound.beep()
            present(onboardingWindow)
        } else {
            showPermissions()
        }
        return false
    }

    func showStackPicker(fromMenu: Bool) {
        guard permitted() else { return }
        let context = fromMenu ? menuContext : nil
        if fromMenu && context == nil { return }
        let pid = fromMenu ? context?.pid : NSWorkspace.shared.frontmostApplication?.processIdentifier
        drag.cancel()
        pointerMove.cancel()
        windows.pickerSnapshot(pid: pid, menuToken: context?.token, layout: displayLayouts,
                               displays: WindowDisplay.connected) { [weak self] snapshot in
            // Wait for AppKit to leave menu tracking before the pill takes the keyboard.
            MainLoop.openMenu { [weak self] in
                guard let self else { return }
                guard let snapshot else {
                    self.lastWindowMessage = "Choose Window in Stack works when a zone holds two or more windows."
                    NSSound.beep()
                    return
                }
                self.stackBar.pick(snapshot) { [weak self] zone, id in
                    self?.windows.selectStackWindow(id, in: zone)
                }
            }
        }
    }

    func perform(_ command: WindowCommand, fromMenu: Bool = false) {
        guard permitted() else { return }
        let context = fromMenu ? menuContext : nil
        if fromMenu && context == nil { return }
        let pid = fromMenu ? context?.pid : NSWorkspace.shared.frontmostApplication?.processIdentifier
        drag.cancel()
        pointerMove.cancel()
        windows.perform(command, pid: pid, menuToken: context?.token, layout: displayLayouts,
                        displays: WindowDisplay.connected)
    }

    func refreshStackBar(retryingFocus: Bool = false) {
        // A tab's menu is open on one of the panels; refresh once it closes.
        guard !stackBar.isShowingMenu else { return }
        refreshAutomaticDividers()
        stackBarRequest = nil
        guard !dividers.isDragging else { return }
        let settings = settingsWindow.flatMap { $0.isKeyWindow ? $0 : nil }
        // The tab bar is part of the layout (its windows sit below it), so the pill's on/off switch
        // does not hide it.
        guard layoutEditor == nil, sessionActive, screensAwake, !menuIsOpen,
              settings != nil || stackBar.style == .tabBar
                || UserDefaults.standard.object(forKey: "showAutomaticStackBar") as? Bool != false,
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
                        self?.windows.selectStackWindow(id, in: zone)
                    }
                }
                return
            }
            if self.showsBackgroundStacks {
                // Every stack that is on top in its zone gets a pill or a tab bar, focused or not.
                self.windows.visibleStacks(layout: self.displayLayouts, displays: WindowDisplay.connected,
                                           onScreenOnly: true) { [weak self] snapshots in
                    guard let self, self.stackBarRequest == request else { return }
                    self.shownStackZones = Set(snapshots.map(\.zone))
                    self.stackBar.update(snapshots) { [weak self] zone, id in
                        self?.windows.selectStackWindow(id, in: zone)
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
                    self?.windows.selectStackWindow(id, in: zone)
                }
            }
        }
    }

    /// With "show pills for stacks in the background" on, or in Tab bar style, every stack with a window on
    /// screen shows its tabs. Tabs aren't hidden when another window covers them: each panel sits just
    /// above its stack's selected window, so a window in front covers the tabs too. Nothing polls; the
    /// panels are re-ordered after activations, switches and clicks (`StackBar.orderSoon`).
    func applyPillVisibilityMode() {
        shownStackZones = []
        refreshStackBar()
    }

    /// After an app is activated its windows take a moment to come forward (longer when it launches from
    /// the Dock), so check which stacks are uncovered twice more shortly after, instead of waiting for
    /// the slow timer. A newer activation replaces these checks.
    func checkExposureSoon() {
        guard showsBackgroundStacks else { return }
        let token = UUID()
        exposureFollowUp = token
        for delay in [150, 450] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self] in
                guard let self, self.exposureFollowUp == token, self.sessionActive, self.screensAwake,
                      !self.dividers.isDragging else { return }
                self.windows.stacksOnScreen { [weak self] zones in
                    guard let self, self.showsBackgroundStacks, zones != self.shownStackZones else { return }
                    self.refreshStackBar()
                }
            }
        }
    }

    /// The stacks saved when Multisway last quit, or nil.
    func savedStacks() -> SavedStacks? {
        guard Self.persistsStacks, let data = Self.stackDefaults.data(forKey: Self.stackKey) else { return nil }
        return try? JSONDecoder().decode(SavedStacks.self, from: data)
    }

    /// Where the stacks are saved. The Debug runner can use another key (`-MultiswayDebugStackKey`), so
    /// a scripted relaunch test never touches the real saved stacks.
    static var stackKey: String {
        #if DEBUG
        if let key = UserDefaults.standard.string(forKey: "MultiswayDebugStackKey") { return key }
        #endif
        return SavedStacks.key
    }

    /// Where the stacks are saved: the app's own defaults, or, for the Debug runner with its own key, a
    /// throwaway domain (`com.multisway.app.debug-runner`), so test stacks never land in the user's settings.
    nonisolated(unsafe) static let stackDefaults: UserDefaults = {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "MultiswayDebugStackKey") != nil,
           let runner = UserDefaults(suiteName: "com.multisway.app.debug-runner") { return runner }
        #endif
        return UserDefaults.standard
    }()

    /// False for the Debug runner when it is told not to save anything (unless it has its own key).
    static var persistsStacks: Bool {
        #if DEBUG
        let defaults = UserDefaults.standard
        return defaults.string(forKey: "MultiswayDebugStackKey") != nil || !defaults.bool(forKey: "MultiswayDebugNoPersist")
        #else
        return true
        #endif
    }

    /// Connected displays in menu order, named as in the Layout menu.
    var displayChoices: [DisplayChoice] {
        WindowDisplay.connected.enumerated().map { index, display in
            DisplayChoice(id: display.id, name: "\(index + 1). \(WindowDisplay.name(of: display.id))")
        }
    }

    func rememberExternalApp(_ app: NSRunningApplication?) {
        if let pid = app?.processIdentifier, pid != ProcessInfo.processInfo.processIdentifier {
            lastExternalPID = pid
        }
    }
}
