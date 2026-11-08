import AppKit
import SwiftUI

@MainActor
final class ZonePreview {
    private var panel: NSPanel?
    private var visibleSide: ZoneSide?

    func update(side: ZoneSide?, frame: CGRect?) {
        guard let side, let frame else {
            if visibleSide != nil { panel?.orderOut(nil) }
            visibleSide = nil
            return
        }
        guard side != visibleSide else { return }

        let window: NSPanel
        if let panel {
            window = panel
        } else {
            window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: true)
            window.level = .floating
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.transient, .ignoresCycle]
            window.isReleasedWhenClosed = false
            panel = window
        }
        window.contentView = NSHostingView(rootView: PreviewSurface(side: side))
        window.setFrame(WindowDisplay.appKitFrame(frame).insetBy(dx: 4, dy: 4), display: true)
        if visibleSide == nil { window.orderFrontRegardless() }
        visibleSide = side
    }
}

private struct PreviewSurface: View {
    let side: ZoneSide
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(Color.accentColor.opacity(0.14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.accentColor, lineWidth: contrast == .increased ? 3 : 2)
            }
            .overlay {
                Text("\(side.rawValue) Zone")
                    .font(.headline)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
            }
            .accessibilityHidden(true)
    }
}
