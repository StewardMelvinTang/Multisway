import AppKit
import SwiftUI

struct SettingsView: View {
    let shortcuts: ShortcutSettings
    let stackBarChanged: () -> Void
    @AppStorage("showAutomaticStackBar") private var showAutomaticStackBar = true
    @State private var hasAccessibility = false

    var body: some View {
        Form {
            Section("Accessibility") {
                LabeledContent(
                    "Window Control",
                    value: hasAccessibility ? "Permission Granted" : "Permission Needed"
                )

                Text("Multisway uses Accessibility permission to arrange and switch windows from other apps.")
                    .foregroundStyle(.secondary)

                if !hasAccessibility {
                    Button("Request Accessibility Access") {
                        AccessibilityPermission.request()
                        refreshPermission()
                    }
                }
            }
            Section("Window Stacks") {
                Toggle("Show tabs when windows share a zone", isOn: $showAutomaticStackBar)
            }
            Section("Global Shortcuts") {
                ForEach(ShortcutAction.allCases) { action in
                    Picker(action.title, selection: Binding(
                        get: { shortcuts.digits[action, default: 0] },
                        set: { shortcuts.setDigit($0, for: action) }
                    )) {
                        Text("Off").tag(0)
                        ForEach(1...9, id: \.self) { digit in
                            if shortcuts.digits[action] == digit || !shortcuts.digits.values.contains(digit) {
                                Text("⌃⌥\(digit)").tag(digit)
                            }
                        }
                    }
                    if shortcuts.unavailable.contains(action) {
                        Text("This shortcut is unavailable. Choose another combination.")
                            .foregroundStyle(.secondary)
                    }
                }
                Text("Use Control and Option with the number keys along the top of the keyboard.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 420)
        .onChange(of: showAutomaticStackBar) { _, _ in stackBarChanged() }
        .onAppear(perform: refreshPermission)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermission()
        }
    }

    private func refreshPermission() {
        hasAccessibility = AccessibilityPermission.isGranted
    }
}
