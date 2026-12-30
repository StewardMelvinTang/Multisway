import AppKit
import os
import SwiftUI

// Layout selection, persistence, the layout editor and linked zone resizing.
extension MultiswayApp {
    static let layoutLog = Logger(subsystem: "com.multisway.app", category: "Layouts")

    /// The display in use, for Settings when it opens. An app that takes longer than a moment to say where its window is isn't waited for.
    func displayInUse() -> String? {
        let displays = WindowDisplay.connected
        guard displays.count > 1 else { return displays.first?.id }
        let window = windows.captureMenuTarget(UUID(), pid: externalPID, displays: displays) { _ in }
        return MenuDisplay.inUse(window: window?.display, pointer: pointerDisplay, among: displays.map(\.id))
    }

    private var pointerDisplay: String? {
        WindowDisplay.connected.first { $0.bounds.contains(WindowDisplay.pointer) }?.id
    }

    /// The menu opens, or an app that took a while has said by now where its window is. Settings and the layout editor stay as they are.
    func updateLayoutMenuDisplay() {
        let before = layoutMenuDisplay
        menuDisplay.open(window: menuWindow?.display, pointer: pointerDisplay, among: WindowDisplay.connected.map(\.id),
                         at: ProcessInfo.processInfo.systemUptime)
        if layoutMenuDisplay != before { rebuildLayoutMenus() }
    }

    /// A display picked in the Layout menu.
    @objc func chooseDisplay(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        menuDisplay.pick(id, at: ProcessInfo.processInfo.systemUptime)
        rebuildLayoutMenus()
    }

    /// Chooses which display Settings and the layout editor act on.
    func selectLayoutDisplay(_ id: String?) {
        layoutDisplayID = id
        rebuildLayoutMenus()
        if layoutEditor != nil {
            // The editor is drawn over one display. Reopen it over the newly chosen one.
            layoutEditor?.close()
            DispatchQueue.main.async { [weak self] in self?.showLayoutEditor() }
        }
    }

    @objc func changeLayout(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        chooseLayout(id, on: layoutMenuDisplay)
    }

    func applyLayout() {
        dividers.hide()
        preview.clear()
        persistLayouts()
        persistWorkspaces()
        rebuildLayoutMenus()
        if AccessibilityPermission.isGranted { perform(.layout) }
    }

    /// After a divider drag (a desktop grip or a window's own edge): save the layouts.
    func finishLayoutDrag() {
        // Windows the drag couldn't resize (slow, out of rotation, waiting) are fitted to the new zones.
        windows.fitDragCatchUp()
        if layoutSavePending {
            persistLayouts()
            rebuildLayoutMenus()
        }
    }

    func persistLayouts() {
        #if DEBUG
        if DebugSnapshots.persistenceDisabled { layoutSavePending = false; return }
        #endif
        if let data = try? JSONEncoder().encode(layouts) {
            UserDefaults.standard.set(data, forKey: layoutKey)
            layoutSavePending = false
        }
        if let data = try? JSONEncoder().encode(adjustedLayouts) {
            UserDefaults.standard.set(data, forKey: adjustedKey)
        }
    }

    /// Applies everything the layout editor changed: edited or new layouts, deletions, the layout
    /// chosen for `display`, and the per-zone shortcuts.
    func applyEditor(_ result: LayoutEditorResult, display: String) {
        var changed = result.changed
        // A change made on the desktop before is in what the editor showed, so Save keeps it too.
        if result.selected == layout(on: display).id, adjustedLayouts[display] != nil, !changed.contains(where: { $0.id == result.selected }) {
            changed.append(layout(on: display))
        }
        let touched = Set(changed.map(\.id)).union(result.deleted)
        for id in result.deleted { layouts.remove(id) }
        for layout in changed where layout.isValid { layouts.update(layout, select: false) }
        // What the editor saved counts on every display.
        for (id, adjusted) in adjustedLayouts where touched.contains(adjusted.id) { adjustedLayouts[id] = nil }
        if result.selected != layout(on: display).id { adjustedLayouts[display] = nil }
        for (id, layout) in workspaces.assignments where result.deleted.contains(layout) {
            workspaces.assignments[id] = nil
        }
        if layouts.layouts.contains(where: { $0.id == result.selected }) {
            workspaces.assignments[display] = result.selected
        }
        settings.replaceZones(result.zoneShortcuts)
        applyLayout()
    }

