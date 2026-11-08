import AppKit
import Carbon
import SwiftUI

@MainActor
final class StackSwitcher: NSObject, NSWindowDelegate {
    private var panel: SwitcherPanel?
    var isVisible: Bool { panel?.isVisible == true }
    var onDismiss: (() -> Void)?

    func show(_ snapshot: StackSnapshot, onSelect: @escaping (WindowID) -> Void) {
        dismiss()
        let zone = WindowDisplay.appKitFrame(snapshot.frame)
        let width = min(368, zone.width - 20)
        let listHeight = min(CGFloat(snapshot.choices.count) * 44, 264, zone.height - 100)
        guard width >= 180, listHeight >= 88 else { return }

        let model = SwitcherSelection(snapshot: snapshot)
        let window = SwitcherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: true)
        window.title = "\(snapshot.zone.side.rawValue) Stack"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovable = false
        window.isFloatingPanel = true
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.delegate = self
        let choose: (WindowID) -> Void = { [weak self] id in
            self?.dismiss()
            onSelect(id)
        }
        window.handleKey = { [weak self] key in
            switch Int(key) {
            case kVK_UpArrow: model.move(by: -1)
            case kVK_DownArrow: model.move(by: 1)
            case kVK_Return, kVK_ANSI_KeypadEnter: choose(model.selected)
            case kVK_Escape: self?.dismiss()
            default: return false
            }
            return true
        }

        let view = SwitcherContent(snapshot: snapshot, selection: model, listHeight: listHeight, onSelect: choose)
            .frame(width: width)
            .clipShape(RoundedRectangle(cornerRadius: 13))
        let host = NSHostingView(rootView: view)
        window.contentView = host
        let height = host.fittingSize.height
        window.setFrame(CGRect(x: zone.midX - width / 2, y: zone.maxY - height - 12,
                               width: width, height: height), display: true)
        panel = window

        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animate { window.alphaValue = 0 }
        window.makeKeyAndOrderFront(nil)
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                window.animator().alphaValue = 1
            }
        }
    }

    func dismiss() {
        let previous = panel
        panel = nil
        previous?.orderOut(nil)
        if previous != nil { onDismiss?() }
    }

    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSWindow === panel { dismiss() }
    }
}

private final class SwitcherPanel: NSPanel {
    var handleKey: ((UInt16) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           handleKey?(event.keyCode) == true { return }
        super.sendEvent(event)
    }
}

@MainActor
@Observable
private final class SwitcherSelection {
    var selected: WindowID
    private let ids: [WindowID]

    init(snapshot: StackSnapshot) {
        let choices = snapshot.choices.map(\.id)
        ids = choices
        selected = snapshot.selected.flatMap { choices.contains($0) ? $0 : nil } ?? choices[0]
    }

    func move(by offset: Int) {
        guard let index = ids.firstIndex(of: selected) else { return }
        selected = ids[(index + offset + ids.count) % ids.count]
    }
}

private struct SwitcherContent: View {
    let snapshot: StackSnapshot
    let selection: SwitcherSelection
    let listHeight: CGFloat
    let onSelect: (WindowID) -> Void
    @State private var hovered: WindowID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(snapshot.zone.side.rawValue) Stack").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(snapshot.choices.count) windows").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 5)

            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(snapshot.choices) { choice in
                            row(choice).id(choice.id)
                        }
                    }
                }
                .frame(height: listHeight)
                .onAppear { scroll.scrollTo(selection.selected) }
                .onChange(of: selection.selected) { _, selected in scroll.scrollTo(selected) }
            }

            Text("↑ ↓ Navigate    ↩ Open    Esc Close")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Up and Down to navigate, Return to open, Escape to close")
                .padding(.horizontal, 5)
        }
        .padding(11)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func row(_ choice: StackChoice) -> some View {
        let highlighted = selection.selected == choice.id
        let current = snapshot.selected == choice.id
        let fill: Color = highlighted ? Color(nsColor: .unemphasizedSelectedContentBackgroundColor) :
            (hovered == choice.id ? Color(nsColor: .controlBackgroundColor) : .clear)
        return Button {
            onSelect(choice.id)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.title).lineLimit(1).truncationMode(.middle)
                    Text(choice.appName).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if current { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .padding(.horizontal, 8)
            .frame(height: 44)
            .contentShape(Rectangle())
            .background(fill, in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                if highlighted {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 1.5)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isOver in
            if isOver { hovered = choice.id }
            else if hovered == choice.id { hovered = nil }
        }
        .help(choice.title)
        .accessibilityLabel("\(choice.title), \(choice.appName)")
        .accessibilityValue(current ? "Current window" : "")
        .accessibilityAddTraits(highlighted ? .isSelected : [])
    }
}
