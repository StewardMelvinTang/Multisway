import AppKit
import SwiftUI

final class LayoutEditorPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Everything the editor changed, applied in one step when the user chooses Save.
struct LayoutEditorResult {
    var changed: [WindowLayout]
    var deleted: [String]
    var selected: String
    var zoneShortcuts: [Int: KeyCombo]
}

/// Full-screen layout editor. Nothing is applied until Save; Cancel discards everything.
/// - One layout menu switches between layouts and holds New, Duplicate, Rename, Reset and Delete.
/// - Every layout is edited in place, built-in presets included (Reset restores a preset).
/// - Drag across zones to merge them, down to a single zone. Right-click a zone, or use Split, to divide it.
/// - Each zone number has its own global snap shortcut ("Add Shortcut" assigns ⌃⌥<number>).
struct LayoutEditor: View {
    let originals: [WindowLayout]
    let canvasFrame: CGRect
    let shortcuts: ShortcutSettings
    let displays: [DisplayChoice]
    let display: String
    let switchDisplay: (String) -> Void
    let save: (LayoutEditorResult) -> Void
    let cancel: () -> Void
    @State private var layouts: [WindowLayout]
    @State private var deleted: [String] = []
    @State private var currentID: String
    @State private var zoneShortcuts: [Int: KeyCombo]
    @State private var selectedZone: String
    @State private var activeDivider: String?
    /// The zone a divider drag has snapped to a common shape, and that shape: its label is highlighted.
    @State private var snappedZone: String?
    @State private var grabOffset: CGFloat = 0
    @State private var mergeStart: String?
    @State private var mergeEnd: String?
    @State private var renaming = false
    @State private var nameDraft = ""
    @State private var nameProblem: String?
    @FocusState private var nameFocused: Bool

    init(layouts: [WindowLayout], initial: WindowLayout, canvasFrame: CGRect, shortcuts: ShortcutSettings,
         displays: [DisplayChoice] = [], display: String, switchDisplay: @escaping (String) -> Void = { _ in },
         save: @escaping (LayoutEditorResult) -> Void, cancel: @escaping () -> Void) {
        self.displays = displays
        self.display = display
        self.switchDisplay = switchDisplay
        self.originals = layouts
        self.canvasFrame = canvasFrame
        self.shortcuts = shortcuts
        self.save = save
        self.cancel = cancel
        _layouts = State(initialValue: layouts)
        _currentID = State(initialValue: initial.id)
        _zoneShortcuts = State(initialValue: shortcuts.zones)
        _selectedZone = State(initialValue: initial.zones[0].id)
    }

    private var canvas: CGRect { CGRect(origin: .zero, size: canvasFrame.size) }

    private var draft: WindowLayout {
        layouts.first { $0.id == currentID } ?? layouts[0]
    }

    private func edit(_ change: (inout WindowLayout) -> Void) {
        guard let index = layouts.firstIndex(where: { $0.id == currentID }) else { return }
        change(&layouts[index])
    }

    private func isPreset(_ id: String) -> Bool { LayoutLibrary.isPreset(id) }

    private func isModified(_ layout: WindowLayout) -> Bool {
        originals.first { $0.id == layout.id } != layout
    }

    private var canReset: Bool {
        WindowLayout.presets.first { $0.id == currentID }.map { $0 != draft } ?? false
    }