    /// Gives a display (the one Settings shows, unless another is named) a layout as it was saved, also its own one again after a
    /// change on the desktop.
    func chooseLayout(_ id: String, on display: String? = nil) {
        guard let display = display ?? layoutDisplay, layouts.layouts.contains(where: { $0.id == id }) else { return }
        guard id != layout(on: display).id || adjustedLayouts[display] != nil else { return }
        adjustedLayouts[display] = nil
        workspaces.assignments[display] = id
        applyLayout()
    }

    /// Save as New Layout… in the menu: keeps the layout as it was changed on the desktop, under a name of its own.
    @objc func saveAsNewLayout() {
        guard let display = layoutMenuDisplay else { return }
        askForName("Save as New Layout", explanation: "Keeps the zones as they are on this display now.", placeholder: "Layout Name",
                   isFree: { [weak self] in self?.layouts.nameAvailable($0) == true }) { [weak self] name in
            guard let self else { return }
            let layout = WindowLayout(id: UUID().uuidString, name: name, root: self.displayLayouts.layout(for: display).root)
            self.layouts.update(layout, select: false)
            self.adjustedLayouts[display] = nil
            self.workspaces.assignments[display] = layout.id
            self.applyLayout()
        }
    }

    /// Edit Layout… in the menu bar: for the display the menu is about. An editor that is open comes to the front as it is.
    @objc func editMenuLayout() {
        if layoutEditor == nil { selectLayoutDisplay(layoutMenuDisplay) }
        showLayoutEditor()
    }

