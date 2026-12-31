import AppKit
import Carbon
import SwiftUI

/// A window lifted out of its stack by its tab (tab bar) or its icon (pill), from the moment the pull
/// passes `TabLiftGesture`'s threshold until the button is released. The app's icon follows the pointer
/// (a ghost: a small panel that ignores the mouse), and over another zone the same zone picker as a
/// Shift drag shows, chosen by the same selection (`DragSnapSelection`: ⌘ spans zones, other displays
/// use their own layouts). Dropping there does what choosing that zone in the menu does.
/// Over its own zone, a short way from its tab bar or pill (`TabLiftGesture.looseDistance`), the ghost says "Floating
/// window", and dropping it takes the window out of its stack and leaves it where it was dropped, in no zone
/// (`release`). The same close to a line between zones (`TabLiftGesture.zoneBoundaries`), which lights up then. Not while
/// ⌘ is down: a span's pointer crosses those places on purpose.
/// Letting go near its own tab bar or pill, where there is no zone, or pressing Escape puts the ghost back and changes
/// nothing. So does bringing it back over them while the button is down (`putBack`).
/// The ghost shows what letting go would do: its icon grows over another zone, shrinks inside a window's outline where
/// the window would float, and fades where letting go does nothing.
/// Nothing runs between lifts: the panel and the Escape monitors exist only while one is in progress.
@MainActor
final class TabLift {
    struct Item {
        let zone: ZoneID
        let window: WindowID
        let title: String
        let icon: NSImage?
        /// Where the tab was pressed (AppKit coordinates): where the ghost goes back to on cancel.
        let home: CGPoint
        /// Lifted by a finger: the band along the lines between zones is wider, and it is pulled a little further.
        var byFinger = false
    }

    /// Where the pointer is from the lifted window's own tab bar or pill.
    struct Reach {
        /// Over it, where no zone is picked.
        var isHome: Bool
        var distance: CGFloat
    }

    /// The layouts in effect, the zone picker, and the drop itself (source zone, window, target zone).
    var layout: () -> DisplayLayouts = { DisplayLayouts() }
    var preview: (SnapRegion?) -> Void = { _ in }
    var drop: (ZoneID, WindowID, ZoneID) -> Void = { _, _, _ in }
    /// The window leaves its stack (source zone, window, drop point in Quartz coordinates).
    var release: (ZoneID, WindowID, CGPoint) -> Void = { _, _, _ in }

    private var item: Item?
    private var onCancel: (() -> Void)?
    private var displays: [WindowDisplay] = []
    private var layouts = DisplayLayouts()
    private var selection = DragSnapSelection()
    /// What letting go would do at the pointer's current place.
    private var outcome = TabLiftGesture.Drop<ZoneID>.home
    private var isLoose = false
    private var panel: NSPanel?
    private var ghostModel: GhostModel?
    private let lines = BoundaryLines()
    private var globalEscape: Any?
    private var localEscape: Any?
    fileprivate static let ghostSize = CGSize(width: 240, height: 118)
    /// The icon's centre from the top of the ghost; the icon sits under the pointer. Room above it for the
    /// icon at its largest.
    fileprivate static let iconCenterFromTop: CGFloat = 46

    var isActive: Bool { item != nil }
    var window: WindowID? { item?.window }