    var body: some View {
        GeometryReader { _ in
            let geometry = draft.geometry(in: canvas)
            ZStack(alignment: .topLeading) {
                ForEach(Array(geometry.zones.enumerated()), id: \.element.id) { index, zone in
                    zoneTile(zone, index: index)
                }
                mergeOverlay(geometry.zones)
                ForEach(geometry.dividers) { divider in
                    dividerHandle(divider)
                }
            }
            .frame(width: canvasFrame.width, height: canvasFrame.height)
            .coordinateSpace(name: "ZoneCanvas")
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    Text(nameProblem ?? "Drag across zones to merge them · Right-click a zone to split it · Drag the handles to resize")
                        .font(.callout)
                        .foregroundStyle(nameProblem == nil ? Color.primary : Color.orange)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                    toolbar
                }
                .padding(.horizontal, 12).padding(.bottom, 16)
            }
            .position(x: canvasFrame.midX, y: canvasFrame.midY)
        }
        .background(Color.black.opacity(0.35))
        .ignoresSafeArea()
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            if renaming {
                TextField("Layout Name", text: $nameDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                    .focused($nameFocused)
                    .onSubmit(commitRename)
                    .onExitCommand(perform: cancelRename)
                    .accessibilityLabel("Layout Name")
                Button("Done", action: commitRename)
            } else {
                if displays.count > 1 {
                    let edited = !deleted.isEmpty || layouts.contains { isModified($0) }
                    Picker("Display", selection: Binding(get: { display }, set: { switchDisplay($0) })) {
                        ForEach(displays) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(edited)
                    .help(edited ? "Save or cancel your changes before editing another display."
                          : "Each display has its own layout. Choose the display to edit.")
                }
                layoutMenu
                Menu {
                    splitActions(for: selectedZone)
                } label: {
                    Label("Split", systemImage: "rectangle.split.2x1")
                }
                .disabled(draft.zones.count >= WindowLayout.maximumZones)
                .fixedSize()
                .help("Split the selected zone. You can also right-click any zone.")
            }
            Divider().frame(height: 18)
            Button("Cancel", role: .cancel, action: cancel)
                .keyboardShortcut(renaming || shortcuts.isRecording ? nil : .cancelAction)
            Button("Save") { commit() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(renaming || shortcuts.isRecording ? nil : .defaultAction)
                .disabled(renaming)
                .help("Apply “\(draft.name)” to this display and save every change made here.")
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
        .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.2)).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
    }

    private var layoutMenu: some View {
        Menu {
            Section("Built-in") {
                ForEach(layouts.filter { isPreset($0.id) }) { layoutItem($0) }
            }
            let custom = layouts.filter { !isPreset($0.id) }
            if !custom.isEmpty {
                Section("My Layouts") {
                    ForEach(custom) { layoutItem($0) }
                }
            }
            Divider()
            Button("Rename “\(draft.name)”…", systemImage: "pencil", action: beginRename)
            Button("Duplicate “\(draft.name)”", systemImage: "plus.square.on.square", action: duplicate)
            Button("New Layout", systemImage: "plus", action: newLayout)
            if canReset {
                Button("Reset “\(draft.name)” to Default", systemImage: "arrow.uturn.backward", action: resetPreset)
            }
            if !isPreset(currentID) {
                Button("Delete “\(draft.name)”", systemImage: "trash", role: .destructive, action: deleteCurrent)
            }
        } label: {
            HStack(spacing: 7) {
                LayoutThumbnailView(layout: draft, gap: 2, corner: 2).frame(width: 24, height: 15)
                Text(draft.name + (isModified(draft) ? " (Edited)" : ""))
                    .lineLimit(1)
            }
        }
        .frame(minWidth: 190, maxWidth: 280)
        .fixedSize()
        .help("Switch layouts, or rename, duplicate, reset and delete them.")
        .accessibilityLabel("Layout: \(draft.name)")
    }

    private func layoutItem(_ layout: WindowLayout) -> some View {
        Toggle(isOn: Binding(get: { layout.id == currentID }, set: { if $0 { select(layout.id) } })) {
            Label {
                Text(layout.name + (isModified(layout) ? " (Edited)" : ""))
            } icon: {
                Image(nsImage: LayoutThumbnail.image(for: layout))
            }
        }
    }

    private func select(_ id: String) {
        guard let layout = layouts.first(where: { $0.id == id }) else { return }
        currentID = id
        selectedZone = layout.zones[0].id
    }

    private func uniqueName(_ base: String) -> String {
        func taken(_ name: String) -> Bool {
            layouts.contains { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        }
        guard taken(base) else { return base }
        var index = 2
        while taken("\(base) \(index)") { index += 1 }
        return "\(base) \(index)"
    }

    private func beginRename() {
        nameDraft = draft.name
        nameProblem = nil
        renaming = true
        nameFocused = true
    }

    private func commitRename() {
        let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            nameProblem = "Give the layout a name."
        } else if layouts.contains(where: { $0.id != currentID && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            nameProblem = "Another layout is already called “\(name)”."
        } else {
            edit { $0.name = name }
            cancelRename()
        }
    }

    private func cancelRename() {
        renaming = false
        nameProblem = nil
    }

    private func newLayout() {
        let layout = WindowLayout(id: UUID().uuidString, name: uniqueName("New Layout"), root: .zone("main"))
        layouts.append(layout)
        select(layout.id)
        beginRename()
    }

    private func duplicate() {
        let layout = WindowLayout(id: UUID().uuidString, name: uniqueName("\(draft.name) Copy"), root: draft.root)
        layouts.append(layout)
        select(layout.id)
        beginRename()
    }

    private func resetPreset() {
        guard let preset = WindowLayout.presets.first(where: { $0.id == currentID }) else { return }
        // Keep the built-in name unless another layout took it meanwhile.
        var restored = preset
        if layouts.contains(where: { $0.id != preset.id && $0.name.localizedCaseInsensitiveCompare(preset.name) == .orderedSame }) {
            restored.name = draft.name
        }
        edit { $0 = restored }
        selectedZone = restored.zones[0].id
    }

    private func deleteCurrent() {
        guard !isPreset(currentID), layouts.count > 1 else { return }
        let id = currentID
        layouts.removeAll { $0.id == id }
        if originals.contains(where: { $0.id == id }) { deleted.append(id) }
        select(layouts[0].id)
    }

    private func commit() {
        let changed = layouts.filter { isModified($0) && $0.isValid }
        save(LayoutEditorResult(changed: changed, deleted: deleted, selected: currentID,
                                zoneShortcuts: zoneShortcuts.filter { (1...WindowLayout.maximumZones).contains($0.key) }))
    }

    private func splitActions(for zone: String) -> some View {
        ForEach(SplitAxis.allCases, id: \.self) { axis in
            Button {
                selectedZone = zone
                edit { $0.root = $0.root.replacingZone(zone, axis: axis) }
            } label: {
                Label("Split \(axis.name)", systemImage: axis == .columns ? "rectangle.split.2x1" : "rectangle.split.1x2")
            }
        }
    }

    // MARK: Zones

    private func zoneTile(_ zone: WindowLayout.Zone, index: Int) -> some View {
        let selected = selectedZone == zone.id
        let shape = RoundedRectangle(cornerRadius: 9)
        let number = index + 1
        return shape.fill(selected ? Color.accentColor.opacity(0.20) : Color.white.opacity(0.06))
            .overlay {
                shape.strokeBorder(selected ? Color.accentColor : Color.white.opacity(0.45), lineWidth: selected ? 2 : 1)
            }
            .overlay {
                VStack(spacing: 8) {
                    Text("\(number)")
                        .font(.title2.bold().monospacedDigit())
                        .frame(minWidth: 32, minHeight: 32)
                        .background(.regularMaterial, in: Circle())
                    zoneSize(zone)
                    zoneShortcut(number)
                }
            }
            .contentShape(Rectangle())
            .frame(width: max(0, zone.frame.width - 6), height: max(0, zone.frame.height - 6))
            .onTapGesture { selectedZone = zone.id }
            .gesture(mergeGesture)
            .contextMenu {
                if draft.zones.count < WindowLayout.maximumZones {
                    splitActions(for: zone.id)
                }
            }
            .position(x: zone.frame.midX, y: zone.frame.midY)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Zone \(number), \(zone.title)")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The size a window gets in this zone, in points (as System Settings → Displays lists a display's resolution),
    /// and its shape. The editor's canvas is the display's usable area at its real size, so a zone's frame here is the
    /// window's frame there. Highlighted while a divider drag holds the zone at a common shape.
    private func zoneSize(_ zone: WindowLayout.Zone) -> some View {
        let snapped = snappedZone == zone.id
        return HStack(spacing: 6) {
            Text(ZoneShapes.sizeLabel(zone.frame.size))
            Text(ZoneShapes.ratioLabel(for: zone.frame.size))
                .fontWeight(snapped ? .semibold : .regular)
                .foregroundStyle(snapped ? Color.accentColor : .secondary)
        }
        .font(.callout.monospacedDigit())
        .padding(.horizontal, 9).padding(.vertical, 3)
        .background(.thinMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(snapped ? Color.accentColor : Color.clear, lineWidth: 1.5) }
        .animation(MotionPreference.reduce ? nil : .easeOut(duration: 0.12), value: snapped)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Int(zone.frame.width.rounded())) by \(Int(zone.frame.height.rounded())) points, \(ZoneShapes.ratioLabel(for: zone.frame.size))")
    }

    @ViewBuilder
    private func zoneShortcut(_ number: Int) -> some View {
        if let combo = zoneShortcuts[number] {
            ShortcutRecorder(combo: combo, onRecord: { recorded in
                if let owner = shortcuts.owner(of: recorded, excluding: .snapZone(number), zones: zoneShortcuts) {
                    return "Already used by \(owner.title)."
                }
                zoneShortcuts[number] = recorded
                return nil
            }, onClear: {
                zoneShortcuts[number] = nil
            }, onRecordingChange: { shortcuts.isRecording = $0 })
            .padding(6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
        } else {
            Button {
                zoneShortcuts[number] = shortcuts.defaultCombo(forZone: number, zones: zoneShortcuts)
            } label: {
                Label("Add Shortcut", systemImage: "keyboard")
                    .font(.callout)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 15))
                    .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(Color.white.opacity(0.18)) }
                    .contentShape(RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .help("Assigns ⌃⌥\(number) when it is free. Click the shortcut afterwards to record a different one.")
        }
    }

    // MARK: Merge

    private var mergeGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("ZoneCanvas"))
            .onChanged { value in
                mergeStart = mergeStart ?? draft.zone(at: value.startLocation, in: canvas)?.id
                mergeEnd = draft.zone(at: value.location, in: canvas)?.id
            }
            .onEnded { _ in
                defer { mergeStart = nil; mergeEnd = nil }
                guard let start = mergeStart, let end = mergeEnd,
                      let merged = draft.root.merging(start, end) else { return }
                edit { $0.root = merged }
                selectedZone = start
            }
    }

    @ViewBuilder
    private func mergeOverlay(_ zones: [WindowLayout.Zone]) -> some View {
        if let start = mergeStart, let end = mergeEnd, let group = draft.root.mergeGroup(start, end) {
            let rect = zones.filter { group.contains($0.id) }.map(\.frame).reduce(CGRect.null) { $0.union($1) }
            let shape = RoundedRectangle(cornerRadius: 11)
            shape.fill(Color.accentColor.opacity(0.22))
                .overlay { shape.strokeBorder(Color.accentColor, lineWidth: 3) }
                .overlay {
                    Text(group.count == zones.count ? "Release to merge everything into one zone"
                         : "Release to merge \(group.count) zones")
                        .font(.headline)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                }
                .frame(width: max(0, rect.width - 4), height: max(0, rect.height - 4))
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(false)
                .animation(MotionPreference.reduce ? nil : .easeOut(duration: 0.12), value: group)
        }
    }

    // MARK: Dividers

    private func dividerHandle(_ divider: WindowLayout.Divider) -> some View {
        let vertical = divider.axis == .columns
        return Color.clear
            .frame(width: vertical ? 22 : divider.bounds.width, height: vertical ? divider.bounds.height : 22)
            .overlay {
                Capsule()
                    .fill(activeDivider == divider.id ? Color.accentColor : Color.white.opacity(0.9))
                    .frame(width: vertical ? 5 : 28, height: vertical ? 28 : 5)
                    .shadow(color: .black.opacity(0.45), radius: 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("ZoneCanvas"))
                .onChanged { value in
                    if activeDivider != divider.id {
                        let start = vertical ? value.startLocation.x : value.startLocation.y
                        grabOffset = start - divider.coordinate
                        activeDivider = divider.id
                    }
                    var point = value.location
                    if vertical { point.x -= grabOffset } else { point.y -= grabOffset }
                    var fraction = divider.axis.fraction(at: point, in: divider.bounds)
                    // Snap zones to common shapes: the nearest shape within a few points wins, from the pointer alone.
                    snappedZone = nil
                    if ZoneShapePreference.snaps,
                       let snap = ZoneShapes.snap(proposed: fraction, current: divider.fraction,
                                                  length: vertical ? divider.bounds.width : divider.bounds.height, columns: vertical,
                                                  neighbours: draft.neighbours(of: divider, in: canvas)) {
                        fraction = snap.fraction
                        snappedZone = snap.zone
                    }
                    edit { $0.root = $0.root.resizing(divider.id, to: fraction) }
                }
                .onEnded { _ in
                    activeDivider = nil
                    snappedZone = nil
                })
            .position(x: vertical ? divider.coordinate : divider.bounds.midX,
                      y: vertical ? divider.bounds.midY : divider.coordinate)
            .accessibilityLabel(vertical ? "Vertical Divider" : "Horizontal Divider")
            .accessibilityValue(divider.fraction.formatted(.percent.precision(.fractionLength(0))))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: edit { $0.root = $0.root.resizing(divider.id, to: divider.fraction + 0.01) }
                case .decrement: edit { $0.root = $0.root.resizing(divider.id, to: divider.fraction - 0.01) }
                @unknown default: break
                }
            }
    }
}
