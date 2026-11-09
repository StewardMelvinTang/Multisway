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