    /// Starts a lift at `pointer` (AppKit coordinates). `onCancel` runs if Escape (or anything else but a
    /// release) ends it, so the tab can stop tracking the press.
    func begin(_ item: Item, at pointer: CGPoint, reach: Reach, onCancel: @escaping () -> Void) {
        if self.item != nil { end(cancelled: true, notify: true) }
        self.item = item
        self.onCancel = onCancel
        displays = WindowDisplay.connected
        layouts = layout()
        selection = DragSnapSelection()
        outcome = .home
        isLoose = false
        showGhost(item, at: pointer)
        // Multisway isn't the active app, so Escape reaches it only through a global monitor (the same as
        // the title-bar drag); a local one covers the rare case that it is.
        globalEscape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if Int(event.keyCode) == kVK_Escape { MainActor.assumeIsolated { self?.cancel() } }
        }
        localEscape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard Int(event.keyCode) == kVK_Escape, self?.item != nil else { return event }
            self?.cancel()
            return nil
        }
        move(to: pointer, reach: reach)
    }

    func move(to pointer: CGPoint, reach: Reach) {
        guard let item else { return }
        if CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Escape)) {
            cancel()
            return
        }
        placeGhost(at: pointer)
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let point = CGPoint(x: pointer.x, y: top - pointer.y)
        // The zone picker of a Shift drag, without having to hold Shift; ⌘ still spans zones.
        let flags = CGEventSource.flagsState(.combinedSessionState).union(.maskShift)
        let region = selection.update(at: point, flags: flags, layout: layouts, displays: displays, moving: true)
        let isSpanning = flags.contains(.maskCommand)
        var near: [TabLiftGesture.ZoneBoundary] = []
        if !reach.isHome, !isSpanning, let display = displays.first(where: { $0.usableBounds.contains(point) }) {
            near = TabLiftGesture.zoneBoundaries(
                near: point, zones: layouts.layout(for: display.id).geometry(in: display.usableBounds).zones.map(\.frame),
                usable: display.usableBounds,
                band: item.byFinger ? TabLiftGesture.boundaryBandByFinger : TabLiftGesture.boundaryBand)
        }
        // Its own area under another name too: a maximized window over the only zone of a layout.
        let own = displays.first { $0.id == item.zone.display }.flatMap { display in
            layouts.layout(for: display.id).region(item.zone, in: display.usableBounds)?.frame
        }
        isLoose = TabLiftGesture.isLoose(distance: reach.distance, wasLoose: isLoose, byFinger: item.byFinger)
        outcome = TabLiftGesture.drop(over: region?.id,
                                      ownsTarget: region.map { $0.id == item.zone || own?.matchesWindowFrame($0.frame) == true } ?? false,
                                      isHome: reach.isHome, isLoose: isLoose, isOnLine: !near.isEmpty, isSpanning: isSpanning)
        if case .zone = outcome { preview(region) } else { preview(nil) }
        lines.show(outcome == .floating ? near : [])
        let look: GhostModel.Look = switch outcome {
        case .home: .nothing
        case .zone: .zone
        case .floating: .floating
        }
        if let ghostModel, ghostModel.look != look {
            if MotionPreference.reduce {
                ghostModel.look = look
            } else {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.68)) { ghostModel.look = look }
            }
        }
    }

    /// The button was released at `pointer`: drops the window on the zone under it, or lets it float (true); or puts it
    /// back (false).
    @discardableResult
    func finish(at pointer: CGPoint, reach: Reach) -> Bool {
        guard let item else { return false }
        move(to: pointer, reach: reach)
        guard self.item != nil else { return false }    // Escape was down at the release.
        switch outcome {
        case .home:
            end(cancelled: true, notify: false)
            return false
        case .zone(let target):
            end(cancelled: false, notify: false)
            drop(item.zone, item.window, target)
        case .floating:
            end(cancelled: false, notify: false)
            release(item.zone, item.window, CGPoint(x: pointer.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - pointer.y))
        }
        return true
    }

    /// The window was dragged back over its own tab bar or pill: the ghost flies back into its tab, the
    /// zone picker hides, and the press goes on (a pull out again starts a new lift).
    func putBack() {
        guard item != nil else { return }
        end(cancelled: true, notify: false)
    }

    /// Escape, or the stack went away: nothing moves.
    func cancel() {
        guard item != nil else { return }
        end(cancelled: true, notify: true)
    }

    private func end(cancelled: Bool, notify: Bool) {
        let home = item?.home
        item = nil
        outcome = .home
        preview(nil)
        lines.show([])
        if let globalEscape { NSEvent.removeMonitor(globalEscape) }
        if let localEscape { NSEvent.removeMonitor(localEscape) }
        globalEscape = nil
        localEscape = nil
        let callback = onCancel
        onCancel = nil
        retireGhost(backTo: cancelled ? home : nil)
        if notify { callback?() }
    }

    #if DEBUG
    var debugOutcome: String {
        let what = switch outcome {
        case .home: "home"
        case .zone(let zone): "zone(\(zone.keys.joined(separator: "+")))"
        case .floating: "floating"
        }
        let look = ghostModel.map { "\($0.look) scale=\($0.look.scale) opacity=\($0.look.opacity)" } ?? "none"
        return "\(what) look=\(look) lines=\(lines.debugState)"
    }
    #endif

    // MARK: Ghost

    private func ghostFrame(at pointer: CGPoint) -> CGRect {
        let size = Self.ghostSize
        return CGRect(x: (pointer.x - size.width / 2).rounded(),
                      y: (pointer.y - size.height + Self.iconCenterFromTop).rounded(),
                      width: size.width, height: size.height)
    }

    private func showGhost(_ item: Item, at pointer: CGPoint) {
        retireGhost(backTo: nil, animated: false)
        let ghost = NSPanel(contentRect: ghostFrame(at: pointer), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        // Above the zone picker (`ZonePreview`, one above `.floating`), which is above the stack panels.
        ghost.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        ghost.isOpaque = false
        ghost.backgroundColor = .clear
        ghost.hasShadow = false
        ghost.ignoresMouseEvents = true
        ghost.hidesOnDeactivate = false
        ghost.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        ghost.isReleasedWhenClosed = false
        ghost.title = "Moving Window"
        let model = GhostModel()
        ghostModel = model
        let animate = !MotionPreference.reduce
        model.lifted = !animate
        ghost.contentView = NSHostingView(rootView: GhostView(icon: item.icon, title: item.title, model: model))
        ghost.alphaValue = animate ? 0 : 1
        ghost.orderFrontRegardless()
        panel = ghost
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                ghost.animator().alphaValue = 1
            }
            withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) { model.lifted = true }
        }
    }

    private func placeGhost(at pointer: CGPoint) {
        guard let panel else { return }
        let frame = ghostFrame(at: pointer)
        if frame.origin != panel.frame.origin { panel.setFrameOrigin(frame.origin) }
    }

    /// Closes the ghost, after a short flight back to `home` (a cancel) or a quick fade (a drop). With
    /// Reduce Motion, it fades where it is.
    private func retireGhost(backTo home: CGPoint?, animated: Bool = true) {
        guard let ghost = panel else { return }
        panel = nil
        ghostModel = nil
        let reduce = MotionPreference.reduce
        guard animated else { ghost.close(); return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = home != nil && !reduce ? 0.22 : 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            if let home, !reduce { ghost.animator().setFrame(ghostFrame(at: home), display: true) }
            ghost.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated { ghost.close() }
        })
    }
}

