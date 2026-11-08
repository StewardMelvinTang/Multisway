import AppKit
import SwiftUI

struct SettingsView: View {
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
        }
        .formStyle(.grouped)
        .frame(minWidth: 360, idealWidth: 420, minHeight: 190)
        .onAppear(perform: refreshPermission)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermission()
        }
    }

    private func refreshPermission() {
        hasAccessibility = AccessibilityPermission.isGranted
    }
}
