import AppKit
import QuartzCore
import os

@MainActor
final class ZoneDividers {
    private struct Handle: Hashable {
        let display: String
        let divider: String
    }

    private struct Grab {
        let handle: Handle
        let offset: CGFloat
    }

    private var panels: [Handle: NSPanel] = [:]
    private var geometry: [Handle: WindowLayout.Divider] = [:]
    private var localEscape: Any?
    private var globalEscape: Any?
    private var grab: Grab?
    /// The next drag sample, with the divider it was measured on: a slow step can still be running when
    /// the mouse comes up and the hover goes away, and the sample where it came up must still be sent.
    private var pending: (handle: Handle, fraction: Double, divider: WindowLayout.Divider?)?
    private var inFlight = false
    private var manual = false
    private var automaticEnabled = false
    private var seams: [ZoneResizeSeam] = []
    private var hoverSeam: ZoneResizeSeam?
    private var hoverPanel: NSPanel?
    private var hoverTarget: ZoneResizeSeam?
    private var hoverRequest: UUID?
    private var validationInFlight = false
    private var lastValidation = 0.0
    private var hoverMonitor: Any?
    private var localHoverMonitor: Any?
    private var showingGrip = false
    /// A grip's right-click menu is open. The grip and its line stay as they are until it closes: the
    /// pointer moving towards the menu must not retire the panel the menu belongs to.
    private var menuOpen = false
    /// A tab's right-click menu is open: no hover tracking meanwhile.
    private var tabMenuOpen = false

    func setTabMenuShowing(_ showing: Bool) {
        tabMenuOpen = showing
        if showing { clearHover(immediate: true) }
    }
    private var nativeSeamID: ZoneResizeSeam.ID?
    private let log = Logger(subsystem: "com.multisway.app", category: "Dividers")
    /// Why hover tracking is off, when it is (logged once per change, not per pointer move).
    private var suppressedBy: String?
    /// Set when a window refused to go further during this drag: the line holds at `fraction` while the
    /// pointer is beyond it in `direction`, and no more requests are sent that way.
    private var limit: (fraction: Double, direction: Double)?

    let onResize: (String, String, Double, @escaping @MainActor @Sendable (Double?) -> Void) -> Void
    /// Right-click (or Control-click) on a grip: the display, divider, and where to show the menu.
    let onMenu: (String, String, NSView, NSPoint) -> Void
    let onDismiss: () -> Void
    let onGrab: () -> Void
    let onSettled: () -> Void

    let validate: (ZoneResizeSeam, [CGWindowID], [CGWindowID], @escaping @MainActor @Sendable ((CGWindowID, CGWindowID)?) -> Void) -> Void

    var isVisible: Bool { manual }
    var isDragging: Bool { grab != nil || nativeSeamID != nil }

    init(onMenu: @escaping (String, String, NSView, NSPoint) -> Void = { _, _, _, _ in },
         onResize: @escaping (String, String, Double, @escaping @MainActor @Sendable (Double?) -> Void) -> Void,
         onDismiss: @escaping () -> Void, onGrab: @escaping () -> Void,
         onSettled: @escaping () -> Void,
         validate: @escaping (ZoneResizeSeam, [CGWindowID], [CGWindowID], @escaping @MainActor @Sendable ((CGWindowID, CGWindowID)?) -> Void) -> Void = { _, _, _, done in done(nil) }) {
        self.onResize = onResize
        self.onMenu = onMenu
        self.onDismiss = onDismiss
        self.onGrab = onGrab
        self.onSettled = onSettled
        self.validate = validate
    }

