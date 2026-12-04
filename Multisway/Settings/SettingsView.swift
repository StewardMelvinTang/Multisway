import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, appearance, layouts, stacks, movement, shortcuts, permissions, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .layouts: "Layouts"
        case .stacks: "Window Stacks"
        case .movement: "Snapping & Movement"
        case .shortcuts: "Shortcuts"
        case .permissions: "Permissions"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "paintbrush.fill"
        case .layouts: "rectangle.split.3x1.fill"
        case .stacks: "square.stack.fill"
        case .movement: "cursorarrow.motionlines"
        case .shortcuts: "keyboard.fill"
        case .permissions: "lock.shield.fill"
        case .about: "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general: .gray
        case .appearance: .pink
        case .layouts: .blue
        case .stacks: .cyan
        case .movement: .orange
        case .shortcuts: .indigo
        case .permissions: .green
        case .about: Brand.ink700
        }
    }
}

/// State the app shares with the Settings window.
@MainActor
@Observable
final class SettingsModel {
    var pane: SettingsPane = .general
    var layouts: [WindowLayout] = []
    var currentLayoutID = ""
    /// Connected displays and the one that the layout choices below apply to.
    var displays: [DisplayChoice] = []
    var displayID = ""
    /// The layout each connected display uses, as zone shortcuts resolve it. Marks the shortcuts whose
    /// zone none of them has.
    var screenLayouts: [ScreenLayout] = []
}

struct ScreenLayout: Hashable, Sendable {
    let name: String
    let zoneCount: Int
}

struct DisplayChoice: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

struct SettingsActions {
    var stackBarChanged: () -> Void = {}
    var stackAppearanceChanged: () -> Void = {}
    var pointerMoveChanged: () -> Void = {}
    var appearanceChanged: (AppAppearance) -> Void = { _ in }
    var autoJoinChanged: () -> Void = {}
    var menuBarChanged: () -> Void = {}
    var highlightChanged: () -> Void = {}
    var chooseLayout: (String) -> Void = { _ in }
    var chooseDisplay: (String) -> Void = { _ in }
    var pillModeChanged: () -> Void = {}
    var stackStyleChanged: () -> Void = {}
    var parkingChanged: () -> Void = {}
    var editLayouts: () -> Void = {}
    var showWelcome: () -> Void = {}
}

struct SettingsView: View {
    static let windowSize = CGSize(width: 761, height: 540)

