import AppKit
import SwiftUI

/// The pill's shadow on a Mac with a touch screen, in a panel of its own directly under the pill's.
///
/// There, a pill that is still has a panel of exactly its own size (`StackPill.layoutPanel`): a finger never moves the
/// pointer onto the pill, so a larger panel couldn't let a tap beside the pill through to the window below. A shadow
/// drawn in that panel would be cut off at its edge. This panel is larger, never takes input, and shows nothing but the
/// shadow. The pill's own shape is cut out of it, because the glass above shows what is behind it.
@MainActor
final class PillShadow {
    private let panel: NSPanel
    private let caster = CALayer()
    private let outside = CAShapeLayer()

    init() {
        panel = ShadowPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.title = "Window Stack Shadow"
        panel.isFloatingPanel = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.setAccessibilityElement(false)
        let view = NSView()
        view.wantsLayer = true
        panel.contentView = view
        caster.shadowColor = NSColor.black.cgColor
        caster.shadowRadius = Self.radius
        caster.shadowOffset = CGSize(width: 0, height: -Self.down)
        outside.fillRule = .evenOdd
        caster.mask = outside
        view.layer?.addSublayer(caster)
    }

    /// The same shadow the pill draws itself where there is room for it (`StackBarContent`).
    static let radius: CGFloat = 7
    static let down: CGFloat = 2
    static let reach: CGFloat = 14

    /// The shadow of a pill of this shape at `pill`, in a panel at `frame` (both AppKit screen coordinates).
    func draw(_ shape: RoundedRectangle, at pill: CGRect, in frame: CGRect, opacity: Double) {
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        let local = pill.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let outline = shape.path(in: local).cgPath
        let ring = CGMutablePath()
        ring.addRect(local.insetBy(dx: -Self.reach, dy: -Self.reach))
        ring.addPath(outline)
        // Every step of the pill's motion sets these: no animation of their own.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        caster.frame = CGRect(origin: .zero, size: frame.size)
        caster.shadowPath = outline
        caster.shadowOpacity = Float(opacity)
        outside.frame = caster.bounds
        outside.contentsScale = panel.backingScaleFactor
        outside.path = ring
        CATransaction.commit()
    }

    var alpha: CGFloat {
        get { panel.alphaValue }
        set { if panel.alphaValue != newValue { panel.alphaValue = newValue } }
    }

    /// Directly under `pill`, at its level.
    func order(below pill: NSWindow) {
        if panel.level != pill.level { panel.level = pill.level }
        panel.order(.below, relativeTo: pill.windowNumber)
    }

    /// Also while Multisway is hidden (⌘H) and nothing is visible: AppKit would bring the panel back with the app.
    func hide() {
        panel.orderOut(nil)
    }

    func close() {
        panel.close()
    }

    #if DEBUG
    var state: String { "visible=\(panel.isVisible) level=\(panel.level.rawValue) alpha=\(panel.alphaValue) number=\(panel.windowNumber) frame=\(panel.frame)" }
    #endif
}

/// AppKit keeps a panel from reaching under the menu bar, and would push the shadow down from its pill (`StackPanel`).
private final class ShadowPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
