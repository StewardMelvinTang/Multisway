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
    var editLayouts: () -> Void = {}
    var reset: () -> Void = {}
    var maximizedWindowsChanged: () -> Void = {}
}

struct SettingsView: View {
    /// 837 × 594: the earlier 761 × 540, ×1.1 each way (rounded to whole points). The window isn't resizable, so this
    /// is its minimum size too.
    static let windowSize = CGSize(width: 837, height: 594)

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
                    .padding(.top, 20)
                    .padding(.bottom, 6)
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
        VStack(alignment: .leading, spacing: 3) {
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
                    .padding(.vertical, 6)
                    .background(selected ? Color.primary.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
            Button {
                model.pane = .about
            } label: {
                HStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Multisway").font(.system(size: 12, weight: .semibold))
                        Text("Version \(AppInfo.version)").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("About Multisway")
            .accessibilityLabel("About Multisway, version \(AppInfo.version)")
            .padding(.horizontal, 8)
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 12)
        .padding(.top, 48)
        .frame(width: 236)
        .frame(maxHeight: .infinity)
        // Only the sidebar has a surface of its own. The content column paints nothing, so its title strip and
        // the form below it both show the window's own background and can never differ from each other.
        // The mouse goes past it, so the window can be dragged there.
        .background { SidebarMaterial().allowsHitTesting(false) }
    }
}

/// What macOS puts behind a sidebar: frosted glass, through which the colors behind the window shine. While another window is
/// in use it is plainer, as in the Finder.
private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.state = context.environment.controlActiveState == .inactive ? .inactive : .active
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

/// A section's title with a picture above it. As part of the header, the picture stands on the window itself, not on a card.
private struct PictureHeader<Picture: View>: View {
    let title: String
    @ViewBuilder let picture: () -> Picture

    init(_ title: String, @ViewBuilder picture: @escaping () -> Picture) {
        self.title = title
        self.picture = picture
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // VoiceOver would take the first of the two for the heading.
            picture().accessibilityRemoveTraits(.isHeader)
            Text(title).accessibilityAddTraits(.isHeader)
        }
    }
}

struct Footnote: View {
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
            Section("App") {
                Toggle("Open at login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                if loginNeedsApproval {
                    HStack {
                        Footnote("Allow Multisway in Login Items to finish.")
                        Spacer()
                        Button("Open Login Items") { LaunchAtLogin.openSystemSettings() }
                    }
                }
                if let loginError { Footnote(loginError) }
                Toggle("Show in menu bar", isOn: $showMenuBarIcon)
                Footnote("When hidden, open Multisway again to get back here.")
            }
            if SoftwareUpdate.shared.isAvailable { UpdatesSection() }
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

/// Shown only in builds with Sparkle (Debug and Release). Reads and writes through `SoftwareUpdate`,
/// the same object as the menu bar item's Check for Updates….
private struct UpdatesSection: View {
    @ObservedObject private var updater = SoftwareUpdate.shared

    var body: some View {
        Section("Updates") {
            Toggle("Automatically check for updates", isOn: $updater.automaticallyChecksForUpdates)
                .disabled(!updater.isRunning)
            // Without automatic checks Sparkle installs nothing by itself either.
            ExplainedToggle("Install updates automatically", isOn: $updater.automaticallyInstallsUpdates,
                            help: "New versions are installed when Multisway quits.")
                .disabled(!updater.automaticallyChecksForUpdates)
            LabeledContent("Version \(AppInfo.version) (\(AppInfo.build))") {
                Button("Check Now") { updater.checkForUpdates(nil) }
                    .disabled(!updater.canCheckForUpdates)
            }
            if let reason = updater.unavailableReason { Footnote(reason) }
        }
    }
}

// MARK: - Appearance

private struct AppearancePane: View {
    let actions: SettingsActions
    @AppStorage(AppAppearance.key) private var appearance = AppAppearance.system
    @AppStorage(HighlightPreference.styleKey) private var highlight = HighlightPreference.Style.accent
    @AppStorage(HighlightPreference.fillKey) private var fill = HighlightPreference.defaultFill
    @AppStorage(HighlightPreference.labelKey) private var showLabel = true

