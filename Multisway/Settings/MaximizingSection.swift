import AppKit
import SwiftUI

/// Settings → Snapping & Movement → Maximizing: Green button maximizes, off by default, and its two options.
/// Turning it on while another tool that can use the green button runs (`TitleBarTakeovers`) asks first. Once it is on,
/// Multisway handles the green button whatever else runs. A title-bar double-click is always macOS's own (Desktop & Dock).
struct MaximizingSection: View {
    let actions: SettingsActions
    @AppStorage(MaximizedWindowsPreference.greenButtonKey) private var greenButton = false
    @AppStorage(MaximizedWindowsPreference.animatesKey) private var animates = true
    @AppStorage(MaximizedWindowsPreference.restoresOnDragKey) private var restoresOnDrag = true
    @State private var asks = false
    /// The running tools the alert names.
    @State private var tools: [String] = []

    var body: some View {
        Section("Maximizing") {
            Toggle(isOn: Binding(get: { greenButton }, set: setGreenButton)) {
                Text("Green button maximizes")
                Text("Click to maximize or restore. ⌥-click for full screen.")
            }
            .alert(TitleBarTakeovers.question(tools)?.title ?? "", isPresented: $asks) {
                Button("Turn On") { greenButton = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(TitleBarTakeovers.question(tools)?.text ?? "")
            }
            if greenButton {
                // Options of the green button: shown only while it is on, set in from it.
                Group {
                    Toggle(isOn: $animates) {
                        Text("Animate maximize and restore")
                        Text("Windows grow and shrink smoothly. Reduce Motion turns this off.")
                    }
                    Toggle(isOn: $restoresOnDrag) {
                        Text("Restore size when dragged")
                        Text("Drag a maximized window by its title bar to get its earlier size back.")
                    }
                }
                .padding(.leading, 20)
            }
        }
        .onChange(of: greenButton) { _, _ in actions.maximizedWindowsChanged() }
    }

    /// Turned on by hand while one of those tools runs: asks first, and stays off until the answer.
    private func setGreenButton(_ on: Bool) {
        tools = on ? TitleBarTakeovers.running(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) : []
        if tools.isEmpty { greenButton = on } else { asks = true }
    }
}