    @Bindable var model: SettingsModel
    let shortcuts: ShortcutSettings
    let actions: SettingsActions

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(model.pane.title)
                    .font(.title2.bold())
                    .padding(.horizontal, 28)
                    .padding(.top, 18)
                    .padding(.bottom, 2)
                Group {
                    switch model.pane {
                    case .general: GeneralPane(actions: actions)
                    case .appearance: AppearancePane(actions: actions)
                    case .layouts: LayoutsPane(model: model, actions: actions)
                    case .stacks: StacksPane(actions: actions)
                    case .movement: MovementPane(actions: actions)
                    case .shortcuts: ShortcutsPane(model: model, shortcuts: shortcuts, actions: actions)
                    case .permissions: PermissionsPane()
                    case .about: AboutPane(actions: actions)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                // Forms normally paint their own surface. Turned off, so the title strip above and
                // the form below show one and the same thing: the window's background.
                .scrollContentBackground(.hidden)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Fill the window exactly, including the area under the transparent title bar.
        // The window's size is set by `MultiswayApp.hostedWindow`, never by this view.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPane.allCases) { pane in
                let selected = model.pane == pane
                Button {
                    model.pane = pane
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: pane.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(pane.tint.gradient, in: RoundedRectangle(cornerRadius: 6))
                        Text(pane.title)
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(selected ? Color.primary.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Multisway").font(.system(size: 12, weight: .semibold))
                    Text("Version \(AppInfo.version)").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 10)
        .padding(.top, 46)
        .frame(width: 224)
        .frame(maxHeight: .infinity)
        // Only the sidebar paints a colour. The content column paints nothing, so its title strip and
        // the form below it both show the window's own background and can never differ from each other.
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}

private struct Footnote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - General

private struct GeneralPane: View {
    let actions: SettingsActions
    @AppStorage(MenuBarPreference.key) private var showMenuBarIcon = true
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var loginNeedsApproval = LaunchAtLogin.needsApproval
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Open at login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                if loginNeedsApproval {
                    HStack {
                        Footnote("Allow Multisway in Login Items to finish.")
                        Spacer()
                        Button("Open Login Items") { LaunchAtLogin.openSystemSettings() }
                    }
                }
                if let loginError { Footnote(loginError) }
            }
            Section("Menu Bar") {
                Toggle("Show in menu bar", isOn: $showMenuBarIcon)
                Footnote("When hidden, open Multisway again to get back here.")
            }
            Section("Welcome") {
                LabeledContent("Tour") {
                    Button("Show Welcome Screen…", action: actions.showWelcome)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: showMenuBarIcon) { _, _ in actions.menuBarChanged() }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        launchAtLogin = LaunchAtLogin.isEnabled || LaunchAtLogin.needsApproval
        loginNeedsApproval = LaunchAtLogin.needsApproval
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.setEnabled(enabled)
            loginError = nil
        } catch {
            loginError = "macOS didn’t accept the change: \(error.localizedDescription)"
        }
        refresh()
    }
}

// MARK: - Appearance

private struct AppearancePane: View {
    let actions: SettingsActions
    @AppStorage(AppAppearance.key) private var appearance = AppAppearance.system
    @AppStorage(HighlightPreference.styleKey) private var highlight = HighlightPreference.Style.accent
    @AppStorage(HighlightPreference.fillKey) private var fill = HighlightPreference.defaultFill
    @AppStorage(HighlightPreference.labelKey) private var showLabel = true
    @AppStorage(MotionPreference.key) private var reduceMotion = false

    private var color: Color { highlight == .accent ? .accentColor : Color(nsColor: .systemGray) }

    var body: some View {
        Form {
            Section("Theme") {
                Picker("Theme", selection: $appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("Zone Highlight") {
                HStack(alignment: .center, spacing: 18) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(color.opacity(fill))
                        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(color, lineWidth: 2) }
                        .overlay {
                            if showLabel {
                                Text("Right Zone")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(.regularMaterial, in: Capsule())
                            }
                        }
                        .frame(width: 132, height: 84)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Colour", selection: $highlight) {
                            ForEach(HighlightPreference.Style.allCases) { Text($0.label).tag($0) }
                        }
                        HStack {
                            Text("Fill")
                            Slider(value: $fill, in: HighlightPreference.fillRange)
                                .accessibilityLabel("Fill")
                            Text(fill, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit()
                                .frame(width: 40, alignment: .trailing)
                        }
                        Toggle("Show zone name", isOn: $showLabel)
                    }
                }
                Footnote("Shown while you drag a window with ⇧ held.")
            }
            Section("Motion") {
                Toggle("Reduce motion", isOn: $reduceMotion)
            }
        }
        .formStyle(.grouped)
        .onChange(of: appearance) { _, value in actions.appearanceChanged(value) }
        .onChange(of: highlight) { _, _ in actions.highlightChanged() }
        .onChange(of: fill) { _, _ in actions.highlightChanged() }
        .onChange(of: showLabel) { _, _ in actions.highlightChanged() }
        .onChange(of: reduceMotion) { _, _ in actions.stackAppearanceChanged() }
    }
}

// MARK: - Layouts

