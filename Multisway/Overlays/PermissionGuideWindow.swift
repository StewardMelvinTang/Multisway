import AppKit
import SwiftUI

/// The small guide beside System Settings while Multisway is being allowed. It follows that window, shows the next
/// click, and moves on by itself (`PermissionGuide`). It needs no permission and never takes the keyboard.
@MainActor
final class PermissionGuideWindow {
    static let shared = PermissionGuideWindow()

    /// Called when macOS allows Multisway while the guide is there.
    var onAllowed: () -> Void = {}

    @Observable @MainActor
    final class Model {
        var guide = PermissionGuide(addsApps: true, access: .none)
    }

    private let model = Model()
    private var panel: NSPanel?
    private var host: NSHostingView<PermissionGuideView>?
    private var watch: Task<Void, Never>?

    /// Opens the right page of System Settings, with the guide beside it.
    func open() {
        close()
        AccessibilityPermission.askAndOpenSettings()
        model.guide = PermissionGuide(addsApps: PermissionText.current.addsApps, access: .current)
        watch = Task { [weak self] in
            let start = ProcessInfo.processInfo.systemUptime
            var seen = false
            while !Task.isCancelled, let self {
                let now = ProcessInfo.processInfo.systemUptime
                let running = !NSRunningApplication.runningApplications(withBundleIdentifier: PermissionGuide.Scene.settings).isEmpty
                seen = seen || running
                // Over when System Settings is closed again, or after a quarter of an hour.
                guard now - start < 900, running || !seen && now - start < 20 else { break }
                let moved = self.show(.current, now: now)
                if self.model.guide.step == .done {
                    try? await Task.sleep(for: .seconds(1.6))
                    self.close()
                    self.onAllowed()
                    return
                }
                try? await Task.sleep(for: .milliseconds(moved ? 16 : 120))
            }
            // Cancelled means closed already, and maybe opened again.
            if !Task.isCancelled { self?.close() }
        }
    }

    func close() {
        watch?.cancel()
        watch = nil
        putAway()
    }

    /// Hidden, it isn't kept: its ring would go on moving.
    private func putAway() {
        panel?.close()
        panel = nil
        host = nil
    }

    /// Draws the step that fits the scene, beside the window it belongs to. Returns whether that window is moving.
    @discardableResult
    func show(_ scene: PermissionGuide.Scene, now: Double) -> Bool {
        var guide = model.guide
        guide.update(scene, access: .current, now: now)
        if guide != model.guide { model.guide = guide }
        let front = NSWorkspace.shared.frontmostApplication
        // Another app came in front of System Settings. The question for the password belongs to no ordinary app.
        let covered = front?.bundleIdentifier != PermissionGuide.Scene.settings && front?.activationPolicy == .regular
        guard let anchor = scene.files ?? scene.window, !covered || guide.step == .done else {
            putAway()
            return false
        }
        let panel = panel ?? makePanel()
        host?.layoutSubtreeIfNeeded()
        let size = host?.intrinsicContentSize ?? panel.frame.size
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let place = PermissionGuide.place(size, beside: anchor, screens: NSScreen.screens.map { screen in
            let frame = screen.visibleFrame
            return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        })
        // On a small screen it could lie on the sheet, whose buttons matter more.
        if let sheet = scene.sheet, sheet.intersects(CGRect(origin: place, size: size)) {
            putAway()
            return false
        }
        let frame = NSRect(x: place.x, y: top - place.y - size.height, width: size.width, height: size.height)
        let moved = panel.isVisible && panel.frame.origin != frame.origin
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        return moved
    }

    /// Opens Multisway again after it has quit.
    private func restart() {
        let later = Process()
        later.executableURL = URL(filePath: "/bin/sh")
        later.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        guard (try? later.run()) != nil else { return }
        NSApplication.shared.terminate(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.title = "Permission Guide"
        // Above the window in which an app's file is chosen, so its icon can be dragged there.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.modalPanel.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let host = GuideHost(rootView: PermissionGuideView(model: model, close: { [weak self] in self?.close() },
                                                         restart: { [weak self] in self?.restart() }))
        host.sizingOptions = .intrinsicContentSize
        panel.contentView = host
        self.host = host
        self.panel = panel
        return panel
    }
}