    private var color: Color { highlight == .accent ? .accentColor : Color(nsColor: .systemGray) }

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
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
                        Picker("Color", selection: $highlight) {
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
                Footnote("The zone highlight shows while you drag a window with ⇧ held. Motion follows Reduce Motion in System Settings → Accessibility → Display.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: appearance) { _, value in actions.appearanceChanged(value) }
        .onChange(of: highlight) { _, _ in actions.highlightChanged() }
        .onChange(of: fill) { _, _ in actions.highlightChanged() }
        .onChange(of: showLabel) { _, _ in actions.highlightChanged() }
    }
}

// MARK: - Layouts

private struct LayoutsPane: View {
    let model: SettingsModel
    let actions: SettingsActions
    private let columns = Array(repeating: GridItem(.fixed(108), spacing: 10), count: 4)
    @AppStorage(ZoneShapePreference.snapKey) private var snapShapes = true

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: columns, alignment: .center, spacing: 14) {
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
                .padding(.vertical, 10)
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
            Section("Layout Editor") {
                Toggle(isOn: $snapShapes) {
                    Text("Snap zones to common shapes")
                    Text("When you resize zones in the layout editor, they snap to shapes like 16:9 and 4:3.")
                }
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
    @AppStorage(MaximizedWindowsPreference.stackKey) private var stackMaximized = false
    @AppStorage(RestoreStacksPreference.key) private var restoreStacks = true
    @AppStorage(BadgePreference.key) private var showBadges = true
    @AppStorage(StackAppearance.sizeKey) private var pillSize = 1.0
    @AppStorage(StackBackground.key) private var background = StackBackground.standard.rawValue
    @AppStorage(StackAppearance.opacityKey) private var pillOpacity = StackAppearance.defaultOpacity
    @AppStorage(StackAppearance.hoverSpeedKey) private var hoverSpeed = 1.0
    @AppStorage(AlwaysShowPillsPreference.key) private var alwaysShow = true
    @AppStorage(StackStylePreference.key) private var stackStyle = StackStyle.pill
    @AppStorage(CloseButtonsPreference.key) private var closeButtons = CloseButtonsPreference.Mode.hover.rawValue
    @AppStorage(TabDragPreference.key) private var dragTabs = true
    @AppStorage(SoundBadgePreference.key) private var soundBadge = true
    @AppStorage(StackAppearance.tabBarOpacityKey) private var tabBarOpacity = StackAppearance.tabBarOpacity
    @AppStorage(PillPositionPreference.key) private var pillPosition = StackPillPlacement.Position.center.rawValue
    @AppStorage(PillOffsetPreference.key) private var pillOffset = PillOffsetPreference.standard
    @AppStorage(TabLabelAlignmentPreference.key) private var tabLabelAlignment = StackPillPlacement.Position.center.rawValue

    var body: some View {
        Form {
            Section {
                Picker("Style", selection: $stackStyle) {
                    ForEach(StackStyle.allCases, id: \.self) { style in Text(style.label).tag(style) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                PictureHeader("Style") { StackPicture(style: stackStyle) }
            }
            Section("Behavior") {
                Toggle("Restore stacks on launch", isOn: $restoreStacks)
                ExplainedToggle("Stack windows that already fill a zone", isOn: $autoJoinStacks,
                                help: "If a window already fits a zone exactly, it joins that stack. You don’t have to drag it there.")
                ExplainedToggle("Stack maximized windows", isOn: $stackMaximized,
                                help: "Maximized windows share one stack, so you can switch between them with tabs.")
                ExplainedToggle("Drag tabs to other zones", isOn: $dragTabs,
                                help: "Drag a tab to another zone to move its window. Pull it away from the tabs for a floating window.")
            }
            Section("Tabs") {
                Picker("Close buttons", selection: $closeButtons) {
                    ForEach(CloseButtonsPreference.Mode.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                }
                LabeledContent {
                    HStack(spacing: 16) {
                        Toggle("Unread", isOn: $showBadges)
                        Toggle("Sound", isOn: $soundBadge)
                    }
                    .toggleStyle(.checkbox)
                    .disabled(stackStyle == .pill && !showAutomaticStackBar)
                } label: {
                    ExplainedLabel("Badges", help: "Unread shows a red dot when an app has a badge in the Dock. Sound shows a speaker while an app is playing.")
                }
            }
            if stackStyle == .pill {
                Section {
                    Toggle("Show tabs", isOn: $showAutomaticStackBar)
                    ExplainedToggle("Show tabs on every stack", isOn: $alwaysShow, help: "When this is off, only the stack you’re using shows tabs.")
                        .disabled(!showAutomaticStackBar)
                    Picker(selection: $pillPosition) {
                        ForEach(StackPillPlacement.Position.allCases, id: \.self) { Text($0.placeLabel).tag($0.rawValue) }
                    } label: {
                        ExplainedLabel("Position", help: "Left and Right turn the pill upright at that side of its zone. You can still drag one elsewhere.")
                    }
                    .pickerStyle(.segmented)
                    pointSlider("Offset", help: "How far the pill stays from the top of its zone, or from the side when it is upright.",
                                value: $pillOffset, in: PillOffsetPreference.range)
                    percentSlider("Size", value: $pillSize, in: StackAppearance.sizeRange)
                    backgroundPicker
                    percentSlider("Opacity", value: $pillOpacity, in: StackAppearance.opacityRange)
                    Picker("Hover animation", selection: $hoverSpeed) {
                        Text("Relaxed").tag(1.4)
                        Text("Standard").tag(1.0)
                        Text("Quick").tag(0.65)
                        Text("Instant").tag(0.4)
                    }
                } header: {
                    PictureHeader("Pill") { PillPicture() }
                }
            } else {
                Section("Tab Bar") {
                    Picker("Tab label alignment", selection: $tabLabelAlignment) {
                        ForEach(StackPillPlacement.Position.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    backgroundPicker
                    percentSlider("Opacity", value: $tabBarOpacity, in: StackAppearance.opacityRange)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: showAutomaticStackBar) { _, _ in actions.stackBarChanged() }
        .onChange(of: autoJoinStacks) { _, _ in actions.autoJoinChanged() }
        .onChange(of: stackMaximized) { _, _ in actions.maximizedWindowsChanged() }
        .onChange(of: showBadges) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: soundBadge) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: closeButtons) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: pillSize) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: background) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: pillOpacity) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: tabBarOpacity) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: pillPosition) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: pillOffset) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: tabLabelAlignment) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: hoverSpeed) { _, _ in actions.stackAppearanceChanged() }
        .onChange(of: alwaysShow) { _, _ in actions.pillModeChanged() }
        .onChange(of: stackStyle) { _, _ in actions.stackStyleChanged() }
    }