private struct LayoutsPane: View {
    let model: SettingsModel
    let actions: SettingsActions
    private let columns = Array(repeating: GridItem(.fixed(108), spacing: 10), count: 4)

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(model.layouts) { layout in
                        let selected = layout.id == model.currentLayoutID
                        Button {
                            actions.chooseLayout(layout.id)
                        } label: {
                            VStack(spacing: 5) {
                                LayoutThumbnailView(layout: layout,
                                                    fill: selected ? Color.accentColor.opacity(0.25) : .primary.opacity(0.07),
                                                    stroke: selected ? .accentColor : .primary.opacity(0.4))
                                    .frame(width: 96, height: 60)
                                    .padding(5)
                                    .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 8)
                                            .strokeBorder(selected ? Color.accentColor : .primary.opacity(0.12),
                                                          lineWidth: selected ? 2 : 1)
                                    }
                                Text(layout.name)
                                    .font(.caption)
                                    .fontWeight(selected ? .semibold : .regular)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .frame(width: 104, height: 28, alignment: .top)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(layout.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Choose a Layout")
                    if model.displays.count > 1 {
                        Picker("Display", selection: Binding(get: { model.displayID }, set: { actions.chooseDisplay($0) })) {
                            ForEach(model.displays) { Text($0.name).tag($0.id) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .help("Each display has its own layout.")
                    }
                    Spacer()
                    Button("Edit Layouts…", action: actions.editLayouts)
                        .help("Change zones and their shortcuts.")
                }
            } footer: {
                Footnote("Click a layout to use it on this display.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Stacks

private struct StacksPane: View {
    let actions: SettingsActions
    @AppStorage("showAutomaticStackBar") private var showAutomaticStackBar = true
    @AppStorage(AutoStackPreference.key) private var autoJoinStacks = true
    @AppStorage(RestoreStacksPreference.key) private var restoreStacks = true
    @AppStorage(ParkingPreference.key) private var parkHidden = true
    @AppStorage(BadgePreference.key) private var showBadges = true
    @AppStorage(StackAppearance.sizeKey) private var pillSize = 1.0
    @AppStorage(StackAppearance.opacityKey) private var pillOpacity = StackAppearance.defaultOpacity
    @AppStorage(StackAppearance.hoverSpeedKey) private var hoverSpeed = 1.0
    @AppStorage(AlwaysShowPillsPreference.key) private var alwaysShow = false
    @AppStorage(StackStylePreference.key) private var stackStyle = StackStyle.pill
    @AppStorage(CloseButtonsPreference.key) private var closeButtons = CloseButtonsPreference.Mode.hover.rawValue
    @AppStorage(TabDragPreference.key) private var dragTabs = true
    @AppStorage(SoundBadgePreference.key) private var soundBadge = true
    @AppStorage(StackAppearance.tabBarOpacityKey) private var tabBarOpacity = StackAppearance.tabBarOpacity
    @AppStorage(PillPositionPreference.key) private var pillPosition = StackPillPlacement.Position.center.rawValue
    @AppStorage(TabLabelAlignmentPreference.key) private var tabLabelAlignment = StackPillPlacement.Position.center.rawValue

    var body: some View {
        Form {
            Section("Style") {
                Picker("Style", selection: $stackStyle) {
                    ForEach(StackStyle.allCases, id: \.self) { style in Text(style.label).tag(style) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Footnote(stackStyle == .pill
                    ? "A small bar of app icons floats near the top of the zone."
                    : "Tabs run along the top of the zone, above its windows.")
            }
            Section("Stacks") {
                Toggle("Move hidden windows off-screen", isOn: $parkHidden)
                Footnote("Stops a stack’s other windows from popping up when you switch apps.")
                Toggle("Restore stacks on launch", isOn: $restoreStacks)
                Toggle("Add windows that fill a zone", isOn: $autoJoinStacks)
                Footnote("A window that opens exactly in a zone joins its stack.")
            }
            Section("Tabs") {
                Toggle("Show tabs", isOn: $showAutomaticStackBar)
                    .disabled(stackStyle == .tabBar)
                Toggle("Show tabs on every stack", isOn: $alwaysShow)
                    .disabled(!showAutomaticStackBar || stackStyle == .tabBar)
                Footnote("Off: only the stack you’re using shows tabs.")
                Picker("Close buttons", selection: $closeButtons) {
                    ForEach(CloseButtonsPreference.Mode.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                }
                Toggle("Drag tabs to other zones", isOn: $dragTabs)
                Toggle("Unread badges", isOn: $showBadges)
                    .disabled(!showAutomaticStackBar && stackStyle != .tabBar)
                Toggle("Sound badge", isOn: $soundBadge)
                    .disabled(!showAutomaticStackBar && stackStyle != .tabBar)
                Footnote("A speaker shows on apps playing sound.")
            }
            Section("Pill") {
                Picker("Position", selection: $pillPosition) {
                    ForEach(StackPillPlacement.Position.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Footnote("Moves every pill. You can still drag one elsewhere.")
                percentSlider("Size", value: $pillSize, in: StackAppearance.sizeRange)
                percentSlider("Opacity", value: $pillOpacity, in: StackAppearance.opacityRange)
                Picker("Hover animation", selection: $hoverSpeed) {
                    Text("Relaxed").tag(1.4)
                    Text("Standard").tag(1.0)
                    Text("Quick").tag(0.65)
                    Text("Instant").tag(0.4)
                }
            }
            Section("Tab Bar") {
                Picker("Tab label alignment", selection: $tabLabelAlignment) {
                    ForEach(StackPillPlacement.Position.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                percentSlider("Opacity", value: $tabBarOpacity, in: StackAppearance.opacityRange)
            }
        }
        .formStyle(.grouped)
        .onChange(of: showAutomaticStackBar) { _, _ in actions.stackBarChanged() }
        .onChange(of: autoJoinStacks) { _, _ in actions.autoJoinChanged() }
        .onChange(of: showBadges) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: soundBadge) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: closeButtons) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: pillSize) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: pillOpacity) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: tabBarOpacity) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: pillPosition) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: tabLabelAlignment) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: hoverSpeed) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: alwaysShow) { _, _ in actions.pillModeChanged() }
        .onChange(of: stackStyle) { _, _ in actions.stackStyleChanged() }
        .onChange(of: parkHidden) { _, _ in actions.parkingChanged() }
    }
}

extension View {
    /// A slider with its value as a percentage beside it.
    func percentSlider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: range, step: 0.05) { Text(title) }
                .labelsHidden()
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
                .frame(width: 45, alignment: .trailing)
        }
    }
}