/// Its buttons work although the panel is never the key window.
private final class GuideHost: NSHostingView<PermissionGuideView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct PermissionGuideView: View {
    let model: PermissionGuideWindow.Model
    let close: () -> Void
    let restart: () -> Void

    var body: some View {
        let guide = model.guide
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 22, height: 22)
                Text("Allow Multisway").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                        .frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close guide")
            }
            GuidePicture(step: guide.step)
                .frame(maxWidth: .infinity, minHeight: 92, maxHeight: 92)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(guide.step != .file)
            if guide.step == .done || guide.step == .restart {
                Text(PermissionText.click(guide.step)).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                if guide.step == .restart { Button("Restart Multisway", action: restart) }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(guide.clicks.enumerated()), id: \.offset) { index, click in
                        row(index, click, guide)
                    }
                }
            }
            if !guide.addsApps, guide.step == .turnOn {
                Divider()
                HStack(spacing: 10) {
                    AppIconToDrag().frame(width: 36, height: 36)
                    Text("Not in the list? Drag it there.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .frame(width: 262)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.12)) }
        .fixedSize()
    }

    private func row(_ index: Int, _ click: PermissionGuide.Step, _ guide: PermissionGuide) -> some View {
        let current = index == guide.next, done = index < guide.next
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Group {
                if done { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) } else { Text("\(index + 1)").font(.system(size: 11, weight: .semibold)) }
            }
            .foregroundStyle(current ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .frame(width: 18, height: 18)
            .background(current ? AnyShapeStyle(Brand.accentDeep) : AnyShapeStyle(.quaternary), in: Circle())
            // On another way than usual, the current row says what to do there.
            Text(LocalizedStringKey(PermissionText.click(current ? guide.step : click)))
                .font(.system(size: 13))
                .foregroundStyle(current ? .primary : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Done" : current ? "Next" : "")
    }
}

/// What the next click looks like: a small drawing of the piece of System Settings, with a ring around the place.
private struct GuidePicture: View {
    let step: PermissionGuide.Step

    var body: some View {
        switch step {
        case .add: list(marked: "plus")
        case .remove: list(marked: "minus")
        case .back: openList
        case .choose: menu
        case .file: AppIconToDrag().frame(width: 56, height: 56)
        case .override: buttons
        case .confirm: points
        case .turnOn: appSwitch
        case .password: Image(systemName: "touchid").font(.system(size: 40)).foregroundStyle(.secondary)
        case .restart: Image(systemName: "arrow.clockwise").font(.system(size: 38, weight: .medium)).foregroundStyle(.secondary)
        case .done: Image(systemName: "checkmark.circle.fill").font(.system(size: 46)).foregroundStyle(.green)
        }
    }

    private var icon: some View { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 16, height: 16) }

    private func line(_ width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(.tertiary).frame(width: width, height: 5)
    }

    /// Another app in a list.
    private func app(_ width: CGFloat) -> some View {
        HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(.tertiary).frame(width: 14, height: 14); line(width) }
    }

    private func card(_ content: some View) -> some View {
        content.background(.background, in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.1)) }
    }

    private func list(marked: String) -> some View {
        card(VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if marked == "minus" { icon; Text("Multisway").font(.system(size: 11)) } else { app(70) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(marked == "minus" ? Brand.accent.opacity(0.25) : .clear)
            Divider()
            HStack(spacing: 14) {
                ForEach(["plus", "minus"], id: \.self) { name in
                    Image(systemName: name).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(name == marked ? .primary : .tertiary)
                        .modifier(Ring(shown: name == marked, corner: 11, inset: -6))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).frame(height: 30)
        })
        .frame(width: 180)
    }

    /// The list behind Choose Apps and the button that closes it.
    private var openList: some View {
        card(VStack(alignment: .leading, spacing: 5) {
            app(80)
            app(58)
            Capsule().fill(Brand.accentDeep).frame(width: 34, height: 14)
                .modifier(Ring(shown: true, corner: 10, inset: -3))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(10))
        .frame(width: 180)
    }

    private var menu: some View {
        card(VStack(alignment: .leading, spacing: 4) {
            Text("Choose App…").font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 8)
            Divider()
            Text("Recently Requested").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary).padding(.horizontal, 8)
            HStack(spacing: 6) { icon; Text("Multisway").font(.system(size: 11, weight: .medium)); Spacer(minLength: 0) }
                .foregroundStyle(.white)
                .padding(.horizontal, 6).frame(height: 22)
                .background(Brand.accentDeep, in: RoundedRectangle(cornerRadius: 5))
                .modifier(Ring(shown: true, corner: 7, inset: -2))
                .padding(.horizontal, 4)
        }
        .padding(.vertical, 6))
        .frame(width: 170)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Text("Override System\nProtections").multilineTextAlignment(.center)
                .padding(.horizontal, 10).frame(height: 38)
                .background(.tertiary.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
                .modifier(Ring(shown: true, corner: 12, inset: -3))
            Text("Choose Apps").foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 10).frame(height: 38)
                .background(Brand.accent.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
        }
        .font(.system(size: 11, weight: .medium))
    }

    private var points: some View {
        card(VStack(spacing: 5) {
            ForEach([84.0, 62, 74], id: \.self) { width in
                HStack {
                    line(width)
                    Spacer(minLength: 0)
                    Text("OK").font(.system(size: 9, weight: .semibold)).padding(.horizontal, 7).frame(height: 15)
                        .background(.tertiary.opacity(0.6), in: Capsule())
                        .modifier(Ring(shown: true, corner: 9, inset: -2))
                }
            }
        }
        .padding(10))
        .frame(width: 180)
    }

    private var appSwitch: some View {
        card(HStack(spacing: 7) {
            icon
            Text("Multisway").font(.system(size: 12))
            Spacer(minLength: 0)
            Capsule().fill(Brand.accentDeep).frame(width: 30, height: 18)
                .overlay(alignment: .trailing) { Circle().fill(.white).padding(2) }
                .modifier(Ring(shown: true, corner: 13, inset: -4))
        }
        .padding(.horizontal, 12).frame(height: 44))
        .frame(width: 190)
    }
}