@MainActor
@Observable
private final class GhostModel {
    /// What letting go would do, as the ghost shows it.
    enum Look: CustomStringConvertible {
        /// Nothing: back into its tab (near its own tab bar or pill, or no zone). Faded.
        case nothing
        /// Into another zone: the icon grows.
        case zone
        /// Out of every zone: the icon shrinks inside a window's outline.
        case floating

        var description: String {
            switch self {
            case .nothing: "nothing"
            case .zone: "zone"
            case .floating: "floating"
            }
        }

        var scale: CGFloat {
            switch self {
            case .nothing: 1
            case .zone: 1.4
            case .floating: 0.7
            }
        }

        var opacity: Double { self == .nothing ? 0.4 : 1 }
    }

    var lifted = false
    var look = Look.nothing
}

/// The lifted window: its app's icon with a soft shadow, and a short title under it.
private struct GhostView: View {
    let icon: NSImage?
    let title: String
    let model: GhostModel
    private static let iconSize: CGFloat = 44

    var body: some View {
        let look = model.look
        VStack(spacing: 6) {
            ZStack {
                // Out of every zone: a window's outline around the smaller icon, the window coming loose.
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.regularMaterial))
                    .frame(width: 58, height: 46)
                    .opacity(look == .floating ? 1 : 0)
                    .scaleEffect(look == .floating ? 1 : 0.6)
                Group {
                    if let icon {
                        Image(nsImage: icon).resizable()
                    } else {
                        Image(systemName: "macwindow").resizable().scaledToFit().foregroundStyle(.secondary)
                    }
                }
                .frame(width: Self.iconSize, height: Self.iconSize)
                .shadow(color: .black.opacity(look == .zone ? 0.34 : 0.26), radius: look == .zone ? 12 : 7,
                        y: look == .zone ? 6 : 3)
                .scaleEffect((model.lifted ? 1 : 0.7) * look.scale)
            }
            .frame(height: 64)
            caption
                .opacity(model.lifted ? 1 : 0)
        }
        .opacity(look.opacity)
        // The icon's area is 64 high, so its centre is `iconCenterFromTop` down.
        .padding(.top, TabLift.iconCenterFromTop - 32)
        .frame(width: TabLift.ghostSize.width, height: TabLift.ghostSize.height, alignment: .top)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var caption: some View {
        if model.look == .floating {
            Label("Floating window", systemImage: "rectangle.portrait.and.arrow.right")
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.regularMaterial, in: Capsule())
                .overlay { Capsule().strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.5) }
        } else if !title.isEmpty {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.regularMaterial, in: Capsule())
                .overlay { Capsule().strokeBorder(Color(nsColor: .separatorColor).opacity(0.5)) }
                .frame(maxWidth: 200)
        }
    }
}