// MARK: - Movement

private struct MovementPane: View {
    let actions: SettingsActions
    @AppStorage(PointerMoveChord.enabledKey) private var pointerMoveEnabled = false
    @AppStorage(PointerMoveChord.chordKey) private var pointerMoveChord = PointerMoveChord.defaultChord
    @AppStorage(RestoreSizePreference.key) private var restoreSize = true
    @AppStorage(PointerResizePreference.key) private var pointerResizeEnabled = false

    var body: some View {
        Form {
            Section("Drag to Snap") {
                gesture("⇧", "Hold while dragging a window to snap it.")
                gesture("⇧⌘", "Add ⌘ to span several zones.")
                gesture("esc", "Press to cancel.")
            }
            if MacTiling.available { MacTilingSection() }
            AppExclusionsSection()
            Section("Drag Out of a Zone") {
                Toggle("Restore size when dragged out", isOn: $restoreSize)
            }
            Section("Move and Resize from Anywhere") {
                Toggle("Move by dragging anywhere", isOn: $pointerMoveEnabled)
                Toggle("Resize by right-dragging", isOn: $pointerResizeEnabled)
                HoldKeysRow(chord: $pointerMoveChord)
                    .disabled(!pointerMoveEnabled && !pointerResizeEnabled)
                Footnote("Hold the keys, then drag inside a window. Escape cancels.")
            }
            PointerExclusionsSection()
        }
        .formStyle(.grouped)
        .onChange(of: pointerMoveEnabled) { _, _ in actions.pointerMoveChanged() }
        .onChange(of: pointerMoveChord) { _, _ in actions.pointerMoveChanged() }
        .onChange(of: pointerResizeEnabled) { _, _ in actions.pointerMoveChanged() }
    }