/// The ring around the place to click. It breathes, unless Reduce Motion is on.
private struct Ring: ViewModifier {
    let shown: Bool
    let corner: CGFloat
    let inset: CGFloat
    @State private var wide = false

    func body(content: Content) -> some View {
        content.overlay {
            if shown {
                RoundedRectangle(cornerRadius: corner).inset(by: inset)
                    .stroke(Brand.accentDeep, lineWidth: 2)
                    .opacity(wide ? 0.45 : 1)
                    .onAppear {
                        guard !MotionPreference.reduce else { return }
                        withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { wide = true }
                    }
            }
        }
    }
}

/// Multisway's icon, to drag into System Settings. It carries the app's real file: SwiftUI's own drag would hand over
/// a copy, which macOS doesn't take.
private struct AppIconToDrag: NSViewRepresentable {
    func makeNSView(context: Context) -> Source {
        let view = Source()
        view.image = NSApp.applicationIconImage
        view.imageScaling = .scaleProportionallyUpOrDown
        view.setAccessibilityLabel("Multisway, to drag into System Settings")
        return view
    }

    func updateNSView(_ view: Source, context: Context) {}

    final class Source: NSImageView, NSDraggingSource {
        // As large as the view that holds it, not as the image.
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
            item.setDraggingFrame(bounds, contents: image)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? .copy : []
        }
    }
}
