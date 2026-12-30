import AppKit
import Carbon
import SwiftUI

// The menu bar menu, its Layout menu and the symbols of menu items.
extension MultiswayApp {
    /// Template image for a menu item: a custom glyph from Assets.xcassets (`ms.*`) or an SF Symbol.
    static func menuSymbol(_ name: String) -> NSImage? {
        let image = name.hasPrefix("ms.")
            ? NSImage(named: name)
            : NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }

    /// The menu from top to bottom. Built anew each time it opens, because it begins with the window in use.
    func rebuildMenu() {
        menu.removeAllItems()
        let displays = WindowDisplay.connected
        let display = displays.first { $0.id == menuWindow?.display } ?? displays.first

        // Grey without a window, so the menu keeps its shape and still shows the shortcuts.
        menu.addItem(.sectionHeader(title: "Snap This Window"))
        var commands = display.map { zoneItems(on: $0.id, withShortcuts: true) } ?? []
        commands.append(commandItem(.maximize, image: LayoutThumbnail.image(of: WindowLayout.fullScreen.zones[0])))
        let others = displays.filter { $0.id != display?.id }
        if !others.isEmpty {
            let zones = NSMenu()
            zones.appearance = menu.appearance
            for other in others {
                zones.addItem(.sectionHeader(title: WindowDisplay.name(of: other.id)))
                for item in zoneItems(on: other.id, withShortcuts: false) {
                    item.keepImage()
                    zones.addItem(item)
                }
            }
            commands.append(menuItem("Other Display", image: LayoutThumbnail.image(ofSymbol: "display"), submenu: zones))
        }
        for item in commands {
            item.keepImage()
            item.isEnabled = menuWindow != nil
            menu.addItem(item)
        }

        if menuWindow?.isStacked == true {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: "Stack"))
            menu.addItem(commandItem(.next, image: Self.menuSymbol("ms.stack.switch")))
            menu.addItem(commandItem(.previous, image: Self.menuSymbol("ms.stack.switch")))
            menu.addItem(commandItem(.restore, image: Self.menuSymbol("rectangle.portrait.and.arrow.right")))
        }

        menu.addItem(.separator())
        menu.addItem(menuItem("Layout", image: Self.menuSymbol("rectangle.split.3x1"), submenu: layoutMenu))
        menu.addItem(menuItem("Workspaces", image: Self.menuSymbol("rectangle.stack.badge.person.crop"), submenu: workspaceMenu))
        menu.addItem(.separator())
        // While macOS doesn't allow Multisway to arrange windows, a line says so and leads to the Permissions page.
        // Otherwise it says why the last command did nothing.
        let access = WindowAccess.current
        if let message = access == .all ? lastWindowMessage : PermissionText.current.menuTitle(access) {
            let line = menuItem(message, #selector(showPermissions))
            line.isEnabled = access != .all
            menu.addItem(line)
        }
        if SoftwareUpdate.shared.hasFoundUpdate {
            let update = menuItem("Update Available…", #selector(SoftwareUpdate.checkForUpdates(_:)))
            update.target = SoftwareUpdate.shared
            update.isEnabled = SoftwareUpdate.shared.canCheckForUpdates
            menu.addItem(update)
        }
        let settings = menuItem("Settings…", #selector(showSettings)), quit = menuItem("Quit Multisway", #selector(quit))
        settings.keyEquivalent = ","
        quit.keyEquivalent = "q"
        menu.addItem(settings)
        menu.addItem(quit)
    }

    private func menuItem(_ title: String, _ action: Selector? = nil, image: NSImage? = nil, submenu: NSMenu? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = image
        item.submenu = submenu
        return item
    }

    private func commandItem(_ action: HotKeyAction, image: NSImage?) -> NSMenuItem {
        let item = menuItem(action.title, #selector(windowAction(_:)), image: image)
        item.tag = Int(action.id)
        show(settings.working(action), beside: item)
        return item
    }

    /// The zones of a display's layout by name, each with a picture of where it is. A shortcut means the zone on the
    /// display the window is on, so the zones of other displays have none.
    private func zoneItems(on display: String, withShortcuts: Bool) -> [NSMenuItem] {
        let layout = displayLayouts.layout(for: display)
        return layout.zones.enumerated().map { index, zone in
            let item = menuItem(zone.title, #selector(snapToZone(_:)), image: LayoutThumbnail.image(of: zone))
            item.representedObject = ZoneID(display: display, key: zone.id)
            if withShortcuts { show(settings.working(.snapZone(index + 1)), beside: item) }
            return item
        }
    }

    @objc func windowAction(_ item: NSMenuItem) {
        guard let action = HotKeyAction(id: UInt32(item.tag)) else { return }
        handle(action, fromMenu: true)
    }

    @objc func snapToZone(_ item: NSMenuItem) {
        guard let zone = item.representedObject as? ZoneID else { return }
        perform(.sendTo(zone), fromMenu: true)
    }

    /// Shows a global shortcut beside its item (only for printable keys, which menus can display).
    private func show(_ combo: KeyCombo?, beside item: NSMenuItem) {
        guard let combo else { return }
        // Arrows, Return and Delete have their own key-equivalent characters.
        let special: [UInt32: String] = [
            UInt32(kVK_LeftArrow): String(UnicodeScalar(NSLeftArrowFunctionKey)!),
            UInt32(kVK_RightArrow): String(UnicodeScalar(NSRightArrowFunctionKey)!),
            UInt32(kVK_UpArrow): String(UnicodeScalar(NSUpArrowFunctionKey)!),
            UInt32(kVK_DownArrow): String(UnicodeScalar(NSDownArrowFunctionKey)!),
            UInt32(kVK_Return): "\r", UInt32(kVK_Delete): "\u{8}",
        ]
        let key: String
        if let named = special[combo.keyCode] {
            key = named
        } else if let last = combo.displayString.last.map(String.init), last.count == 1,
                  last.unicodeScalars.allSatisfy({ $0.isASCII && $0.properties.isAlphabetic || CharacterSet.decimalDigits.contains($0) }) {
            key = last.lowercased()
        } else {
            return
        }
        var mask: NSEvent.ModifierFlags = []
        if combo.modifiers & UInt32(Carbon.controlKey) != 0 { mask.insert(.control) }
        if combo.modifiers & UInt32(Carbon.optionKey) != 0 { mask.insert(.option) }
        if combo.modifiers & UInt32(Carbon.shiftKey) != 0 { mask.insert(.shift) }
        if combo.modifiers & UInt32(Carbon.cmdKey) != 0 { mask.insert(.command) }
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = mask
        // It is this key on every keyboard. By itself AppKit shows another one where a number takes Shift.
        item.allowsAutomaticKeyEquivalentLocalization = false
    }

    func rebuildLayoutMenus() {
        let displays = WindowDisplay.connected, shown = layoutMenuDisplay, selected = layout(on: shown)
        layoutMenu.removeAllItems()
        if displays.count > 1 {
            let item = NSMenuItem(title: "Display", action: nil, keyEquivalent: "")
            let displayMenu = NSMenu(title: "Display")
            displayMenu.appearance = menu.appearance
            for (index, display) in displays.enumerated() {
                let label = WindowDisplay.name(of: display.id)
                let choice = NSMenuItem(title: "\(index + 1). \(label)", action: #selector(chooseDisplay(_:)), keyEquivalent: "")
                choice.target = self
                choice.representedObject = display.id
                choice.state = display.id == shown ? .on : .off
                displayMenu.addItem(choice)
            }
            item.submenu = displayMenu
            layoutMenu.addItem(item)
            layoutMenu.addItem(.separator())
        }
        let all = layouts.layouts
        func add(_ layout: WindowLayout) {
            let item = NSMenuItem(title: layout.name, action: #selector(changeLayout(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = layout.id
            item.state = layout.id == selected.id ? .on : .off
            item.image = LayoutThumbnail.image(for: layout.id == selected.id ? selected : layout)
            item.keepImage()
            layoutMenu.addItem(item)
        }
        for layout in all where LayoutLibrary.isPreset(layout.id) { add(layout) }
        let custom = all.filter { !LayoutLibrary.isPreset($0.id) }
        if !custom.isEmpty {
            layoutMenu.addItem(.separator())
            layoutMenu.addItem(.sectionHeader(title: "My Layouts"))
            custom.forEach(add)
        }
        settingsModel.layouts = all
        settingsModel.currentLayoutID = selectedLayout.id
        settingsModel.displays = displayChoices
        settingsModel.displayID = layoutDisplay ?? ""
        settingsModel.zoneNames = displays.map { displayLayouts.layout(for: $0.id).zones.map(\.title) }
        layoutMenu.addItem(.separator())
        // What was changed on the desktop goes when a layout is chosen, unless it is kept as one.
        if !all.contains(selected) {
            let save = NSMenuItem(title: "Save as New Layout…", action: #selector(saveAsNewLayout), keyEquivalent: "")
            save.target = self
            save.image = Self.menuSymbol("square.and.arrow.down")
            layoutMenu.addItem(save)
        }
        let edit = NSMenuItem(title: "Edit Layout…", action: #selector(editMenuLayout), keyEquivalent: "")
        edit.target = self
        edit.image = Self.menuSymbol("rectangle.3.group")
        layoutMenu.addItem(edit)
    }
}

private extension NSMenuItem {
    /// Since macOS 27 a menu hides most pictures. This one stays, because it says more than the name beside it.
    func keepImage() {
        if #available(macOS 27, *) { preferredImageVisibility = .visible }
    }
}
