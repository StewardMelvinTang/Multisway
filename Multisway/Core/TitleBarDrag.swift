import CoreGraphics

struct TitleBarDrag {
    let start: CGPoint
    let frame: CGRect

    func hasMoved(window: CGRect, pointer: CGPoint) -> Bool {
        let dx = pointer.x - start.x
        let dy = pointer.y - start.y
        guard dx * dx + dy * dy >= 36 else { return false }
        if abs(window.width - frame.width) > 2 || abs(window.height - frame.height) > 2 {
            // Some apps restore a zoomed window as soon as its title bar moves.
            // Require a title-bar grab and a matching cursor anchor to exclude edge resizing.
            let grabY = start.y - frame.minY
            let grabX = start.x - frame.minX
            guard (6...48).contains(grabY), grabX > 12, grabX < frame.width - 12,
                  abs(window.width - frame.width) >= 24, abs(window.height - frame.height) >= 24
            else { return false }
            let anchorX = window.minX + (grabX / frame.width) * window.width
            return abs(pointer.x - anchorX) <= 40 && abs(pointer.y - window.minY - grabY) <= 12
        }
        let windowDX = window.minX - frame.minX
        let windowDY = window.minY - frame.minY
        return windowDX * windowDX + windowDY * windowDY >= 16
            && windowDX * dx + windowDY * dy > 0
    }

    func movedOrigin(at pointer: CGPoint) -> CGPoint {
        CGPoint(x: frame.minX + pointer.x - start.x, y: frame.minY + pointer.y - start.y)
    }

    func restoredFrame(size: CGSize, at pointer: CGPoint, in bounds: CGRect) -> CGRect {
        let fraction = (start.x - frame.minX) / frame.width
        let x = pointer.x - size.width * fraction
        let y = max(bounds.minY, pointer.y - (start.y - frame.minY))
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}

struct DragSnapSelection {
    private(set) var wasEngaged = false
    private var anchor: ZoneID?

    mutating func update(at point: CGPoint, flags: CGEventFlags, layout: DisplayLayouts,
                         displays: [WindowDisplay], moving: Bool) -> SnapRegion? {
        let shifting = flags.contains(.maskShift)
        wasEngaged = wasEngaged || shifting
        let combining = shifting && flags.contains(.maskCommand)
        if !combining { anchor = nil }
        guard shifting, moving, let display = displays.first(where: { $0.usableBounds.contains(point) }),
              let region = layout.layout(for: display.id).region(from: anchor, to: point, on: display)
        else { return nil }
        if combining && anchor?.display != display.id { anchor = region.id }
        return region
    }
}

extension TitleBarDrag {
    /// A window on screen as the window server lists it (front to back).
    struct ServerWindow: Equatable, Sendable {
        let number: UInt32
        let pid: Int32
        let frame: CGRect
        let layer: Int
        var alpha: Double = 1
    }

    /// The level of pop-up and context menus (`CGWindowLevelForKey(.popUpMenuWindow)`); Multisway's own panels
    /// stay far below it.
    static let menuLayer = 101

    /// The window a press lands on when macOS says which one takes it (`hit`, `pressedWindow(at:)`): that window when it
    /// is an ordinary one (layer 0) of another app. A menu, or a panel that takes clicks, stops there: the window
    /// below it isn't pressed. An overlay that lets clicks through (Skydive's, over the whole display at layer 102)
    /// is never `hit`, whatever its layer.
    static func pressTarget(hit: ServerWindow, own: Int32) -> ServerWindow? {
        hit.layer == 0 && hit.pid != own ? hit : nil
    }

    /// The window a left press at `point` lands on when macOS didn't say (no `hit`), judged by the layers alone: the
    /// front-most ordinary window (layer 0) there, unless it is Multisway's own (`own`), or a menu lies over it. A press on a menu item
    /// (Multisway's tab menu, a divider's menu, another app's menu) chooses that item; it never begins a drag of
    /// the window under the menu. Invisible windows and the panels between menus and ordinary windows (pills,
    /// overlays, which let clicks through) are looked through, as before.
    static func pressTarget(at point: CGPoint, in windows: [ServerWindow], own: Int32) -> ServerWindow? {
        for window in windows where window.alpha != 0 && window.frame.contains(point) {
            if window.layer >= menuLayer { return nil }
            guard window.layer == 0 else { continue }
            return window.pid == own ? nil : window
        }
        return nil
    }
}
