import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class ZonePreview {
    /// The shortcut that snaps to a zone, shown beside its name.
    private let shortcut: (SnapRegion) -> String?
    private var panels: [ZoneID: NSPanel] = [:]
    private var fades: [ZoneID: UUID] = [:]
    private var visibleSide: ZoneID?
    private var purge: DispatchWorkItem?

    init(shortcut: @escaping (SnapRegion) -> String?) {
        self.shortcut = shortcut
    }

    func update(_ region: SnapRegion?) {
        let side = region?.id
        guard side != visibleSide else { return }
        // Panels are cached while a drag moves between zones, then released shortly after it ends,
        // so an idle Multisway holds no zone-sized windows.
        purge?.cancel()
        purge = nil
        if side == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.visibleSide == nil else { return }
                self.clear()
            }
            purge = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
        }
        let animate = !MotionPreference.reduce
        if let old = visibleSide { fadeOut(old, animate: animate) }
        visibleSide = side
        guard let side, let region else { return }
        fades[side] = nil

        let window: NSPanel
        if let panel = panels[side] {
            window = panel
        } else {
            window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: true)
            // One level above the stack pills and tab bars (`.floating`), which stay visible underneath.
            window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.transient, .ignoresCycle]
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: PreviewSurface(title: region.title, shortcut: shortcut(region)))
            panels[side] = window
        }
        window.setFrame(WindowDisplay.appKitFrame(region.frame).insetBy(dx: 4, dy: 4), display: true)
        if !window.isVisible {
            window.alphaValue = animate ? 0 : 1
            window.orderFrontRegardless()
        }
        setOpacity(1, on: window, duration: animate ? 0.15 : 0)
    }

    func clear() {
        purge?.cancel()
        purge = nil
        visibleSide = nil
        fades.removeAll()
        for panel in panels.values { panel.close() }
        panels.removeAll()
    }

    private func fadeOut(_ side: ZoneID, animate: Bool) {
        guard let window = panels[side] else { return }
        if !animate {
            hide(window, for: side)
            return
        }
        let fade = UUID()
        fades[side] = fade
        setOpacity(0, on: window, duration: 0.12)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) { [weak self, weak window] in
            guard let self, self.fades[side] == fade else { return }
            self.fades[side] = nil
            if let window { self.hide(window, for: side) }
        }
    }

    private func hide(_ panel: NSPanel, for side: ZoneID) {
        if side.keys.count == 1 {
            panel.orderOut(nil)
        } else {
            panels.removeValue(forKey: side)
            panel.close()
        }
    }

    private func setOpacity(_ opacity: CGFloat, on window: NSPanel, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = opacity
        }
    }

}

private struct PreviewSurface: View {
    let title: String
    let shortcut: String?
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // Read once per panel; `ZonePreview.clear()` drops panels when the preference changes.
        let color = HighlightPreference.color
        RoundedRectangle(cornerRadius: 14)
            .fill(color.opacity(HighlightPreference.fillOpacity))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(color, lineWidth: contrast == .increased ? 3 : 2)
            }
            .overlay {
                if HighlightPreference.showsLabel {
                    ZoneLabel(title: title, shortcut: shortcut)
                        .font(.headline)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                }
            }
            .accessibilityHidden(true)
    }
}

/// A zone's name with its shortcut: Right ⌃⌥2.
struct ZoneLabel: View {
    let title: String
    let shortcut: String?

    var body: some View {
        HStack(spacing: 7) {
            Text(title)
            if let shortcut { Text(shortcut).foregroundStyle(.secondary) }
        }
    }
}