    func show(_ layout: DisplayLayouts, displays: [WindowDisplay]) {
        guard !displays.isEmpty else { hide(); return }
        if !manual {
            clearHover(immediate: true)
            manual = true
            updateHoverMonitoring()
        }
        for display in displays {
            for divider in layout.layout(for: display.id).geometry(in: display.usableBounds).dividers {
                let key = Handle(display: display.id, divider: divider.id)
                geometry[key] = divider
                let panel = panels[key] ?? makeHandle(key, axis: divider.axis)
                panel.contentView?.setAccessibilityValue(Int((divider.fraction * 100).rounded()))
                let frame = handleFrame(divider)
                if panel.frame != frame { panel.setFrame(frame, display: true) }
                if !panel.isVisible { panel.orderFrontRegardless() }
            }
        }
        if localEscape == nil {
            localEscape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53, self?.isVisible == true else { return event }
                self?.hide()
                return nil
            }
            globalEscape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 53 { self?.hide() }
            }
        }
    }

    func hide() {
        if !manual { clearHover(immediate: true); return }
        manual = false
        for panel in panels.values { panel.close() }
        panels.removeAll()
        geometry.removeAll()
        grab = nil
        pending = nil
        if let localEscape { NSEvent.removeMonitor(localEscape) }
        if let globalEscape { NSEvent.removeMonitor(globalEscape) }
        localEscape = nil
        globalEscape = nil
        onDismiss()
        flush()
        updateHoverMonitoring()
    }

    func setAutomaticEnabled(_ enabled: Bool) {
        guard automaticEnabled != enabled else { return }
        automaticEnabled = enabled
        if !enabled { clearHover(immediate: true) }
        updateHoverMonitoring()
        if enabled { pointerMoved() }
    }

    func updateSeams(_ updated: [ZoneResizeSeam]) {
        guard updated != seams else { return }
        seams = updated
        if let current = hoverSeam {
            if let replacement = updated.first(where: { $0.id == current.id }) {
                if replacement != current { present(replacement) }
            } else {
                clearHover(immediate: true)
            }
        }
        updateHoverMonitoring()
        pointerMoved()
    }

    func invalidateHover() {
        clearHover(immediate: true)
    }

    private func updateHoverMonitoring() {
        let needed = automaticEnabled && !manual && !seams.isEmpty
        if needed && hoverMonitor == nil && localHoverMonitor == nil {
            hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] event in
                if event.type == .leftMouseDown { self?.invalidateHover() }
                else { self?.pointerMoved() }
            }
            localHoverMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                self?.pointerMoved()
                return event
            }
        } else if !needed {
            if let hoverMonitor { NSEvent.removeMonitor(hoverMonitor) }
            if let localHoverMonitor { NSEvent.removeMonitor(localHoverMonitor) }
            hoverMonitor = nil
            localHoverMonitor = nil
        }
    }

    private func pointerMoved() {
        // A plain pointer move while a drag is held means its mouse-up never arrived (the grip's panel went
        // away under it, or the release went to another window). End the drag, or the grips would stay
        // off for good: hover tracking waits for `isDragging` to clear.
        if isDragging, NSEvent.pressedMouseButtons == 0 {
            log.notice("Divider: drag aborted, its mouse-up was missed")
            abortDrag()
        }
        let reason: String? = menuOpen ? "grip menu open" : tabMenuOpen ? "tab menu open"
            : !automaticEnabled ? "automatic grips off (editor, menu, preview, pointer move or permission)"
            : manual ? "manual dividers shown" : isDragging ? "dragging" : seams.isEmpty ? "no seams"
            : NSEvent.pressedMouseButtons != 0 ? "mouse button down" : nil
        if reason != suppressedBy {
            if let reason, reason != "mouse button down", reason != "dragging" {
                log.notice("Divider: hover off (\(reason, privacy: .public))")
            } else if reason == nil, suppressedBy != nil, suppressedBy != "mouse button down", suppressedBy != "dragging" {
                log.notice("Divider: hover on")
            }
            suppressedBy = reason
        }
        guard reason == nil, let top = NSScreen.screens.first?.frame.maxY else { return }
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: top - mouse.y)
        pointerMoved(at: point) { position in
            // The windows under the point, front to back. A snapped window may sit under another one here.
            var numbers: [CGWindowID] = []
            var below = 0
            for _ in 0..<5 {
                let number = NSWindow.windowNumber(at: CGPoint(x: position.x, y: top - position.y),
                                                   belowWindowWithWindowNumber: below)
                guard number > 0, let id = CGWindowID(exactly: number) else { break }
                numbers.append(id)
                below = number
            }
            return numbers
        }
    }

    private func pointerMoved(at point: CGPoint, hit: (CGPoint) -> [CGWindowID]) {
        var best: ZoneResizeSeam?
        var reach: CGFloat = 8
        for seam in seams {
            if let distance = seam.distance(to: point), distance <= reach {
                best = seam
                reach = distance
            }
        }
        guard let best else { clearHover(); return }
        if hoverTarget != best {
            hoverTarget = best
            hoverRequest = nil
            lastValidation = 0
            if let current = hoverSeam, current.id != best.id,
               current.divider.id != best.divider.id || current.edge == nil || current.edge != best.edge { retireHoverPanel() }
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard !validationInFlight, now - lastValidation >= 0.085 else { return }
        lastValidation = now
        let (first, second) = best.pointsBeside(point)
        let firstWindows = hit(first), secondWindows = hit(second)
        guard !firstWindows.isEmpty, !secondWindows.isEmpty else {
            retireHoverPanel()
            return
        }
        let request = UUID()
        hoverRequest = request
        validationInFlight = true
        validate(best, firstWindows, secondWindows) { [weak self] pair in
            guard let self else { return }
            self.validationInFlight = false
            guard self.hoverRequest == request, self.automaticEnabled, !self.manual,
                  self.hoverTarget == best, !self.isDragging else {
                self.pointerMoved()
                return
            }
            if let pair, NSEvent.pressedMouseButtons == 0 { self.present(best, windows: [pair.0, pair.1]) }
            else { self.retireHoverPanel() }
        }
    }

    /// - Parameter windows: the two windows that share the seam. When known, the line is drawn only
    ///   where no other window lies in front of the seam, so it never paints over a covering window.
    private func present(_ seam: ZoneResizeSeam, windows: Set<CGWindowID>? = nil) {
        let key = Handle(display: seam.display, divider: seam.divider.id)
        // Moving along one continuous edge (from one window beside a spanning one to the next) keeps the panel.
        if let current = hoverSeam, current.id != seam.id,
           current.divider.id != seam.divider.id || current.edge == nil || current.edge != seam.edge { retireHoverPanel() }
        hoverSeam = seam
        let panel: NSPanel
        if let hoverPanel {
            panel = hoverPanel
        } else {
            panel = makeHandle(key, axis: seam.divider.axis, automatic: true)
            panel.alphaValue = 0
            hoverPanel = panel
        }
        let bounds = hoverBounds(seam, coordinate: seam.divider.coordinate)
        let visible = windows.map { Self.uncoveredRanges(of: bounds, vertical: seam.vertical, below: $0) }
            ?? [(seam.vertical ? bounds.minY : bounds.minX)...(seam.vertical ? bounds.maxY : bounds.maxX)]
        guard !visible.isEmpty else { retireHoverPanel(); return }
        let frame = WindowDisplay.appKitFrame(bounds)
        // While this seam is being dragged the pointer owns the line's position (see `move`). Snapping
        // it back to each accepted step would make it stutter behind the pointer.
        if grab?.handle != key, panel.frame != frame { panel.setFrame(frame, display: true) }
        // Convert to the panel's local axis (AppKit y grows upward).
        (panel.contentView as? DividerGrip)?.visibleRanges = visible.map { range in
            seam.vertical ? (bounds.maxY - range.upperBound)...(bounds.maxY - range.lowerBound)
                : (range.lowerBound - bounds.minX)...(range.upperBound - bounds.minX)
        }
        panel.contentView?.setAccessibilityValue(Int((seam.divider.fraction * 100).rounded()))
        panel.ignoresMouseEvents = nativeSeamID != nil
        if !panel.isVisible {
            panel.orderFrontRegardless()
            fade(panel, to: 1)
        }
    }

    private func hoverBounds(_ seam: ZoneResizeSeam, coordinate: CGFloat) -> CGRect {
        // The whole continuous edge, so the grip sits in its middle.
        let span = seam.edge ?? seam.span
        let length = span.upperBound - span.lowerBound
        return seam.vertical
            ? CGRect(x: coordinate - 11, y: span.lowerBound, width: 22, height: length)
            : CGRect(x: span.lowerBound, y: coordinate - 11, width: length, height: 22)
    }

    /// Puts the line back on the boundary the windows actually have, after a drag ends.
    private func realignHover() {
        guard grab == nil, let seam = hoverSeam, let panel = hoverPanel else { return }
        let frame = WindowDisplay.appKitFrame(hoverBounds(seam, coordinate: seam.divider.coordinate))
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// Parts of the seam band (top-left screen coordinates) where the boundary is visible: not covered
    /// by another app's window lying in front of *both* snapped windows. A window that sits behind the
    /// front one of the two hides nothing of that window's edge.
    private static func uncoveredRanges(of band: CGRect, vertical: Bool,
                                        below seamWindows: Set<CGWindowID>) -> [ClosedRange<CGFloat>] {
        let own = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var covered: [ClosedRange<CGFloat>] = []
        for info in list {   // front to back
            let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value ?? 0
            // Stop at the front one of the two snapped windows: its edge is in front of everything after it.
            if seamWindows.contains(number) { break }
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value != own,
                  let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue, (0...8).contains(layer),
                  let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsInfo), rect.intersects(band) else { continue }
            // A window that only meets the boundary from one side (a snapped neighbour along the same edge)
            // hides nothing of it; only one lying across it does.
            let line = vertical ? band.midX : band.midY
            guard (vertical ? rect.minX : rect.minY) < line - 2, (vertical ? rect.maxX : rect.maxY) > line + 2 else { continue }
            let overlap = rect.intersection(band)
            covered.append(vertical ? overlap.minY...overlap.maxY : overlap.minX...overlap.maxX)
        }
        var visible = [vertical ? band.minY...band.maxY : band.minX...band.maxX]
        for cover in covered {
            visible = visible.flatMap { part -> [ClosedRange<CGFloat>] in
                guard cover.overlaps(part) else { return [part] }
                var pieces: [ClosedRange<CGFloat>] = []
                if cover.lowerBound > part.lowerBound { pieces.append(part.lowerBound...cover.lowerBound) }
                if cover.upperBound < part.upperBound { pieces.append(cover.upperBound...part.upperBound) }
                return pieces
            }
        }
        return visible.filter { $0.upperBound - $0.lowerBound >= 6 }
    }

    func nativeResizeFeedback(start: CGPoint?, current: CGPoint?) {
        guard let start, let current else {
            if nativeSeamID != nil { clearHover() }
            return
        }
        guard automaticEnabled, !manual, grab == nil, nativeSeamID == nil,
              let seam = seams.first(where: { seam in
                  guard let distance = seam.distance(to: start), distance <= 8 else { return false }
                  return abs(seam.vertical ? current.x - start.x : current.y - start.y) >= 3
              }) else { return }
        hoverRequest = nil
        nativeSeamID = seam.id
        present(seam)
        (hoverPanel?.contentView as? DividerGrip)?.setGripVisible(true)
    }

    /// Ends a drag that lost its mouse-up: the last accepted step stays, as on a normal release.
    private func abortDrag() {
        grab = nil
        limit = nil
        showingGrip = false
        nativeSeamID = nil
        pending = nil
        (hoverPanel?.contentView as? DividerGrip)?.setGripVisible(false)
        flush()
        clearHover(immediate: true)
    }

    private func clearHover(immediate: Bool = false) {
        guard !menuOpen else { return }
        if grab != nil, !manual { log.notice("Divider: drag ended without a release (hover cleared)") }
        hoverTarget = nil
        hoverRequest = nil
        nativeSeamID = nil
        if !manual, grab != nil {
            grab = nil
            pending = nil
            flush()
            onDismiss()
        }
        retireHoverPanel(immediate: immediate)
    }

    private func retireHoverPanel(immediate: Bool = false) {
        guard !menuOpen else { return }
        hoverSeam = nil
        showingGrip = false
        guard let panel = hoverPanel else { return }
        hoverPanel = nil
        panel.ignoresMouseEvents = true
        if immediate || MotionPreference.reduce {
            panel.close()
        } else {
            fade(panel, to: 0) { panel.close() }
        }
    }

    private func fade(_ panel: NSPanel, to opacity: CGFloat, completion: (@MainActor @Sendable () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = MotionPreference.reduce ? 0 : 0.13
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().alphaValue = opacity
        } completionHandler: {
            if let completion { DispatchQueue.main.async { completion() } }
        }
    }

    private func divider(for key: Handle) -> WindowLayout.Divider? {
        if manual { return geometry[key] }
        guard let seam = hoverSeam, seam.display == key.display, seam.divider.id == key.divider else { return nil }
        return seam.divider
    }

    private func makeHandle(_ key: Handle, axis: SplitAxis, automatic: Bool = false) -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.title = automatic ? "Shared Zone Edge" : "Zone Divider"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        panel.hasShadow = false
        panel.acceptsMouseMovedEvents = automatic
        panel.collectionBehavior = [.transient, .ignoresCycle]
        let view = DividerGrip(axis: axis, automatic: automatic)
        view.onDown = { [weak self] point in
            guard let self, let divider = self.divider(for: key) else { return }
            let offset = (axis == .columns ? point.x : point.y) - divider.coordinate
            self.grab = Grab(handle: key, offset: offset)
            self.pending = nil
            self.limit = nil
            self.log.notice("Divider: drag began on \(key.divider, privacy: .public)")
            self.onGrab()
        }
        view.onDrag = { [weak self] point in self?.move(key, to: point) }
        view.onMenu = { [weak self, weak view] location in
            guard let self, let view, !self.isDragging, !self.menuOpen else { return }
            // The menu tracks modally (`popUp` returns when it closes), with the hover frozen meanwhile.
            self.menuOpen = true
            self.onMenu(key.display, key.divider, view, location ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY))
            self.menuOpen = false
            DispatchQueue.main.async { [weak self] in self?.pointerMoved() }
        }
        view.onUp = { [weak self, weak view] point in
            if self?.grab != nil { self?.log.notice("Divider: drag ended on \(key.divider, privacy: .public)") }
            self?.move(key, to: point)
            self?.grab = nil
            self?.limit = nil
            self?.showingGrip = false
            view?.setGripVisible(false)
            self?.flush()
            if automatic {
                // The window server updates pressed buttons after dispatching mouse-up.
                DispatchQueue.main.async { [weak self] in self?.pointerMoved() }
            }
        }
        view.onAdjust = { [weak self] delta in
            guard let self, let divider = self.divider(for: key) else { return false }
            self.onGrab()
            self.pending = (key, divider.fraction + delta, divider)
            self.flush()
            return true
        }
        panel.contentView = view
        if !automatic { panels[key] = panel }
        return panel
    }

    private func handleFrame(_ divider: WindowLayout.Divider) -> CGRect {
        let bounds = divider.bounds
        let vertical = divider.axis == .columns
        let length = min(64, (vertical ? bounds.height : bounds.width))
        let rect = vertical
            ? CGRect(x: divider.coordinate - 10, y: bounds.midY - length / 2, width: 20, height: length)
            : CGRect(x: bounds.midX - length / 2, y: divider.coordinate - 10, width: length, height: 20)
        return WindowDisplay.appKitFrame(rect)
    }

    private func move(_ key: Handle, to point: CGPoint) {
        guard let grab, grab.handle == key, let divider = divider(for: key) else { return }
        if !manual, !showingGrip {
            let coordinate = divider.axis == .columns ? point.x : point.y
            guard abs(coordinate - grab.offset - divider.coordinate) >= 3 else { return }
            showingGrip = true
            (hoverPanel?.contentView as? DividerGrip)?.setGripVisible(true)
        }
        var point = point
        if divider.axis == .columns { point.x -= grab.offset } else { point.y -= grab.offset }
        var fraction = min(max(divider.axis.fraction(at: point, in: divider.bounds), 0.15), 0.85)
        if let limit {
            // Beyond the limit the line holds. Back inside it, forget the limit, so the next push is
            // asked again (answered at once if the window's limit is still known).
            if (fraction - limit.fraction) * limit.direction > 0 { fraction = limit.fraction } else { self.limit = nil }
        }
        if !manual, let seam = hoverSeam, let panel = hoverPanel, fraction.isFinite {
            // The line follows the pointer immediately; the windows catch up a few milliseconds later.
            let bounds = divider.bounds
            let length = divider.axis == .columns ? bounds.width : bounds.height
            let origin = divider.axis == .columns ? bounds.minX : bounds.minY
            let frame = WindowDisplay.appKitFrame(hoverBounds(seam, coordinate: origin + (length * fraction).rounded(.down)))
            if panel.frame != frame { panel.setFrame(frame, display: true) }
        }
        pending = (key, fraction, divider)
        flush()
    }

    private func flush() {
        guard !inFlight else { return }
        guard let sample = pending, let divider = divider(for: sample.handle) ?? sample.divider else {
            if grab == nil {
                realignHover()
                onSettled()
            }
            return
        }
        pending = nil
        let fraction = min(max(sample.fraction, 0.15), 0.85)
        let length = divider.axis == .columns ? divider.bounds.width : divider.bounds.height
        guard fraction.isFinite, abs(fraction - divider.fraction) * length >= 3 else {
            if grab == nil {
                realignHover()
                onSettled()
            }
            return
        }
        inFlight = true
        let handle = sample.handle
        onResize(handle.display, divider.id, fraction) { [weak self] applied in
            guard let self else { return }
            self.inFlight = false
            if let applied, self.grab?.handle == handle, abs(applied - fraction) * Double(length) > 1.5 {
                // A window would not go as far as asked. Hold the line there until the pointer comes back.
                if self.limit == nil {
                    self.log.notice("Divider: line held at \(String(format: "%.3f", applied), privacy: .public) (asked \(String(format: "%.3f", fraction), privacy: .public)): a window would not go further")
                }
                self.limit = (applied, fraction > applied ? 1 : -1)
            }
            self.flush()
        }
    }
}

