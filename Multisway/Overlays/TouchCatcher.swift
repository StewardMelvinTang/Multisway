import AppKit
import OSLog
import SwiftUI

/// While a finger has a pill open, a tap anywhere else closes it. Multisway can't see touches that land in
/// other apps, so for exactly that long a clear panel lies over every display: under the open pill, over
/// every app's windows, below the Dock and the menu bar. The first tap, click or scroll that reaches it is
/// handed to `onHit` (which closes the pill). That one tap is used up; the next goes where it lands.
///
/// **A panel is never taken off screen under a finger.** Ordering out or closing the window a touch began on
/// leaves that touch unfinished for AppKit, and from then on no tap or click reaches any of Multisway's
/// views until it is relaunched (seen with a finger over Sidecar; a mouse click doesn't do it). So a hit
/// only *disarms* the layer: its panels stop taking input at once (`ignoresMouseEvents`), which doesn't
/// depend on anything being reported later, and they leave the screen a turn after the finger has lifted.
/// If the lift is never reported they leave after `liftWait`, when no finger can still be down. The panels
/// are kept and shown again; none is closed while it could be in use.
///
/// The layer never outlives the pill that needs it: `StackBar` shows and hides it from the pills' own
/// state, it asks twice a second whether a pill still needs it, it goes when the displays change, and it
/// goes after `limit` whatever happens. A clear panel left armed would swallow every click.
///
/// Only the pill uses it. The tab bar has nothing to close: a finger's tap there only shows the × for a while.
@MainActor
final class TouchCatcher {
    /// Above every app's windows and panels, below the Dock (20) and the menu bar (24): those take their
    /// taps themselves, and bringing an app forward from the Dock closes the pill anyway.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.modalPanel.rawValue + 1)
    /// The open pill sits just above it.
    static let pillLevel = NSWindow.Level(rawValue: level.rawValue + 1)
    static let limit: TimeInterval = 60
    /// How long a finger counts as still down on the layer when its lift is never reported.
    static let liftWait: TimeInterval = 10
    /// What `onHit` is told when the mouse itself moved over the layer.
    static let pointerMove = "pointer move"

    /// One panel per display, built for `screens` and kept; on screen while `isUp`.
    private var panels: [NSPanel] = []
    private var screens: [CGRect] = []
    private var isUp = false
    /// Taking input: the next tap, click or scroll counts. Disarmed, the panels let everything through.
    private var armed = false
    /// When a finger went down on the layer, until it is seen to lift.
    private var fingerDown: TimeInterval?
    /// Asked to go (and why): it leaves the screen once no finger is down on it.
    private var leaving: String?
    private var shownAt: TimeInterval = 0
    private var check: Timer?
    private var needed: () -> Bool = { false }
    /// Where the pointer was when the layer was armed: only a real move of the mouse counts as one.
    private var parkedPointer = CGPoint.zero
    private let log = Logger(subsystem: "com.multisway.app", category: "Touch")
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Something reached the layer at this point (AppKit screen coordinates); `how` says what, for the log.
    /// With the layer's own window numbers, to leave them out when looking for the window a tap would have
    /// reached: the panels are still on screen then.
    var onHit: ((CGPoint, String, Set<Int>) -> Void)?
    /// Up and taking input.
    var isShown: Bool { isUp && armed }

