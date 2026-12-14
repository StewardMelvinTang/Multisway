import AppKit
import SwiftUI

/// Settings → Window Stacks → Maximized Windows: Stack maximized windows and Green button maximizes, off by default.
/// A running tool that takes over the green button (`TitleBarTakeovers`) gets a note under that toggle, and
/// Multisway leaves the green button to it, unless the user says they turned that off in the tool (one override per
/// tool, kept by its bundle ID). A title-bar double-click is always macOS's own (Desktop & Dock).
struct MaximizedWindowsSection: View {
    let actions: SettingsActions
    @AppStorage(MaximizedWindowsPreference.stackKey) private var stackMaximized = false
    @AppStorage(MaximizedWindowsPreference.greenButtonKey) private var greenButton = false
    @AppStorage(MaximizedWindowsPreference.animatesKey) private var animates = true
    @AppStorage(MaximizedWindowsPreference.restoresOnDragKey) private var restoresOnDrag = true
    @State private var running: [TitleBarTakeovers.Tool] = []
    @State private var overridden: Set<String> = []

    var body: some View {
        Section("Maximized Windows") {
            Toggle(isOn: $stackMaximized) {
                Text("Stack maximized windows")
                Text("Windows that fill the screen get tabs, like a zone.")
            }
            Toggle(isOn: $greenButton) {
                Text("Green button maximizes")
                Text("Click to maximize or restore; ⌥-click for full screen.")
            }
            if greenButton {
                // Options of the green button: shown only while it is on, set in from it.
                Group {
                    Toggle(isOn: $animates) {
                        Text("Animate maximize and restore")
                        Text("Windows grow and shrink smoothly. Not when Reduce Motion is on.")
                    }
                    Toggle(isOn: $restoresOnDrag) {
                        Text("Restore size when dragged")
                        Text("Drag a maximized window by its title bar to get its earlier size back.")
                    }
                }
                .padding(.leading, 20)
                ForEach(running, id: \.bundleID) { tool in takeoverRow(tool) }
            }
        }
        .onAppear(perform: refresh)
        // Menu-bar tools get no launch or quit notification: follow the list of running apps instead.
        .onReceive(NSWorkspace.shared.publisher(for: \.runningApplications)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: stackMaximized) { _, _ in actions.maximizedWindowsChanged() }
        .onChange(of: greenButton) { _, _ in actions.maximizedWindowsChanged() }
    }

    /// One running tool: Multisway leaves the green button to it, or, once the user says they turned that off in the tool,
    /// handles them itself. The button flips that, and the click tap follows at once.
    @ViewBuilder
    private func takeoverRow(_ tool: TitleBarTakeovers.Tool) -> some View {
        let isOverridden = overridden.contains(tool.bundleID)
        VStack(alignment: .leading, spacing: 6) {
            Label(isOverridden
                  ? "\(tool.name) is running. You turned off its green-button handling, so Multisway handles the green button."
                  : "\(tool.name) is running and may handle the green button itself, so Multisway leaves the green button to it.",
                  systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(isOverridden ? "Undo" : "I’ve turned this off in \(tool.name) — let Multisway handle it") {
                UserDefaults.standard.set(!isOverridden, forKey: TitleBarTakeovers.overrideKey(tool))
                refresh()
                actions.maximizedWindowsChanged()
            }
            .controlSize(.small)
        }
    }

    private func refresh() {
        running = TitleBarTakeovers.runningTools(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        overridden = MaximizedWindowsPreference.overriddenTools
    }
}
