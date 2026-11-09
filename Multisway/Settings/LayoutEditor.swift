import AppKit
import SwiftUI

final class LayoutEditorPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

struct LayoutEditor: View {
    let templates: [WindowLayout]
    let canvasFrame: CGRect
    let save: (WindowLayout) -> Void
    let cancel: () -> Void
    @State private var templateID: String
    @State private var draft: WindowLayout
    @State private var selectedZone: String
    @State private var activeDivider: String?
    @State private var grabOffset: CGFloat = 0

    init(templates: [WindowLayout], initial: WindowLayout, canvasFrame: CGRect,
         save: @escaping (WindowLayout) -> Void, cancel: @escaping () -> Void) {
        self.templates = templates
        self.canvasFrame = canvasFrame
        self.save = save
        self.cancel = cancel
        _templateID = State(initialValue: initial.id)
        _draft = State(initialValue: Self.editingCopy(of: initial))
        _selectedZone = State(initialValue: initial.zones[0].id)
    }

    private var nameIsTaken: Bool {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return templates.contains { $0.id != draft.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    var body: some View {
        GeometryReader { _ in
            let geometry = draft.geometry(in: CGRect(origin: .zero, size: canvasFrame.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(geometry.zones.enumerated()), id: \.element.id) { index, zone in
                    zoneTile(zone, index: index)
                }
                ForEach(geometry.dividers) { divider in
                    dividerHandle(divider)
                }
            }
            .frame(width: canvasFrame.width, height: canvasFrame.height)
            .coordinateSpace(name: "ZoneCanvas")
            .overlay(alignment: .bottom) {
                toolbar.padding(.horizontal, 12).padding(.bottom, 16)
            }
            .position(x: canvasFrame.midX, y: canvasFrame.midY)
        }
        .background(Color.black.opacity(0.35))
        .ignoresSafeArea()
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("Layout", selection: $templateID) {
                ForEach(templates) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            .frame(width: 156)
            .onChange(of: templateID) { _, id in
                guard let template = templates.first(where: { $0.id == id }) else { return }
                draft = Self.editingCopy(of: template)
                selectedZone = draft.zones[0].id
            }

            TextField("Layout Name", text: $draft.name)
                .textFieldStyle(.roundedBorder)
                .frame(width: 124)
                .accessibilityLabel("Layout Name")
                .help(nameIsTaken ? "This layout name is already in use." : "Layout Name")
            Menu("Split") { splitActions(for: selectedZone) }
                .disabled(draft.zones.count >= WindowLayout.maximumZones)
                .fixedSize()
            Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
            Button("Save and Apply") {
                draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                save(draft)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!draft.isValid || nameIsTaken)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
        .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.2)).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
    }

    private func splitActions(for zone: String) -> some View {
        ForEach(SplitAxis.allCases, id: \.self) { axis in
            Button("Split \(axis.name)") {
                selectedZone = zone
                draft.root = draft.root.replacingZone(zone, axis: axis)
            }
        }
    }

    private func zoneTile(_ zone: WindowLayout.Zone, index: Int) -> some View {
        let selected = selectedZone == zone.id
        let shape = RoundedRectangle(cornerRadius: 9)
        return Button {
            selectedZone = zone.id
        } label: {
            shape.fill(selected ? Color.accentColor.opacity(0.20) : Color.white.opacity(0.06))
                .overlay {
                    shape.strokeBorder(selected ? Color.accentColor : Color.white.opacity(0.45),
                                       lineWidth: selected ? 2 : 1)
                }
                .overlay {
                    Text("\(index + 1)")
                        .font(.title2.bold().monospacedDigit())
                        .frame(minWidth: 32, minHeight: 32)
                        .background(.regularMaterial, in: Circle())
                        .allowsHitTesting(false)
                }
                .clipped()
        }
        .buttonStyle(.plain)
        .frame(width: max(0, zone.frame.width - 6), height: max(0, zone.frame.height - 6))
        .contextMenu {
            if draft.zones.count < WindowLayout.maximumZones {
                splitActions(for: zone.id)
            }
        }
        .position(x: zone.frame.midX, y: zone.frame.midY)
        .accessibilityLabel("Zone \(index + 1), \(zone.title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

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
                    draft.root = draft.root.resizing(divider.id, to: divider.axis.fraction(at: point, in: divider.bounds))
                }
                .onEnded { _ in activeDivider = nil })
            .position(x: vertical ? divider.coordinate : divider.bounds.midX,
                      y: vertical ? divider.bounds.midY : divider.coordinate)
            .accessibilityLabel(vertical ? "Vertical Divider" : "Horizontal Divider")
            .accessibilityValue(divider.fraction.formatted(.percent.precision(.fractionLength(0))))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: draft.root = draft.root.resizing(divider.id, to: divider.fraction + 0.01)
                case .decrement: draft.root = draft.root.resizing(divider.id, to: divider.fraction - 0.01)
                @unknown default: break
                }
            }
    }

    private static func editingCopy(of layout: WindowLayout) -> WindowLayout {
        if WindowLayout.presets.contains(where: { $0.id == layout.id }) {
            return WindowLayout(id: UUID().uuidString, name: "", root: layout.root)
        }
        return layout
    }
}
