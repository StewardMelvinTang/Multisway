import AppKit
import Carbon
import SwiftUI

/// A window lifted out of its stack by its tab (tab bar) or its icon (pill), from the moment the pull
/// passes `TabLiftGesture`'s threshold until the button is released. The app's icon follows the pointer
/// (a ghost: a small panel that ignores the mouse), and over another zone the same zone picker as a
/// Shift drag shows, chosen by the same selection (`DragSnapSelection`: ⌘ spans zones, other displays
/// use their own layouts). Dropping there sends the window through Send to Stack's path; dropping on the
/// window's own zone, where there is no zone, or pressing Escape puts the ghost back and changes nothing.
/// So does bringing it back over its own tab bar or pill while the button is down (`putBack`).
/// Close to a line between zones (`TabLiftGesture.isNearZoneBoundary`) no zone is picked: the ghost says
/// "Free window", and dropping there takes the window out of its stack and leaves it where it was dropped,
/// in no zone (`release`). Not while ⌘ is down: a span's pointer crosses those lines on purpose.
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
        /// Lifted by a finger: the band along the lines between zones is wider.
        var byFinger = false
    }

    /// What letting go would do at the pointer's current place.
    private enum Outcome: Equatable {
        /// Back into its tab: nothing changes.
        case home
        case zone(ZoneID)
        /// Out of every zone, at this point (Quartz coordinates, top-left origin).
        case free(CGPoint)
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
    private var outcome = Outcome.home
    private var panel: NSPanel?
    private var ghostModel: GhostModel?
    private var globalEscape: Any?
    private var localEscape: Any?
    private static let ghostSize = CGSize(width: 220, height: 84)
    /// The icon's centre from the top of the ghost; the icon sits under the pointer.
    private static let iconCenterFromTop: CGFloat = 28

    var isActive: Bool { item != nil }
    var window: WindowID? { item?.window }

    /// Starts a lift at `pointer` (AppKit coordinates). `onCancel` runs if Escape (or anything else but a
    /// release) ends it, so the tab can stop tracking the press.
    func begin(_ item: Item, at pointer: CGPoint, onCancel: @escaping () -> Void) {
        if self.item != nil { end(cancelled: true, notify: true) }
        self.item = item
        self.onCancel = onCancel
        displays = WindowDisplay.connected
        layouts = layout()
        selection = DragSnapSelection()
        outcome = .home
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
        move(to: pointer)
    }

    /// `overHome`: the pointer is over the window's own tab bar or pill, where no zone is picked.
    func move(to pointer: CGPoint, overHome: Bool = false) {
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
        if overHome {
            outcome = .home
        } else if !flags.contains(.maskCommand), let display = displays.first(where: { $0.usableBounds.contains(point) }),
                  TabLiftGesture.isNearZoneBoundary(
                    point, zones: layouts.layout(for: display.id).geometry(in: display.usableBounds).zones.map(\.frame),
                    usable: display.usableBounds,
                    band: item.byFinger ? TabLiftGesture.boundaryBandByFinger : TabLiftGesture.boundaryBand) {
            outcome = .free(point)
        } else {
            outcome = TabLiftGesture.destination(region?.id, source: item.zone).map(Outcome.zone) ?? .home
        }
        if case .zone = outcome { preview(region) } else { preview(nil) }
        let free = if case .free = outcome { true } else { false }
        if ghostModel?.free != free { ghostModel?.free = free }
    }

    /// The button was released at `pointer`: drops the window on the zone under it, or frees it near a line
    /// between zones (true); or puts it back (false).
    @discardableResult
    func finish(at pointer: CGPoint, overHome: Bool = false) -> Bool {
        guard let item else { return false }
        move(to: pointer, overHome: overHome)
        guard self.item != nil else { return false }    // Escape was down at the release.
        switch outcome {
        case .home:
            end(cancelled: true, notify: false)
            return false
        case .zone(let target):
            end(cancelled: false, notify: false)
            drop(item.zone, item.window, target)
        case .free(let point):
            end(cancelled: false, notify: false)
            release(item.zone, item.window, point)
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
        switch outcome {
        case .home: "home"
        case .zone(let zone): "zone(\(zone.keys.joined(separator: "+")))"
        case .free(let point): "free(\(Int(point.x)),\(Int(point.y)))"
        }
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
    var lifted = false
    /// Over the band along a line between zones: letting go frees the window.
    var free = false
}

/// The lifted window: its app's icon with a soft shadow, and a short title under it.
private struct GhostView: View {
    let icon: NSImage?
    let title: String
    let model: GhostModel

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "macwindow").resizable().scaledToFit().foregroundStyle(.secondary)
                }
            }
            .frame(width: 44, height: 44)
            .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
            .scaleEffect(model.lifted ? 1 : 0.7)
            if model.free {
                Label("Free window", systemImage: "macwindow")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
                    .overlay { Capsule().strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.5) }
                    .opacity(model.lifted ? 1 : 0)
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
                    .opacity(model.lifted ? 1 : 0)
            }
        }
        .padding(.top, 6)
        .frame(width: 220, height: 84, alignment: .top)
        .accessibilityHidden(true)
    }
}
