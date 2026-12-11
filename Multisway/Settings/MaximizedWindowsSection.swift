import AppKit
import SwiftUI

/// Settings → Window Stacks → Maximized Windows: Stack maximized windows, Green button maximizes and Double-click
/// title bar to maximize, all off by default. A tool that takes over the green button or the double-click
/// (`TitleBarTakeovers`) is named under the toggle it affects, and Multisway leaves those clicks to it while it
/// runs. macOS's own double-click action is shown read only, with a link to change it.
struct MaximizedWindowsSection: View {
    let actions: SettingsActions
    @AppStorage(MaximizedWindowsPreference.stackKey) private var stackMaximized = false
    @AppStorage(MaximizedWindowsPreference.greenButtonKey) private var greenButton = false
    @AppStorage(MaximizedWindowsPreference.doubleClickKey) private var doubleClick = false
    @State private var takeovers: [String] = []
    @State private var macAction = MacDoubleClick.read()

    var body: some View {
        Section("Maximized Windows") {
            Toggle(isOn: $stackMaximized) {
                Text("Stack maximized windows")
                Text("Windows that fill the screen get tabs, like a zone.")
            }
            Toggle(isOn: $greenButton) {
                Text("Green button maximizes")
                Text("Click to fill the screen; ⌥-click for full screen.")
            }
            takeoverNote("the green button")
            Toggle(isOn: $doubleClick) {
                Text("Double-click title bar to maximize")
                Text("Standard title bars only; others follow macOS.")
            }
            takeoverNote("title-bar double-clicks")
            LabeledContent("macOS double-click action") {
                HStack {
                    Text(macAction.label).foregroundStyle(.secondary)
                    Button("Open Desktop & Dock…") { MacTiling.openSettings() }
                }
            }
        }
        .onAppear(perform: refresh)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: stackMaximized) { _, _ in actions.maximizedWindowsChanged() }
        .onChange(of: greenButton) { _, _ in actions.maximizedWindowsChanged() }
        .onChange(of: doubleClick) { _, _ in actions.maximizedWindowsChanged() }
    }

    @ViewBuilder
    private func takeoverNote(_ clicks: String) -> some View {
        if !takeovers.isEmpty {
            Label("\(ListFormatter.localizedString(byJoining: takeovers)) \(takeovers.count == 1 ? "is" : "are") running, so Multisway leaves \(clicks) to \(takeovers.count == 1 ? "it" : "them").",
                  systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func refresh() {
        takeovers = TitleBarTakeovers.running(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        macAction = MacDoubleClick.read()
    }
}