/// The lines between zones a lifted window would leave its zones at, lit along their whole length while the
/// pointer is within their band: one thin glowing panel per line, under the ghost.
@MainActor
private final class BoundaryLines {
    /// The lit line's width, and the room around it for its glow.
    private static let thickness: CGFloat = 6
    private static let glow: CGFloat = 14
    private var panels: [NSPanel] = []
    private var shown: [TabLiftGesture.ZoneBoundary] = []

    /// Lights `lines` (Quartz coordinates, top-left origin), and nothing else.
    func show(_ lines: [TabLiftGesture.ZoneBoundary]) {
        guard lines != shown else { return }
        shown = lines
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        while panels.count < lines.count { panels.append(makePanel()) }
        for (index, panel) in panels.enumerated() {
            if index < lines.count {
                let line = lines[index]
                let reach = Self.thickness / 2 + Self.glow
                let quartz = line.vertical
                    ? CGRect(x: line.position - reach, y: line.start, width: reach * 2, height: line.end - line.start)
                    : CGRect(x: line.start, y: line.position - reach, width: line.end - line.start, height: reach * 2)
                let frame = CGRect(x: quartz.minX, y: top - quartz.maxY, width: quartz.width, height: quartz.height)
                (panel.contentView as? NSHostingView<LineView>)?.rootView = LineView(vertical: line.vertical)
                panel.setFrame(frame, display: true)
                if !panel.isVisible {
                    panel.alphaValue = 0
                    panel.orderFrontRegardless()
                }
                fade(panel, to: 1)
            } else if panel.isVisible {
                fade(panel, to: 0)
            }
        }
    }

    private func fade(_ panel: NSPanel, to alpha: CGFloat) {
        guard !MotionPreference.reduce else {
            panel.alphaValue = alpha
            if alpha == 0 { panel.orderOut(nil) }
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            panel.animator().alphaValue = alpha
        }, completionHandler: {
            MainActor.assumeIsolated {
                if alpha == 0, panel.alphaValue == 0 { panel.orderOut(nil) }
            }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // With the zone picker (`ZonePreview`), under the ghost.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.title = "Zone Line"
        panel.contentView = NSHostingView(rootView: LineView(vertical: true))
        return panel
    }

    #if DEBUG
    var debugState: String {
        let lit = shown.map { "\($0.vertical ? "v" : "h")\(Int($0.position))[\(Int($0.start))-\(Int($0.end))]" }
        let onScreen = panels.filter(\.isVisible).map { p in
            "(\(Int(p.frame.minX)),\(Int(p.frame.minY)),\(Int(p.frame.width)),\(Int(p.frame.height)))"
        }
        return "[\(lit.joined(separator: ","))] panels=\(onScreen.joined(separator: ""))"
    }
    #endif
}

/// One lit line: an accent bar with a soft glow, centred in its panel.
private struct LineView: View {
    let vertical: Bool

    var body: some View {
        Capsule()
            .fill(Color.accentColor)
            .frame(width: vertical ? 6 : nil, height: vertical ? nil : 6)
            .shadow(color: Color.accentColor.opacity(0.9), radius: 8)
            .shadow(color: Color.accentColor.opacity(0.5), radius: 3)
            .padding(vertical ? .vertical : .horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)
    }
}
