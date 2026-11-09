import AppKit
import SwiftUI

enum StackAppearance {
    static let sizeKey = "stackPillSize"
    static let opacityKey = "stackPillOpacity"
    static let sizeRange = 0.8...1.35
    static let opacityRange = 0.20...1.0
    static let defaultOpacity = 0.85

    static func limit(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

enum AppAppearance: String, CaseIterable {
    case system, light, dark

    static let key = "appAppearance"

    static var current: Self {
        UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }

    var label: String {
        switch self {
        case .system: "Follow System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var native: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum MotionPreference {
    static let key = "reduceMotion"

    static var reduce: Bool {
        UserDefaults.standard.bool(forKey: key) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

struct SettingsView: View {
    let shortcuts: ShortcutSettings
    let stackBarChanged: () -> Void
    let stackAppearanceChanged: () -> Void
    let pointerMoveChanged: () -> Void
    let appearanceChanged: (AppAppearance) -> Void
    @AppStorage(AppAppearance.key) private var appearance = AppAppearance.system
    @AppStorage(PointerMoveChord.enabledKey) private var pointerMoveEnabled = false
    @AppStorage(PointerMoveChord.chordKey) private var pointerMoveChord = PointerMoveChord.defaultChord
    @AppStorage("showAutomaticStackBar") private var showAutomaticStackBar = true
    @AppStorage(StackAppearance.sizeKey) private var pillSize = 1.0
    @AppStorage(StackAppearance.opacityKey) private var pillOpacity = StackAppearance.defaultOpacity
    @AppStorage(MotionPreference.key) private var reduceMotion = false
    @State private var hasAccessibility = false

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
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
                LabeledContent("Pill Size") {
                    Slider(value: $pillSize, in: StackAppearance.sizeRange, step: 0.05) {
                        Text("Pill Size")
                    }
                    Text(pillSize, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .frame(width: 45, alignment: .trailing)
                }
                LabeledContent("Pill Opacity") {
                    Slider(value: $pillOpacity, in: StackAppearance.opacityRange, step: 0.05) {
                        Text("Pill Opacity")
                    }
                    Text(pillOpacity, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .frame(width: 45, alignment: .trailing)
                }
                Toggle("Reduce Motion", isOn: $reduceMotion)
                Text("Applies to Multisway animations. The macOS Reduce Motion setting also applies.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Window Movement") {
                Toggle("Move windows from anywhere", isOn: $pointerMoveEnabled)
                Picker("Hold to Move", selection: $pointerMoveChord) {
                    ForEach(PointerMoveChord.allCases) { chord in Text(chord.label).tag(chord) }
                }
                .disabled(!pointerMoveEnabled)
                Text("Hold the shortcut before pressing the left mouse button. Press Return while holding Shift to snap to the highlighted zone, or Escape to cancel the move.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
        .frame(width: 465, height: 640)
        .onChange(of: appearance) { _, value in appearanceChanged(value) }
        .onChange(of: pointerMoveEnabled) { _, _ in pointerMoveChanged() }
        .onChange(of: pointerMoveChord) { _, _ in pointerMoveChanged() }
        .onChange(of: showAutomaticStackBar) { _, _ in stackBarChanged() }
        .onChange(of: pillSize) { _, _ in stackAppearanceChanged() }
        .onChange(of: pillOpacity) { _, _ in stackAppearanceChanged() }
        .onChange(of: reduceMotion) { _, _ in stackAppearanceChanged() }
        .onAppear(perform: refreshPermission)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermission()
        }
    }

    private func refreshPermission() {
        hasAccessibility = AccessibilityPermission.isGranted
    }
}