    func showLayoutEditor() {
        if let layoutEditor {
            layoutEditor.makeKeyAndOrderFront(nil)
            return
        }
        // It would take no clicks while an alert is open, and the features that stand still for it would do so in vain.
        if let alert = NSApplication.shared.modalWindow {
            NSSound.beep()
            alert.orderFrontRegardless()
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
        pointerResize.cancel()
        let templates = layouts.layouts.map { $0.id == adjustedLayouts[id]?.id ? selectedLayout : $0 }
        let usable = WindowDisplay.appKitFrame(display.usableBounds)
        let canvas = CGRect(x: usable.minX - screen.frame.minX, y: screen.frame.maxY - usable.maxY,
                            width: usable.width, height: usable.height)
        let editor = LayoutEditor(layouts: templates, initial: selectedLayout, canvasFrame: canvas,
                                  shortcuts: settings, displays: displayChoices, display: id,
                                  switchDisplay: { [weak self] display in self?.selectLayoutDisplay(display) },
                                  save: { [weak self] result in
            guard let self else { return }
            self.settings.isRecording = false
            self.layoutEditor?.close()
            self.applyEditor(result, display: id)
        }, cancel: { [weak self] in
            self?.settings.isRecording = false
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

    /// One step of a divider drag. `completion` receives the divider's fraction now in effect, which
    /// stops short of `fraction` when a window would not go further.
    func resizeLayout(display: String, divider: String, to fraction: Double,
                      completion: @escaping @MainActor @Sendable (Double?) -> Void) {
        let previous = displayLayouts
        windows.resizeDivider(display: display, divider: divider, to: fraction, from: previous,
                              displays: WindowDisplay.connected) { [weak self] outcome in
            if let layouts = outcome.layouts, let changed = outcome.changed {
                self?.acceptLinkedLayout(previous: previous, proposed: layouts, display: display, changed: changed)
            }
            completion(outcome.fraction)
        }
    }

    func acceptLinkedLayout(previous: DisplayLayouts, proposed: DisplayLayouts, display: String,
                                    changed: WindowLayout) {
        guard displayLayouts.layout(for: display) == previous.layout(for: display) else {
            Self.layoutLog.notice("A step of a divider drag wasn't taken: the display has another layout by now")
            return
        }
        adjustedLayouts[display] = changed
        // Saved when the drag ends (`finishLayoutDrag`).
        layoutSavePending = true
        // The tab bars and pills follow the zones during the drag; the refresh when it ends (blocked while a
        // divider is dragged) reads the stacks again.
        stackBar.follow(displayLayouts, displays: WindowDisplay.connected)
        refreshStackBar()
        if dividers.isVisible { dividers.show(proposed, displays: WindowDisplay.connected) }
    }
}

// Split a window out of its stack, and merge back (right-click on a tab). Like a divider drag, this changes the
// layout of that display (`adjustedLayouts`): the window's zone keeps its key for the left or upper half, and the
// new half gets a new key.
extension MultiswayApp {
    /// The right-click menu of a tab: Split Right, Split Below, Merge Zones.
    func showTabMenu(for id: WindowID, in zone: ZoneID, view: NSView, at point: NSPoint) {
        // Asked for twice before the first answer came: only the last one opens.
        let request = UUID()
        tabMenuRequest = request
        windows.splitAvailability(id, in: zone, layout: displayLayouts, displays: WindowDisplay.connected) {
            [weak self, weak view] availability in
            guard let self, let view, view.window?.isVisible == true, self.tabMenuRequest == request else { return }
            let menu = NSMenu()
            menu.autoenablesItems = false
            for side in ZoneSplitSide.allCases {
                let item = NSMenuItem(title: side.title, action: #selector(self.tabMenuSplit(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = TabMenuChoice(id: id, zone: zone, side: side)
                item.image = Self.menuSymbol(side == .right ? "rectangle.split.2x1" : "rectangle.split.1x2")
                item.isEnabled = availability.problems[side] == nil
                item.toolTip = availability.problems[side]
                menu.addItem(item)
            }
            if availability.canMerge {
                menu.addItem(.separator())
                let item = NSMenuItem(title: "Merge Zones", action: #selector(self.tabMenuMerge(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = TabMenuChoice(id: id, zone: zone, side: nil)
                item.image = Self.menuSymbol("rectangle")
                menu.addItem(item)
            }
            menu.addItem(.separator())
            let close = NSMenuItem(title: "Close Window", action: #selector(self.tabMenuClose(_:)), keyEquivalent: "")
            close.target = self
            close.representedObject = TabMenuChoice(id: id, zone: zone, side: nil)
            close.image = Self.menuSymbol("xmark")
            menu.addItem(close)
            menu.addItem(.separator())
            let edit = NSMenuItem(title: "Edit Layout…", action: #selector(self.editZonesFromMenu(_:)), keyEquivalent: "")
            edit.target = self
            edit.representedObject = zone.display
            edit.image = Self.menuSymbol("rectangle.split.3x1")
            menu.addItem(edit)
            // Say why a split isn't offered, and which window may keep a larger size than its half, once each.
            var reasons: [String] = []
            for side in ZoneSplitSide.allCases {
                for reason in [availability.problems[side], availability.notes[side]].compactMap({ $0 })
                where !reasons.contains(reason) { reasons.append(reason) }
            }
            for reason in reasons {
                menu.addItem(.separator())
                let item = NSMenuItem(title: reason, action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            }
            #if DEBUG
            if MenuProbe.enabled { menu.delegate = MenuProbe.shared }
            #endif
            // The menu tracks modally; the stack bar and the divider grips hold still until it closes. Not from this
            // block: it is on the main queue, which would stand still too.
            MainLoop.openMenu { [weak self, weak view] in
                guard let self, let view, view.window?.isVisible == true, self.tabMenuRequest == request else { return }
                self.dividers.setTabMenuShowing(true)
                self.stackBar.presentMenu(menu, at: point, in: view)
                self.dividers.setTabMenuShowing(false)
                self.refreshStackBar()
            }
        }
    }

    /// Edit Layout… in a tab's or a divider's menu: the layout editor for that display's layout, as the
    /// menu bar's opens it.
    @objc func editZonesFromMenu(_ item: NSMenuItem) {
        guard let display = item.representedObject as? String else { return }
        // Let the menu finish closing before the editor takes the screen.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.layoutDisplayID != display { self.selectLayoutDisplay(display) }
            self.showLayoutEditor()
        }
    }

    @objc func tabMenuSplit(_ item: NSMenuItem) {
        guard let choice = item.representedObject as? TabMenuChoice, let side = choice.side else { return }
        splitStackWindow(choice.id, in: choice.zone, side: side)
    }

    @objc func tabMenuMerge(_ item: NSMenuItem) {
        guard let choice = item.representedObject as? TabMenuChoice else { return }
        mergeZone(choice.zone)
    }

    /// Halves the window's zone and moves the window into the new right or lower half.
    func splitStackWindow(_ id: WindowID, in zone: ZoneID, side: ZoneSplitSide) {
        guard zone.keys.count == 1, let key = zone.keys.first,
              let display = WindowDisplay.connected.first(where: { $0.id == zone.display }) else { return }
        let current = displayLayouts.layout(for: zone.display)
        let newKey = UUID().uuidString
        switch current.splitting(key, side: side, newKey: newKey, splitID: UUID().uuidString, in: display.usableBounds) {
        case .failure(let problem):
            lastWindowMessage = problem.reason
            NSSound.beep()
        case .success(let split):
            commitLayoutChange(to: split, display: zone.display)
            windows.splitOut(id, from: zone, into: ZoneID(display: zone.display, key: newKey), layout: displayLayouts,
                             displays: WindowDisplay.connected)
        }
    }

    /// Merges the zone with the other half of its split (Merge Zones on a tab): the same as on the divider
    /// between them.
    func mergeZone(_ zone: ZoneID) {
        guard zone.keys.count == 1, let key = zone.keys.first,
              let divider = displayLayouts.layout(for: zone.display).root.pairSplit(of: key) else {
            Self.layoutLog.notice("Merge: \(zone.keys.joined(separator: "+"), privacy: .public) has no other half to merge with")
            return
        }
        combineZones(display: zone.display, divider: divider)
    }

    /// Combines every zone on both sides of a divider into one (Merge Zones on its grip or on a
    /// tab). The windows of all those zones become one stack in the remaining zone.
    func combineZones(display: String, divider: String) {
        let current = displayLayouts.layout(for: display)
        let busy = [dividers.isDragging ? "a divider is being dragged" : nil,
                    pointerMove.isMoving ? "a window is being moved from anywhere" : nil,
                    pointerResize.isResizing ? "a window is being resized from anywhere" : nil].compactMap { $0 }
        guard busy.isEmpty, let combined = current.combining(divider: divider) else {
            Self.layoutLog.notice("Merge: divider \(divider.prefix(8), privacy: .public) not combined: \(busy.isEmpty ? "no such divider in this display's layout" : busy.joined(separator: ", "), privacy: .public)")
            return
        }
        commitLayoutChange(to: combined.layout, display: display)
        guard AccessibilityPermission.isGranted else { return }
        windows.combineZones([combined.kept] + combined.removed, on: display, layout: displayLayouts,
                             displays: WindowDisplay.connected)
    }

    /// The right-click menu of a divider's grip: Merge Zones.
    func showDividerMenu(display: String, divider: String, view: NSView, at point: NSPoint) {
        guard displayLayouts.layout(for: display).combining(divider: divider) != nil else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let item = NSMenuItem(title: "Merge Zones", action: #selector(dividerMenuCombine(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = [display, divider]
        item.image = Self.menuSymbol("rectangle")
        let busy = dividers.isDragging || pointerMove.isMoving || pointerResize.isResizing
        item.isEnabled = !busy
        item.toolTip = busy ? "Finish moving or resizing first." :
            "The zones on both sides become one, and their windows one stack."
        menu.addItem(item)
        menu.addItem(.separator())
        let edit = NSMenuItem(title: "Edit Layout…", action: #selector(editZonesFromMenu(_:)), keyEquivalent: "")
        edit.target = self
        edit.representedObject = display
        edit.image = Self.menuSymbol("rectangle.split.3x1")
        menu.addItem(edit)
        #if DEBUG
        if MenuProbe.enabled { menu.delegate = MenuProbe.shared }
        #endif
        menu.popUp(positioning: nil, at: point, in: view)
    }

    /// The tab menu's Close Window: the same action as the × on the tab.
    @objc func tabMenuClose(_ item: NSMenuItem) {
        guard let choice = item.representedObject as? TabMenuChoice else { return }
        windows.closeStackWindow(choice.id, in: choice.zone)
    }

    @objc func dividerMenuCombine(_ item: NSMenuItem) {
        guard let parts = item.representedObject as? [String], parts.count == 2 else { return }
        combineZones(display: parts[0], divider: parts[1])
    }

    private func commitLayoutChange(to new: WindowLayout, display: String) {
        dividers.hide()
        preview.clear()
        adjustedLayouts[display] = new
        persistLayouts()
        rebuildLayoutMenus()
    }
}

/// What a tab menu item acts on.
final class TabMenuChoice: NSObject {
    let id: WindowID
    let zone: ZoneID
    let side: ZoneSplitSide?

    init(id: WindowID, zone: ZoneID, side: ZoneSplitSide?) {
        self.id = id
        self.zone = zone
        self.side = side
    }
}

#if DEBUG
/// For the Debug command runner: prints when a menu item is highlighted, to time the menu's response.
@MainActor
final class MenuProbe: NSObject, NSMenuDelegate {
    static let shared = MenuProbe()
    static var enabled = false

    /// The title of the item lit last, for a scripted click that looks for one (`rightclick:…;click…`).
    nonisolated static let lit = OSAllocatedUnfairLock(initialState: "")

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        Self.lit.withLock { $0 = item?.title ?? "" }
        print(String(format: "HIGHLIGHT %.4f %@", ProcessInfo.processInfo.systemUptime, item?.title ?? "none")); fflush(stdout)
    }
}
#endif
