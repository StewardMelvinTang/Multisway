import AppKit
import os
import SwiftUI

// Layout selection, persistence, the layout editor and linked zone resizing.
extension MultiswayApp {
    static let layoutLog = Logger(subsystem: "com.multisway.app", category: "Layouts")

    @objc func snapToZone(_ item: NSMenuItem) {
        perform(.snapSlot(item.tag), fromMenu: true)
    }

    @objc func chooseDisplay(_ item: NSMenuItem) {
        selectLayoutDisplay(item.representedObject as? String)
    }

    /// Chooses which display the Layout menu, Settings and the layout editor act on.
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
        chooseLayout(id)
    }

    func applyLayout() {
        dividers.hide()
        preview.clear()
        persistLayouts()
        persistWorkspaces()
        rebuildLayoutMenus()
        if AccessibilityPermission.isGranted { perform(.layout) }
    }

    /// After a divider drag (a desktop grip or a window's own edge): save the layouts, and re-place the
    /// windows of other displays that use the dragged layout.
    func finishLayoutDrag() {
        // Windows the drag couldn't resize (slow, out of rotation, waiting) are fitted to the new zones.
        windows.fitDragCatchUp()
        if layoutSavePending {
            persistLayouts()
            // Settings and the Layout menu show each layout with its split where it is now.
            rebuildLayoutMenus()
        }
        if layoutReflowPending {
            layoutReflowPending = false
            if AccessibilityPermission.isGranted { perform(.layout) }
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
        if let data = try? JSONEncoder().encode(adjustedPresets) {
            UserDefaults.standard.set(data, forKey: adjustedKey)
        }
    }

    /// Applies everything the layout editor changed: edited or new layouts, deletions, the layout
    /// chosen for `display`, and the per-zone shortcuts.
    func applyEditor(_ result: LayoutEditorResult, display: String) {
        let touched = Set(result.changed.map(\.id)).union(result.deleted)
        for id in result.deleted { layouts.remove(id) }
        for layout in result.changed where layout.isValid { layouts.update(layout, select: false) }
        // Live per-display adjustments of a preset are superseded by its new definition.
        for (id, adjusted) in adjustedPresets where touched.contains(adjusted.id) { adjustedPresets[id] = nil }
        if result.selected != selectedLayout.id { adjustedPresets[display] = nil }
        for (id, layout) in workspaces.assignments where result.deleted.contains(layout) {
            workspaces.assignments[id] = nil
        }
        if layouts.layouts.contains(where: { $0.id == result.selected }) {
            workspaces.assignments[display] = result.selected
        }
        settings.replaceZones(result.zoneShortcuts)
        applyLayout()
    }

    /// Assigns an existing layout to the display being edited (used by Settings and onboarding).
    func chooseLayout(_ id: String) {
        guard let display = layoutDisplay, layouts.layouts.contains(where: { $0.id == id }) else { return }
        guard id != selectedLayout.id || adjustedPresets[display] != nil else { return }
        adjustedPresets[display] = nil
        workspaces.assignments[display] = id
        applyLayout()
    }

    @objc func showLayoutEditor() {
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
        let templates = layouts.layouts.map { $0.id == adjustedPresets[id]?.id ? selectedLayout : $0 }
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
        // A divider dragged on the desktop changes the layout itself, as the zone editor would: a
        // built-in layout becomes customized (Reset to Default in the editor brings the original back).
        // It is saved when the drag ends (`finishLayoutDrag`) and survives a relaunch.
        layouts.update(changed, select: false)
        adjustedPresets[display] = nil
        layoutSavePending = true
        // Another display using the same layout has new zones too; its windows follow when the drag ends.
        let current = displayLayouts
        if WindowDisplay.connected.contains(where: { $0.id != display && current.layout(for: $0.id).id == changed.id }) {
            layoutReflowPending = true
        }
        // The tab bars and pills follow the zones during the drag; the refresh when it ends (blocked while a
        // divider is dragged) reads the stacks again.
        stackBar.follow(displayLayouts, displays: WindowDisplay.connected)
        refreshStackBar()
        if dividers.isVisible { dividers.show(proposed, displays: WindowDisplay.connected) }
    }
}

