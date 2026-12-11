import AppKit
import SwiftUI

/// Settings → Window Stacks → Maximized Windows: Stack maximized windows, Green button maximizes and Double-click
/// title bar to maximize, all off by default. A running tool that takes over the green button or the double-click
/// (`TitleBarTakeovers`) gets a note under the two click toggles, and Multisway leaves those clicks to it, unless the
/// user says they turned that off in the tool (one override per tool, kept by its bundle ID). macOS's own
/// double-click action is shown read only, with a link to change it.
struct MaximizedWindowsSection: View {
    let actions: SettingsActions
    @AppStorage(MaximizedWindowsPreference.stackKey) private var stackMaximized = false
    @AppStorage(MaximizedWindowsPreference.greenButtonKey) private var greenButton = false
    @AppStorage(MaximizedWindowsPreference.doubleClickKey) private var doubleClick = false
    @State private var running: [TitleBarTakeovers.Tool] = []
    @State private var overridden: Set<String> = []
    @State private var macAction = MacDoubleClick.read()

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
            Toggle(isOn: $doubleClick) {
                Text("Double-click title bar to maximize")
                Text("Maximize or restore. Standard title bars only; others follow macOS.")
            }
            if greenButton || doubleClick {
                ForEach(running, id: \.bundleID) { tool in takeoverRow(tool) }
            }
            LabeledContent("macOS double-click action") {
                HStack {
                    Text(macAction.label).foregroundStyle(.secondary)
                    Button("Open Desktop & Dock…") { MacTiling.openSettings() }
                }
            }
        }
        .onAppear(perform: refresh)
        // Menu-bar tools get no launch or quit notification: follow the list of running apps instead.
        .onReceive(NSWorkspace.shared.publisher(for: \.runningApplications)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: stackMaximized) { _, _ in actions.maximizedWindowsChanged() }
        .onChange(of: greenButton) { _, _ in actions.maximizedWindowsChanged() }
        .onChange(of: doubleClick) { _, _ in actions.maximizedWindowsChanged() }
    }

    /// One running tool: Multisway leaves the clicks to it, or, once the user says they turned that off in the tool,
    /// handles them itself. The button flips that, and the click tap follows at once.
    @ViewBuilder
    private func takeoverRow(_ tool: TitleBarTakeovers.Tool) -> some View {
        let isOverridden = overridden.contains(tool.bundleID)
        VStack(alignment: .leading, spacing: 6) {
            Label(isOverridden
                  ? "\(tool.name) is running. You turned off its green-button and double-click handling, so Multisway handles these clicks."
                  : "\(tool.name) is running and may handle the green button and title-bar double-clicks itself, so Multisway leaves these clicks to it.",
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
        macAction = MacDoubleClick.read()
    }
}