    /// Puts the layer up on every display and arms it. `needed` is asked while it is up; it goes as soon as
    /// that is false. Already up under a finger (a tap that opened another stack's pill), it is armed when
    /// that finger lifts.
    func show(while needed: @escaping () -> Bool) {
        self.needed = needed
        leaving = nil
        if !isUp {
            let frames = NSScreen.screens.map(\.frame)
            if frames != screens {
                // Not on screen, so no touch is live on them.
                for panel in panels { panel.close() }
                screens = frames
                panels = frames.map(makePanel)
            }
            for panel in panels { panel.orderFrontRegardless() }
            isUp = true
            shownAt = now
            log.notice("touch: the layer for taps elsewhere is up on \(self.panels.count, privacy: .public) display(s)")
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkStillNeeded() }
            }
            RunLoop.main.add(timer, forMode: .common)
            check = timer
        }
        if fingerDown == nil { arm() }
    }

    /// The layer stops taking input at once, and leaves the screen as soon as no finger is down on it.
    func hide(_ why: String = "the pill is no longer open by touch") {
        guard isUp else { return }
        disarm()
        if leaving == nil { leaving = why }
        settleSoon()
    }

    private func makePanel(_ frame: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Tap Elsewhere"
        panel.level = Self.level
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
        // Set explicitly either way: a clear window otherwise lets clicks through wherever it draws nothing.
        panel.ignoresMouseEvents = true
        let host = CatcherHost(rootView: CatcherContent { [weak self, weak panel] phase, point in
            guard let self, let panel else { return }
            switch phase {
            // From the view (top-left origin) to the screen.
            case .down: self.fingerWentDown(at: CGPoint(x: panel.frame.minX + point.x, y: panel.frame.maxY - point.y))
            case .up: self.fingerLifted()
            }
        })
        host.onEvent = { [weak self] _, how in self?.mouse(how) }
        host.setAccessibilityElement(false)
        panel.contentView = host
        panel.setFrame(frame, display: false)
        return panel
    }

    private func arm() {
        armed = true
        parkedPointer = NSEvent.mouseLocation
        for panel in panels { panel.ignoresMouseEvents = false }
    }

    private func disarm() {
        armed = false
        for panel in panels { panel.ignoresMouseEvents = true }
    }

    /// A finger's touch on the layer began. Every later sample of the same touch comes here too and is passed
    /// over: one finger at a time, until it lifts.
    private func fingerWentDown(at point: CGPoint) {
        guard isUp, fingerDown == nil else { return }
        fingerDown = now
        if armed { hit(at: point, how: "touch") }
    }

    /// The finger lifted, or its touch was cancelled. What happens to the layer is decided a turn later,
    /// outside the touch's own callback, from what the pills need then.
    private func fingerLifted() {
        guard fingerDown != nil else { return }
        fingerDown = nil
        settleSoon()
    }

    /// A click, a scroll or a move of the mouse on the layer.
    private func mouse(_ how: String) {
        guard isUp, armed else { return }
        let pointer = NSEvent.mouseLocation
        // The mouse itself moved (a finger never moves the pointer): the pill shrinks, as it does for a move
        // anywhere. A move event with the pointer where it was is not one.
        if how == Self.pointerMove, hypot(pointer.x - parkedPointer.x, pointer.y - parkedPointer.y) <= 1 { return }
        hit(at: pointer, how: how)
    }

    /// A tap, click or scroll reached the armed layer. It stops taking input before anything else happens, so
    /// nothing more is swallowed whatever follows; `onHit` then closes the pill, or opens another stack's.
    private func hit(at point: CGPoint, how: String) {
        disarm()
        log.notice("touch: a \(how, privacy: .public) reached the layer for taps elsewhere")
        onHit?(point, how, Set(panels.map(\.windowNumber)))
    }

    private func settleSoon() {
        DispatchQueue.main.async { [weak self] in self?.settle() }
    }

    /// With no finger down on it: off the screen if it was asked to go, armed again if a pill needs it.
    private func settle() {
        guard isUp, fingerDown == nil else { return }
        if let why = leaving {
            for panel in panels { panel.orderOut(nil) }
            isUp = false
            leaving = nil
            check?.invalidate()
            check = nil
            needed = { false }
            log.notice("touch: the layer for taps elsewhere is gone (\(why, privacy: .public))")
        } else if !armed {
            arm()
        }
    }

    private func checkStillNeeded() {
        guard isUp else { return }
        if let down = fingerDown, now - down > Self.liftWait {
            fingerDown = nil
            log.notice("touch: no lift was reported for the finger on the layer for taps elsewhere; taken as lifted")
        }
        if leaving == nil {
            if !needed() {
                hide("no pill needs it any more")
            } else if NSScreen.screens.map(\.frame) != screens {
                hide("the displays changed")
            } else if now - shownAt > Self.limit {
                hide("it has been up for \(Int(Self.limit)) s")
            }
        }
        settle()
    }

    #if DEBUG
    /// For the Debug command runner: a finger going down on the layer at `point` (AppKit screen coordinates),
    /// and lifting, through the entries the layer's gesture calls.
    func debugFingerDown(at point: CGPoint) { fingerWentDown(at: point) }
    func debugFingerUp() { fingerLifted() }

    var debugState: String {
        "CATCHER up=\(isUp) armed=\(armed) finger=\(fingerDown != nil) leaving=\(leaving != nil) panels=\(panels.count)"
            + " onscreen=\(panels.filter(\.isVisible).count) through=\(panels.filter(\.ignoresMouseEvents).count) level=\(panels.first?.level.rawValue ?? -1)"
    }
    #endif
}

private enum CatcherTouch {
    case down, up
}

/// The layer's content: nothing to see. A finger reaches it through SwiftUI's direct-touch drag gesture at
/// distance 0, as on the pill: `down` for every sample of a touch (the first is the finger going down), `up`
/// when it ends, and also when the gesture's state resets without an end (a cancelled touch).
private struct CatcherContent: View {
    /// The phase, and for `down` the touch's first point in the view (top-left origin).
    let onTouch: (CatcherTouch, CGPoint) -> Void
    @GestureState private var down = false

    var body: some View {
        if #available(macOS 27, *) {
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local, inputKinds: .directTouch)
                        .updating($down) { _, state, _ in state = true }
                        .onChanged { value in onTouch(.down, value.startLocation) }
                        .onEnded { _ in onTouch(.up, .zero) })
                .onChange(of: down) { _, isDown in
                    if !isDown { onTouch(.up, .zero) }
                }
        } else {
            Color.clear
        }
    }
}

/// The layer's view: mouse clicks and scrolling end it too (the pointer was resting when a finger opened the
/// pill; had it moved, the pill would have closed already). None of them is passed on.
private final class CatcherHost: NSHostingView<CatcherContent> {
    var onEvent: ((NSEvent, String) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func name(_ event: NSEvent, _ what: String) -> String {
        // A finger's touch can arrive as a mouse event of its own subtype.
        event.subtype == .mouseEvent ? what : "\(what) (mouse event subtype \(event.subtype.rawValue))"
    }

    override func mouseDown(with event: NSEvent) { onEvent?(event, name(event, "click")) }
    override func rightMouseDown(with event: NSEvent) { onEvent?(event, name(event, "right-click")) }
    override func otherMouseDown(with event: NSEvent) { onEvent?(event, name(event, "click")) }
    override func scrollWheel(with event: NSEvent) { onEvent?(event, "scroll") }
    override func magnify(with event: NSEvent) { onEvent?(event, "pinch") }

    /// The mouse moving over the layer. The pill's own monitors see a move too; this is for the case that
    /// they don't while one of Multisway's own panels lies under the pointer.
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) { onEvent?(event, TouchCatcher.pointerMove) }
}
