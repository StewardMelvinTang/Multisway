import AppKit
import SwiftUI

// Layout selection, persistence, the layout editor and linked zone resizing.
extension MultiswayApp {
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
        if layoutSavePending { persistLayouts() }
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
        guard displayLayouts == previous else { return }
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
        refreshStackBar()
        if dividers.isVisible { dividers.show(proposed, displays: WindowDisplay.connected) }
    }
}
