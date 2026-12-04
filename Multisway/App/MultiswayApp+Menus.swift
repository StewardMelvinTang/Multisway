import AppKit
import Carbon
import SwiftUI

// Status menu construction: window actions, Layout menu and menu-item symbols.
extension MultiswayApp {
    /// Template image for a menu item: a custom glyph from Assets.xcassets (`ms.*`) or an SF Symbol.
    static func menuSymbol(_ name: String) -> NSImage? {
        let image = name.hasPrefix("ms.")
            ? NSImage(named: name)
            : NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }

    @discardableResult
    func addMenuItem(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc func windowAction(_ item: NSMenuItem) {
        guard let action = HotKeyAction(id: UInt32(item.tag)) else { return }
        handle(action, fromMenu: true)
    }

    func buildMoveMenu() -> NSMenu {
        let move = NSMenu(title: "Move Window")
        let symbols: [HotKeyAction: String] = [
            .move(.left): "arrow.left", .move(.right): "arrow.right", .move(.up): "arrow.up", .move(.down): "arrow.down",
            .maximize: "arrow.up.left.and.arrow.down.right", .restore: "arrow.down.right.and.arrow.up.left",
        ]
        for action in [HotKeyAction.move(.left), .move(.right), .move(.up), .move(.down)] {
            let item = NSMenuItem(title: action.title, action: #selector(windowAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(action.id)
            item.image = symbols[action].flatMap(Self.menuSymbol)
            move.addItem(item)
        }
        move.addItem(.separator())
        for action in [HotKeyAction.maximize, .restore] {
            let item = NSMenuItem(title: action.title, action: #selector(windowAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(action.id)
            item.image = symbols[action].flatMap(Self.menuSymbol)
            move.addItem(item)
        }
        return move
    }

    /// Lists every zone that holds windows, so the focused window can join one of them.
    func rebuildSendToStackMenu() {
        sendToStackMenu.removeAllItems()
        sendToStackMenu.appearance = menu.appearance
        let several = WindowDisplay.connected.count > 1
        let names = Dictionary(uniqueKeysWithValues: WindowDisplay.connected.map { ($0.id, WindowDisplay.name(of: $0.id)) })
        for (index, summary) in stackSummaries.enumerated() where names[summary.zone.display] != nil {
            let place = several ? "\(summary.title) · \(names[summary.zone.display] ?? "")" : summary.title
            let count = summary.count == 1 ? "1 window" : "\(summary.count) windows"
            let item = NSMenuItem(title: "\(place) — \(count)", action: #selector(sendToStack(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            sendToStackMenu.addItem(item)
        }
        if sendToStackMenu.items.isEmpty {
            let empty = NSMenuItem(title: "No windows are snapped yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            sendToStackMenu.addItem(empty)
        }
    }

    @objc func sendToStack(_ item: NSMenuItem) {
        guard stackSummaries.indices.contains(item.tag) else { return }
        perform(.sendTo(stackSummaries[item.tag].zone), fromMenu: true)
    }

    /// Shows each item's global shortcut beside it (only for printable keys, which menus can display).
    func refreshShortcutHints() {
        func apply(_ combo: KeyCombo?, to item: NSMenuItem) {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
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
        }
        func visit(_ items: [NSMenuItem]) {
            for item in items {
                if item.action == #selector(windowAction(_:)) {
                    apply(HotKeyAction(id: UInt32(item.tag)).flatMap(settings.combo(for:)), to: item)
                }
                if let submenu = item.submenu, submenu !== layoutMenu, submenu !== workspaceMenu { visit(submenu.items) }
            }
        }
        visit(menu.items)
        for item in snapItems {
            apply(settings.combo(for: .snapZone(item.tag + 1)), to: item)
        }
    }

    func rebuildLayoutMenus() {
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
                if zones.count == 1 {
                    title = "Snap to Full Zone"
                } else {
                    title = zones.count == 2 && ["Left", "Right"].contains(zone.title)
                        ? "Snap \(zone.title)" : "Snap to Zone \(index + 1) · \(zone.title)"
                }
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
                let label = WindowDisplay.name(of: display.id)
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
        let all = layouts.layouts
        func add(_ layout: WindowLayout) {
            let item = NSMenuItem(title: layout.name, action: #selector(changeLayout(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = layout.id
            item.state = layout.id == selected.id ? .on : .off
            item.image = LayoutThumbnail.image(for: layout.id == selected.id ? selected : layout)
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
        settingsModel.currentLayoutID = selected.id
        settingsModel.displays = displayChoices
        settingsModel.displayID = layoutDisplay ?? ""
        settingsModel.screenLayouts = layoutsOnScreen.map { ScreenLayout(name: $0.name, zoneCount: $0.zones.count) }
        layoutMenu.addItem(.separator())
        let edit = NSMenuItem(title: "Edit Layouts…", action: #selector(showLayoutEditor), keyEquivalent: "")
        edit.target = self
        edit.image = Self.menuSymbol("rectangle.3.group")
        layoutMenu.addItem(edit)
    }
}