// Split a window out of its stack, and merge back (right-click on a tab). The split is a real layout
// change, as a divider drag is: the window's zone keeps its key for the left or upper half, the new
// half gets a new key, the layout is saved at once, and zone shortcuts move with their zones.
extension MultiswayApp {
    /// The right-click menu of a tab: Split Right, Split Below, Merge with … Zone.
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
            if let direction = availability.merge {
                menu.addItem(.separator())
                let item = NSMenuItem(title: "Merge with \(direction) Zone", action: #selector(self.tabMenuMerge(_:)),
                                      keyEquivalent: "")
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
            let edit = NSMenuItem(title: "Edit Zones…", action: #selector(self.editZonesFromMenu(_:)), keyEquivalent: "")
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

    /// Edit Zones… in a tab's or a divider's menu: the layout editor for that display's layout, as the
    /// menu bar's Edit Layouts… opens it.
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
            commitLayoutChange(from: current, to: split, display: zone.display)
            windows.splitOut(id, from: zone, into: ZoneID(display: zone.display, key: newKey), layout: displayLayouts,
                             displays: WindowDisplay.connected)
        }
    }

    /// Merges the zone with the other half of its split (Merge on a tab): the same as combining the
    /// zones of the divider between them.
    func mergeZone(_ zone: ZoneID) {
        guard zone.keys.count == 1, let key = zone.keys.first,
              let divider = displayLayouts.layout(for: zone.display).root.pairSplit(of: key) else {
            Self.layoutLog.notice("Merge: \(zone.keys.joined(separator: "+"), privacy: .public) has no other half to merge with")
            return
        }
        combineZones(display: zone.display, divider: divider)
    }

    /// Combines every zone on both sides of a divider into one (right-click on its grip, or Merge on a
    /// tab). The layout changes like a divider drag (a built-in layout becomes customized), zone shortcuts
    /// move with their zones, and the windows of all those zones become one stack in the remaining zone.
    func combineZones(display: String, divider: String) {
        let current = displayLayouts.layout(for: display)
        let busy = [dividers.isDragging ? "a divider is being dragged" : nil,
                    pointerMove.isMoving ? "a window is being moved from anywhere" : nil,
                    pointerResize.isResizing ? "a window is being resized from anywhere" : nil].compactMap { $0 }
        guard busy.isEmpty, let combined = current.combining(divider: divider) else {
            Self.layoutLog.notice("Merge: divider \(divider.prefix(8), privacy: .public) not combined: \(busy.isEmpty ? "no such divider in this display's layout" : busy.joined(separator: ", "), privacy: .public)")
            return
        }
        commitLayoutChange(from: current, to: combined.layout, display: display)
        guard AccessibilityPermission.isGranted else { return }
        windows.combineZones([combined.kept] + combined.removed, on: display, layout: displayLayouts,
                             displays: WindowDisplay.connected)
    }

    /// The right-click menu of a divider's grip: Combine Zones (or Combine 3 Zones when one side holds two).
    func showDividerMenu(display: String, divider: String, view: NSView, at point: NSPoint) {
        guard let combined = displayLayouts.layout(for: display).combining(divider: divider) else { return }
        let count = combined.removed.count + 1
        let menu = NSMenu()
        menu.autoenablesItems = false
        let item = NSMenuItem(title: count == 2 ? "Combine Zones" : "Combine \(count) Zones",
                              action: #selector(dividerMenuCombine(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = [display, divider]
        item.image = Self.menuSymbol("rectangle")
        let busy = dividers.isDragging || pointerMove.isMoving || pointerResize.isResizing
        item.isEnabled = !busy
        item.toolTip = busy ? "Finish moving or resizing first." :
            "Merges the zones on both sides of this divider into one; their windows share one stack."
        menu.addItem(item)
        menu.addItem(.separator())
        let edit = NSMenuItem(title: "Edit Zones…", action: #selector(editZonesFromMenu(_:)), keyEquivalent: "")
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

    /// Writes a layout changed from the tabs into the library (a built-in layout becomes customized),
    /// moves the zone shortcuts along with their zones, and saves.
    private func commitLayoutChange(from old: WindowLayout, to new: WindowLayout, display: String) {
        dividers.hide()
        preview.clear()
        layouts.update(new, select: false)
        adjustedPresets[display] = nil
        let shortcuts = WindowLayout.renumberedShortcuts(settings.zones, from: old, to: new)
        #if DEBUG
        if DebugSnapshots.persistenceDisabled {
            // A scripted test reports the shortcut move instead of saving it.
            print("SHORTCUTS \(shortcuts.keys.sorted()) from \(settings.zones.keys.sorted())"); fflush(stdout)
            persistLayouts()
            rebuildLayoutMenus()
            return
        }
        #endif
        settings.replaceZones(shortcuts)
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
