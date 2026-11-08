import AppKit
import SwiftUI

@main
struct MultiswayApp: App {
    var body: some Scene {
        MenuBarExtra("Multisway", systemImage: "rectangle.split.2x1") {
            SettingsLink()
                .keyboardShortcut(",", modifiers: .command)

            Divider()

            Button("Quit Multisway") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
        }
    }
}