    private func gesture(_ keys: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            KeyCap(keys).frame(width: 46, alignment: .leading)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The keys to hold for moving and resizing from anywhere: any of ⌃ ⌥ ⇧ ⌘. A combination that would clash
/// (`PointerMoveChord.problem`) is shown with the reason and not saved; the last good one stays in use.
private struct HoldKeysRow: View {
    @Binding var chord: PointerMoveChord
    @State private var edited: PointerMoveChord.Keys?

    private var shown: PointerMoveChord.Keys { edited ?? chord.keys }

    var body: some View {
        LabeledContent("Keys to hold") {
            HStack(spacing: 4) {
                ForEach(PointerMoveChord.Key.allCases) { key in
                    Toggle(isOn: binding(for: key)) {
                        Text(key.symbol).font(.system(size: 13, weight: .medium)).frame(minWidth: 22)
                    }
                    .toggleStyle(.button)
                    .help(key.name)
                    .accessibilityLabel(key.name)
                }
            }
        }
        let candidate = PointerMoveChord(shown)
        if let problem = candidate.problem {
            Label {
                Text("\(problem) Still using \(chord.label).")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
        } else if let caution = chord.caution {
            Footnote(caution)
        }
    }

    private func binding(for key: PointerMoveChord.Key) -> Binding<Bool> {
        Binding {
            shown.contains(key.keys)
        } set: { on in
            var keys = shown
            if on { keys.insert(key.keys) } else { keys.remove(key.keys) }
            let candidate = PointerMoveChord(keys)
            if candidate.problem == nil {
                chord = candidate
                edited = nil
            } else {
                edited = keys
            }
        }
    }
}

/// Apps snapping and stacks leave alone: never snapped, or never added to stacks automatically.
private struct AppExclusionsSection: View {
    @State private var entries = AppExclusions.load()

    var body: some View {
        Section {
            if entries.isEmpty {
                Text("No apps yet.").foregroundStyle(.secondary)
            }
            ForEach($entries) { $entry in
                AppRow(bundleID: entry.bundleID, name: entry.name, remove: {
                    entries.removeAll { $0.bundleID == entry.bundleID }
                }) {
                    Picker("Rule", selection: $entry.rule) {
                        ForEach(AppExclusions.Rule.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            AddAppMenu(listed: Set(entries.map(\.bundleID))) { bundleID, name in
                entries.append(AppExclusions.Entry(bundleID: bundleID, name: name, rule: .snapping))
            }
        } header: {
            Text("Apps to Leave Alone")
        }
        .onChange(of: entries) { _, value in AppExclusions.save(value) }
    }
}

/// Apps whose windows are not moved or resized from anywhere. Separate from snapping and stacks.
private struct PointerExclusionsSection: View {
    @State private var entries = PointerExclusions.load()

    var body: some View {
        Section {
            if entries.isEmpty {
                Text("No apps yet.").foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                AppRow(bundleID: entry.bundleID, name: entry.name, remove: {
                    entries.removeAll { $0.bundleID == entry.bundleID }
                }) { EmptyView() }
            }
            AddAppMenu(listed: Set(entries.map(\.bundleID))) { bundleID, name in
                entries.append(PointerExclusions.Entry(bundleID: bundleID, name: name))
            }
        } header: {
            Text("Apps to Skip When Dragging")
        } footer: {
            Footnote("Dragging inside these apps works as usual.")
        }
        .onChange(of: entries) { _, value in PointerExclusions.save(value) }
    }
}

/// One app in a leave-alone list: icon, name, optional controls and a remove button.
private struct AppRow<Controls: View>: View {
    let bundleID: String
    let name: String
    let remove: () -> Void
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: Self.icon(for: bundleID))
                .resizable()
                .frame(width: 20, height: 20)
            Text(name).lineLimit(1)
            Spacer()
            controls()
            Button(action: remove) {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Stop leaving \(name) alone")
            .accessibilityLabel("Remove \(name)")
        }
    }

    static func icon(for bundleID: String) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}

/// "Add App": a running app that isn't listed yet, or any app chosen from the Applications folder.
private struct AddAppMenu: View {
    let listed: Set<String>
    let add: (_ bundleID: String, _ name: String) -> Void

    var body: some View {
        HStack {
            Spacer()
            Menu("Add App") {
                let running = NSWorkspace.shared.runningApplications
                    .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
                    .filter { app in app.bundleIdentifier.map { !listed.contains($0) } ?? false }
                    .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
                Section("Running Apps") {
                    ForEach(running, id: \.processIdentifier) { app in
                        Button(app.localizedName ?? app.bundleIdentifier ?? "App") {
                            insert(app.bundleIdentifier, app.localizedName)
                        }
                    }
                }
                Divider()
                Button("Choose…", action: choose)
            }
            .fixedSize()
        }
    }

    private func insert(_ bundleID: String?, _ name: String?) {
        guard let bundleID, !listed.contains(bundleID) else { return }
        add(bundleID, name ?? bundleID)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = "Leave Alone"
        guard panel.runModal() == .OK else { return }
        var added = listed
        for url in panel.urls {
            guard let bundleID = Bundle(url: url)?.bundleIdentifier, !added.contains(bundleID) else { continue }
            added.insert(bundleID)
            add(bundleID, FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
        }
    }
}

/// How macOS's own tiling settings interact with Multisway, with a link to change them.
private struct MacTilingSection: View {
    @State private var state = MacTiling.read()

    var body: some View {
        Section("macOS Window Tiling") {
            row("Drag to the left or right edge to tile", state.tilesAtEdges)
            row("Drag to the menu bar to fill the screen", state.tilesAtMenuBar)
            row("Hold ⌥ while dragging to tile", state.optionDrag)
            row("Tiled windows have margins", state.margins)
            VStack(alignment: .leading, spacing: 6) {
                if state.tilesAtEdges || state.tilesAtMenuBar {
                    Label("If macOS also tiles your drags, turn these off.", systemImage: "exclamationmark.triangle")
                }
                if state.optionDrag == true {
                    Label("Don’t use ⌥ alone to move from anywhere.", systemImage: "info.circle")
                }
                if state.margins == false {
                    Label("With margins off, tiled halves can join a stack.", systemImage: "info.circle")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Footnote("Multisway never changes these.")
                Spacer()
                Button("Open Desktop & Dock…") { MacTiling.openSettings() }
            }
        }
        .onAppear { state = MacTiling.read() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state = MacTiling.read()
        }
    }

    private func row(_ title: String, _ on: Bool?) -> some View {
        LabeledContent(title) {
            Text(on.map { $0 ? "On" : "Off" } ?? "macOS default")
                .foregroundStyle(on == true ? .primary : .secondary)
        }
    }
}

struct KeyCap: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.14)) }
    }
}

// MARK: - Shortcuts

private struct ShortcutsPane: View {
    let model: SettingsModel
    let shortcuts: ShortcutSettings
    let actions: SettingsActions

    private func recorderRow(_ action: HotKeyAction) -> some View {
        LabeledContent(action.title) {
            VStack(alignment: .trailing, spacing: 2) {
                ShortcutRecorder(combo: shortcuts.combo(for: action), onRecord: { combo in
                    shortcuts.set(combo, for: action).map { "Already used by \($0.title)." }
                }, onClear: {
                    shortcuts.set(nil, for: action)
                }, onRecordingChange: { shortcuts.isRecording = $0 })
                if shortcuts.unavailable.contains(action) {
                    Text("macOS or another app already uses this shortcut.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    /// Why a zone shortcut does nothing now: no connected display's layout has that zone.
    private var missingZoneNote: String {
        let names = Set(model.screenLayouts.map(\.name))
        return names.count == 1 ? "Not in \(names.first!)" : "Not in the layouts on your displays"
    }

    var body: some View {
        Form {
            Section("Stacks") {
                ForEach([HotKeyAction.previous, .next, .stackPicker], id: \.self) { recorderRow($0) }
                Footnote("Click a shortcut, then press the new keys.")
            }
            Section("Move and Resize") {
                ForEach([HotKeyAction.move(.left), .move(.right), .move(.up), .move(.down), .maximize, .restore], id: \.self) {
                    recorderRow($0)
                }
                Footnote("Restore puts a window back as it was before snapping.")
            }
            Section("Zones") {
                let zones = shortcuts.zones.sorted { $0.key < $1.key }
                // Kept, not removed: the shortcut snaps again once a display uses a layout with that zone.
                let missing = WindowLayout.missingZoneNumbers(zones.map(\.key),
                                                              zoneCounts: model.screenLayouts.map(\.zoneCount))
                if zones.isEmpty {
                    Text("No zone shortcuts yet.").foregroundStyle(.secondary)
                }
                ForEach(zones, id: \.key) { zone, combo in
                    let isMissing = missing.contains(zone)
                    LabeledContent {
                        HStack(spacing: 6) {
                            if shortcuts.unavailable.contains(.snapZone(zone)) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                    .help("macOS or another app already uses this shortcut.")
                            }
                            KeyCap(combo.displayString)
                                .opacity(isMissing ? 0.45 : 1)
                        }
                    } label: {
                        Text("Snap to Zone \(zone)")
                            .foregroundStyle(isMissing ? .secondary : .primary)
                        if isMissing { Text(missingZoneNote) }
                    }
                    .help(isMissing ? "Works again when a display uses a layout with \(zone) zones or more." : "")
                }
                LabeledContent("Zone shortcuts") {
                    Button("Edit in Layout Editor…", action: actions.editLayouts)
                }
            }
            Section {
                HStack {
                    Spacer()
                    Button("Restore Default Shortcuts") { shortcuts.restoreDefaults() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Permissions

private struct PermissionsPane: View {
    @State private var granted = AccessibilityPermission.isGranted

    var body: some View {
        Form {
            Section("Accessibility") {
                HStack(spacing: 12) {
                    Image(systemName: granted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(granted ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(granted ? "Multisway can arrange your windows" : "Multisway needs Accessibility access")
                            .font(.headline)
                        Text(granted ? "Access is granted." : "Needed to move other apps’ windows.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                if !granted {
                    HStack {
                        Spacer()
                        Button("Open Privacy Settings") { AccessibilityPermission.openSystemSettings() }
                        Button("Request Access") {
                            AccessibilityPermission.request()
                            granted = AccessibilityPermission.isGranted
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            Section("What it’s used for") {
                Label("Moving windows into zones", systemImage: "rectangle.split.2x1")
                Label("Showing the window you pick", systemImage: "square.stack")
                Label("Reading window titles for tabs", systemImage: "textformat")
                Footnote("Nothing leaves your Mac.")
            }
        }
        .formStyle(.grouped)
        .task {
            // Cheap status poll while this pane is open, so granting access updates it at once.
            while !Task.isCancelled {
                granted = AccessibilityPermission.isGranted
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

// MARK: - About

private struct AboutPane: View {
    let actions: SettingsActions

    var body: some View {
        VStack(spacing: 10) {
            Spacer().frame(height: 26)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 104, height: 104)
            Text("Multisway").font(.system(size: 26, weight: .bold))
            Text("Version \(AppInfo.version) (\(AppInfo.build))").foregroundStyle(.secondary)
            Text("Snap windows into zones, stack them,\nand switch without losing your layout.")
                .multilineTextAlignment(.center)
                .padding(.top, 4)
            HStack(spacing: 10) {
                Button("Show Welcome Screen…", action: actions.showWelcome)
                Link("multisway.com", destination: URL(string: "https://multisway.com")!)
            }
            .padding(.top, 10)
            Spacer()
            Text("Made for people who keep one window in view while they work in another.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity)
    }
}