private final class DividerGrip: NSView {
    let axis: SplitAxis
    let automatic: Bool
    private var grip: DividerGrip?
    /// Local spans along the seam where the hover line may draw (and receive clicks).
    var visibleRanges: [ClosedRange<CGFloat>]? { didSet { needsDisplay = true } }
    var onDown: ((CGPoint) -> Void)?
    var onDrag: ((CGPoint) -> Void)?
    var onUp: ((CGPoint) -> Void)?
    var onAdjust: ((Double) -> Bool)?
    /// Right-click or Control-click (location in this view), or the accessibility action (nil).
    var onMenu: ((NSPoint?) -> Void)?

    init(axis: SplitAxis, automatic: Bool = false) {
        self.axis = axis
        self.automatic = automatic
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(axis == .columns ? "Left and Right Zone Divider" : "Upper and Lower Zone Divider")
        setAccessibilityHelp("Drag to resize the zones on both sides. Right-click to combine them.")
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name: "Combine Zones") { [weak self] in
            self?.onMenu?(nil)
            return true
        }])
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: axis == .columns ? .resizeLeftRight : .resizeUpDown)
    }

    override func layout() {
        super.layout()
        if automatic, let grip {
            let size = axis == .columns ? CGSize(width: 20, height: min(64, bounds.height))
                : CGSize(width: min(64, bounds.width), height: 20)
            grip.frame = CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                                width: size.width, height: size.height)
        }
    }

    func setGripVisible(_ visible: Bool) {
        guard automatic else { return }
        if grip == nil, visible {
            let overlay = DividerGrip(axis: axis)
            overlay.setAccessibilityElement(false)
            overlay.alphaValue = 0
            grip = overlay
            addSubview(overlay)
            needsLayout = true
        }
        guard let grip else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = MotionPreference.reduce ? 0 : 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            grip.animator().alphaValue = visible ? 1 : 0
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if automatic, hit != nil, let visibleRanges {
            let local = convert(point, from: superview)
            let along = axis == .columns ? local.y : local.x
            guard visibleRanges.contains(where: { $0.contains(along) }) else { return nil }
        }
        return automatic && hit != nil ? self : hit
    }

    override func draw(_ dirtyRect: NSRect) {
        if automatic {
            let spans = visibleRanges ?? [0...(axis == .columns ? bounds.height : bounds.width)]
            for span in spans {
                let length = span.upperBound - span.lowerBound
                let band = axis == .columns
                    ? CGRect(x: 0, y: span.lowerBound, width: bounds.width, height: length)
                    : CGRect(x: span.lowerBound, y: 0, width: length, height: bounds.height)
                // A faint hit band keeps the visible part of the seam trackable; covered parts stay
                // fully transparent, so clicks there reach the window on top.
                HighlightPreference.nsColor.withAlphaComponent(0.025).setFill()
                band.fill()
                let line = axis == .columns
                    ? CGRect(x: bounds.midX - 1, y: band.minY, width: 2, height: band.height)
                    : CGRect(x: band.minX, y: bounds.midY - 1, width: band.width, height: 2)
                HighlightPreference.nsColor.withAlphaComponent(0.7).setFill()   // 30 % lighter than before
                NSBezierPath(roundedRect: line, xRadius: 1, yRadius: 1).fill()
            }
            return
        }
        let surface = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        NSColor.windowBackgroundColor.setFill()
        surface.fill()
        NSColor.separatorColor.setStroke()
        surface.stroke()
        let mark = axis == .columns
            ? CGRect(x: bounds.midX - 1.5, y: bounds.midY - 11, width: 3, height: 22)
            : CGRect(x: bounds.midX - 11, y: bounds.midY - 1.5, width: 22, height: 3)
        NSColor.secondaryLabelColor.setFill()
        NSBezierPath(roundedRect: mark, xRadius: 1.5, yRadius: 1.5).fill()
    }

    override func mouseDown(with event: NSEvent) {
        // Control-click is a right-click: the menu, not a drag.
        if event.modifierFlags.contains(.control) {
            onMenu?(convert(event.locationInWindow, from: nil))
            return
        }
        onDown?(pointer(for: event))
    }
    override func rightMouseDown(with event: NSEvent) { onMenu?(convert(event.locationInWindow, from: nil)) }
    override func mouseDragged(with event: NSEvent) { onDrag?(pointer(for: event)) }
    override func mouseUp(with event: NSEvent) { onUp?(pointer(for: event)) }
    override func accessibilityPerformIncrement() -> Bool { onAdjust?(0.02) ?? false }
    override func accessibilityPerformDecrement() -> Bool { onAdjust?(-0.02) ?? false }

    private func pointer(for event: NSEvent) -> CGPoint {
        if let point = event.cgEvent?.location { return point }
        let point = NSEvent.mouseLocation
        return CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
    }
}