    /// One choice for the pill and the tab bar.
    private var backgroundPicker: some View {
        Picker("Background", selection: Binding(get: { StackBackground.effective(background) }, set: { background = $0.rawValue })) {
            ForEach(StackBackground.available, id: \.self) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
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

    /// A slider in whole points. It has too many steps to mark each of them.
    func pointSlider(_ title: String, help: String, value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        LabeledContent {
            Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.rounded() }), in: range) { Text(title) }
                .labelsHidden()
                .accessibilityValue("\(Int(value.wrappedValue)) points")
            Text("\(Int(value.wrappedValue)) pt")
                .monospacedDigit()
                .frame(width: 45, alignment: .trailing)
        } label: {
            ExplainedLabel(title, help: help)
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
            Section {
                Toggle("Restore size when dragged out", isOn: $restoreSize)
                Footnote("Hold ⇧ while you drag a window to snap it into a zone. Add ⌘ to cover several zones. Press Esc to cancel.")
            } header: {
                PictureHeader("Snapping") { SnapPicture() }
            }
            MaximizingSection(actions: actions)
            Section("Move and Resize from Anywhere") {
                Toggle("Move by dragging anywhere", isOn: $pointerMoveEnabled)
                Toggle("Resize by right-dragging", isOn: $pointerResizeEnabled)
                HoldKeysRow(chord: $pointerMoveChord)
                    .disabled(!pointerMoveEnabled && !pointerResizeEnabled)
                Footnote("Hold the keys, then drag inside a window. Escape cancels.")
            }
            AppExceptionsSection()
            if MacTiling.available { MacTilingSection() }
        }
        .formStyle(.grouped)
        .onChange(of: pointerMoveEnabled) { _, _ in actions.pointerMoveChanged() }
        .onChange(of: pointerMoveChord) { _, _ in actions.pointerMoveChanged() }
        .onChange(of: pointerResizeEnabled) { _, _ in actions.pointerMoveChanged() }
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

/// Apps Multisway leaves alone, one row each, with a checkbox for each way it can leave them alone.
private struct AppExceptionsSection: View {
    @State private var entries = AppExceptions.load()

    var body: some View {
        Section {
            if entries.isEmpty {
                Text("No apps yet.").foregroundStyle(.secondary)
            }
            ForEach($entries) { $entry in
                AppRow(bundleID: entry.bundleID, name: entry.name, remove: {
                    entries.removeAll { $0.bundleID == entry.bundleID }
                }) { EmptyView() }
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Don’t snap", isOn: $entry.noSnapping)
                    Toggle("Don’t add to stacks automatically", isOn: Binding(
                        get: { entry.noAutoJoin || entry.noSnapping },
                        set: { entry.noAutoJoin = $0 }))
                        .disabled(entry.noSnapping)
                    Toggle("Don’t move or resize from anywhere", isOn: $entry.noPointer)
                }
                .toggleStyle(.checkbox)
                .padding(.leading, 30)
            }
            AddAppMenu(listed: Set(entries.map(\.bundleID))) { bundleID, name in
                entries.append(AppException(bundleID: bundleID, name: name, noSnapping: true, noAutoJoin: true))
            }
        } header: {
            Text("App Exceptions")
        } footer: {
            Footnote("An app that isn’t snapped is never added to a stack automatically either.")
        }
        .onChange(of: entries) { _, value in AppExceptions.save(value) }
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
                Button("Choose…") { MainLoop.openAlert(choose) }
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
            // The field is a little higher than a row's text. This keeps the row as high as any other.
            .padding(.vertical, -3)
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
    @State private var access = WindowAccess.current
    private let text = PermissionText.current

    var body: some View {
        Form {
            Section(text.page) {
                HStack(spacing: 12) {
                    Image(systemName: access == .all ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(access == .all ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text.title(access))
                            .font(.headline)
                        Text(text.detail(access))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                if access != .all {
                    HStack {
                        Text("A small guide shows you each click.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Open System Settings") { PermissionGuideWindow.shared.open() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            Section("What it’s used for") {
                Label("Moving windows into zones", systemImage: "rectangle.split.2x1")
                Label("Showing the window you pick", systemImage: "square.stack")
                Label("Reading window titles for tabs", systemImage: "textformat")
                Footnote("What Multisway reads stays on this Mac.")
            }
        }
        .formStyle(.grouped)
        .task {
            // Cheap status poll while this pane is open, so granting access updates it at once.
            while !Task.isCancelled {
                access = .current
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
