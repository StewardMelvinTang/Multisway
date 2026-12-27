import AppKit
import SwiftUI

// Workspace profiles: persistence, menu, apply, save, rename and delete.
extension MultiswayApp {
    func persistWorkspaces() {
        #if DEBUG
        if DebugSnapshots.persistenceDisabled { return }
        #endif
        if let data = try? JSONEncoder().encode(workspaces) {
            UserDefaults.standard.set(data, forKey: workspaceKey)
        }
    }

    func rebuildWorkspaceMenu() {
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
        let save = action("Save Current Workspace…", #selector(saveWorkspace))
        save.image = Self.menuSymbol("square.and.arrow.down.on.square")
        workspaceMenu.addItem(save)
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

    func profileID(_ item: NSMenuItem) -> UUID? {
        (item.representedObject as? String).flatMap(UUID.init(uuidString:))
    }

    @objc func applyWorkspace(_ item: NSMenuItem) {
        guard let id = profileID(item), let profile = workspaces.profiles.first(where: { $0.id == id }) else { return }
        adjustedPresets.removeAll()
        workspaces.assignments = profile.assignments
        applyLayout()
    }

    @objc func saveWorkspace() {
        let assignments = workspaces.capturedAssignments(for: WindowDisplay.connected, fallback: WorkspaceLibrary.unassignedID)
        promptForWorkspaceName(existing: nil) { [weak self] name in
            guard let self else { return }
            self.workspaces.profiles.append(WorkspaceProfile(name: name, assignments: assignments))
            self.persistWorkspaces()
            self.rebuildWorkspaceMenu()
        }
    }

    @objc func renameWorkspace(_ item: NSMenuItem) {
        guard let id = profileID(item), let profile = workspaces.profiles.first(where: { $0.id == id }) else { return }
        promptForWorkspaceName(existing: profile) { [weak self] name in
            guard let self, let index = self.workspaces.profiles.firstIndex(where: { $0.id == id }) else { return }
            self.workspaces.profiles[index].name = name
            self.persistWorkspaces()
            self.rebuildWorkspaceMenu()
        }
    }

    @objc func deleteWorkspace(_ item: NSMenuItem) {
        guard let id = profileID(item), let profile = workspaces.profiles.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Delete “\(profile.name)”?"
        alert.informativeText = "The layouts and their current assignments will remain available."
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        MainLoop.openAlert { [weak self] in
            NSApplication.shared.activate()
            guard alert.runModal() == .alertSecondButtonReturn, let self else { return }
            self.workspaces.profiles.removeAll { $0.id == id }
            self.persistWorkspaces()
            self.rebuildWorkspaceMenu()
        }
    }

    func promptForWorkspaceName(existing: WorkspaceProfile?, save: @escaping @MainActor @Sendable (String) -> Void) {
        MainLoop.openAlert { [weak self] in self?.askForWorkspaceName(existing: existing, save: save) }
    }

    private func askForWorkspaceName(existing: WorkspaceProfile?, save: (String) -> Void) {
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

    /// Displays without a layout of their own now use Equal Halves. Once, on the first launch of a build that does,
    /// each connected display that relied on the old fallback (the library's selected layout) is pinned to the layout
    /// it shows, so nothing visible changes. Displays connected later and never seen get Equal Halves.
    func pinUnassignedDisplaysOnce() {
        let flag = "unassignedDisplaysPinned"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }
        #if DEBUG
        // A scripted Debug run saves nothing (`DebugSnapshots.scheduleCommands`, which runs later).
        let arguments = LaunchArguments.current
        if arguments.bool(forKey: "MultiswayDebugNoPersist") || arguments.string(forKey: "MultiswayDebugStackKey") != nil { return }
        #endif
        if workspaces.pinUnassigned(WindowDisplay.connected.map(\.id), shown: layouts.selected.id) { persistWorkspaces() }
        UserDefaults.standard.set(true, forKey: flag)
    }
}
