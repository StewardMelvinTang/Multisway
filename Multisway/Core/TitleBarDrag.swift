import CoreGraphics

struct TitleBarDrag {
    let start: CGPoint
    let frame: CGRect

    var startsInTitleBar: Bool {
        frame.contains(start) && start.y - frame.minY < 52
    }

    func hasMoved(window: CGRect, pointer: CGPoint) -> Bool {
        let dx = pointer.x - start.x
        let dy = pointer.y - start.y
        guard dx * dx + dy * dy >= 36,
              abs(window.width - frame.width) <= 2, abs(window.height - frame.height) <= 2 else { return false }
        let windowDX = window.minX - frame.minX
        let windowDY = window.minY - frame.minY
        return windowDX * windowDX + windowDY * windowDY >= 16
            && windowDX * dx + windowDY * dy > 0
    }

    func restoredFrame(size: CGSize, at pointer: CGPoint, in bounds: CGRect) -> CGRect {
        let fraction = (start.x - frame.minX) / frame.width
        let x = pointer.x - size.width * fraction
        let y = max(bounds.minY, pointer.y - (start.y - frame.minY))
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}

struct DragSnapModifier {
    private(set) var shifting: Bool
    private(set) var wasEngaged: Bool

    init(shifting: Bool) {
        self.shifting = shifting
        wasEngaged = shifting
    }

    mutating func update(shifting: Bool) {
        self.shifting = shifting
        wasEngaged = wasEngaged || shifting
    }
}
