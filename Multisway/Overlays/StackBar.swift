import AppKit
import SwiftUI

@MainActor
final class StackBar {
    private let model = StackBarModel()
    private var panel: NSPanel?
    private var onSelect: ((WindowID) -> Void)?

    func update(_ snapshot: StackSnapshot?, onSelect: @escaping (WindowID) -> Void) {
        guard let snapshot else { hide(); return }
        self.onSelect = onSelect
        if model.snapshot?.zone != snapshot.zone { model.expanded = false }
        guard snapshot != model.snapshot || panel?.isVisible != true else { return }
        model.snapshot = snapshot

        let window: NSPanel
        if let panel {
            window = panel
        } else {
            window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: true)
            window.title = "Window Stack"
            window.level = .floating
            window.isFloatingPanel = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.ignoresMouseEvents = false
            window.acceptsMouseMovedEvents = true
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
            window.isReleasedWhenClosed = false
            window.contentView = StackBarHost(rootView: StackBarContent(model: model, onHover: { [weak self] over in
                self?.setExpanded(over)
            }, onSelect: { [weak self] id in
                self?.onSelect?(id)
            }))
            panel = window
        }
        layoutPanel()
        if model.snapshot != nil && !window.isVisible {
            let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            window.alphaValue = animate ? 0 : 1
            window.orderFrontRegardless()
            if animate {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.12
                    window.animator().alphaValue = 1
                }
            }
        }
    }

    func hideIfUnrelated(to pid: pid_t?) {
        if model.snapshot?.choices.contains(where: { $0.pid == pid }) == false { hide() }
    }

    func hide() {
        if panel?.isVisible == true { panel?.orderOut(nil) }
        model.snapshot = nil
        model.expanded = false
        onSelect = nil
    }

    private func setExpanded(_ expanded: Bool) {
        guard model.snapshot != nil, model.expanded != expanded else { return }
        model.expanded = expanded
        layoutPanel()
    }

    private func layoutPanel() {
        guard let panel, let snapshot = model.snapshot else { return }
        let zone = WindowDisplay.appKitFrame(snapshot.frame)
        let tabWidth: CGFloat = model.expanded ? 140 : 30
        let width = min(zone.width - 16, CGFloat(snapshot.choices.count) * tabWidth + 8)
        guard width >= 38, zone.height >= 48 else { hide(); return }
        model.tabWidth = tabWidth
        model.width = width
        let height: CGFloat = 34
        panel.setFrame(CGRect(x: zone.midX - width / 2, y: zone.maxY - height - 8,
                              width: width, height: height), display: true)
    }
}

private final class StackBarHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
@Observable
private final class StackBarModel {
    var snapshot: StackSnapshot?
    var expanded = false
    var width: CGFloat = 0
    var tabWidth: CGFloat = 30
}

private struct StackBarContent: View {
    let model: StackBarModel
    let onHover: (Bool) -> Void
    let onSelect: (WindowID) -> Void
    @State private var hovered: WindowID?

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(model.snapshot?.choices ?? []) { choice in
                        tab(choice).id(choice.id)
                    }
                }
                .padding(.horizontal, 4)
            }
            .scrollIndicators(.hidden)
            .onChange(of: model.snapshot?.selected, initial: true) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
        .frame(width: model.width, height: 34)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.5))
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .onHover(perform: onHover)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Window Stack")
    }

    private func tab(_ choice: StackChoice) -> some View {
        let selected = choice.id == model.snapshot?.selected
        return Button {
            onSelect(choice.id)
        } label: {
            HStack(spacing: 6) {
                if let icon = NSRunningApplication(processIdentifier: choice.pid)?.icon {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                } else {
                    Image(systemName: "macwindow").frame(width: 16, height: 16)
                }
                if model.expanded {
                    Text(choice.title)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, model.expanded ? 8 : 0)
            .frame(width: model.tabWidth - 4, height: 28)
            .background {
                if selected || hovered == choice.id {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(selected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.07))
                }
            }
            .overlay(alignment: .bottom) {
                if selected {
                    Capsule().fill(Color.accentColor).frame(width: 12, height: 2).padding(.bottom, 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: model.tabWidth)
        .onHover { inside in
            if inside { hovered = choice.id }
            else if hovered == choice.id { hovered = nil }
        }
        .help(choice.title)
        .accessibilityLabel("\(choice.title), \(choice.appName)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
