import AppKit
import SwiftUI

/// Settings → About.
struct AboutPane: View {
    let actions: SettingsActions
    @ObservedObject private var updater = SoftwareUpdate.shared
    @State private var asksToReset = false

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 104, height: 104)
                .padding(.top, 14)
            Text("Multisway").font(.system(size: 26, weight: .bold))
            Text("Version \(AppInfo.version) (\(AppInfo.build))").foregroundStyle(.secondary)
            Text("Snap windows into zones, stack them,\nand switch without losing your layout.")
                .multilineTextAlignment(.center)
                .padding(.top, 4)
            // Only in the direct download. The Mac App Store updates its apps itself and allows no link for donations.
            if updater.isAvailable {
                HStack(spacing: 10) {
                    Button("Check for Updates…") { updater.checkForUpdates(nil) }
                        .disabled(!updater.canCheckForUpdates)
                        .help(updater.unavailableReason ?? "")
                    Button { open("https://buymeacoffee.com/melvintangdev") } label: {
                        Label { Text("Support Me") } icon: { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                    }
                    .help("Buy me a coffee")
                }
                .controlSize(.large)
                .padding(.top, 10)
            }
            links.padding(.top, 6)
            Spacer()
            HStack(spacing: 18) {
                profile("GitHub", "https://github.com/StewardMelvinTang/Multisway")
                profile("YouTube", "https://www.youtube.com/@MelvinTangGames")
                profile("Instagram", "https://www.instagram.com/melvintang.dev/")
            }
            Button("Reset Multisway…") { asksToReset = true }
                .padding(.top, 8)
                .alert("Reset Multisway?", isPresented: $asksToReset) {
                    Button("Reset", role: .destructive, action: actions.reset)
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Your settings, shortcuts, own layouts, workspaces and stacks are deleted. Your windows stay open. You can’t undo this.")
                }
            Text("Made for people who keep one window in view while they work in another.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity)
    }

    private var links: some View {
        HStack(spacing: 9) {
            Link("multisway.com", destination: URL(string: "https://multisway.com")!)
            divider
            Link("hello@multisway.com", destination: URL(string: "mailto:hello@multisway.com")!)
            // Sparkle's license has to come with every copy. The AppStore build has neither.
            if let licenses = Bundle.main.url(forResource: "Licenses", withExtension: "txt") {
                divider
                Button("Licenses") { NSWorkspace.shared.open(licenses) }
                    .buttonStyle(.link)
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(.tertiary).frame(width: 1, height: 12)
    }

    private func profile(_ name: String, _ address: String) -> some View {
        Button { open(address) } label: {
            Image("Link\(name)").resizable()
                .frame(width: 20, height: 20)
                .padding(5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    private func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }
}
