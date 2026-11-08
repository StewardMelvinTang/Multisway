import CoreGraphics
import Foundation

enum ZoneSide: String, CaseIterable, Sendable {
    case left = "Left"
    case right = "Right"
}

struct ZoneID: Hashable, Sendable {
    let display: UInt32
    let side: ZoneSide
}

enum WindowLayout: String, CaseIterable, Sendable {
    case halves = "Equal Halves"
    case wideRight = "Narrow Left / Wide Right"

    func side(at point: CGPoint, in usableBounds: CGRect) -> ZoneSide? {
        guard usableBounds.contains(point) else { return nil }
        return frame(for: .left, in: usableBounds).contains(point) ? .left : .right
    }

    func frame(for side: ZoneSide, in usableBounds: CGRect) -> CGRect {
        let ratio = self == .halves ? 0.5 : 0.4
        let leftWidth = (usableBounds.width * ratio).rounded(.down)
        switch side {
        case .left:
            return CGRect(x: usableBounds.minX, y: usableBounds.minY,
                          width: leftWidth, height: usableBounds.height)
        case .right:
            return CGRect(x: usableBounds.minX + leftWidth, y: usableBounds.minY,
                          width: usableBounds.width - leftWidth, height: usableBounds.height)
        }
    }
}

extension CGRect {
    func matchesWindowFrame(_ other: CGRect) -> Bool {
        let tolerance: CGFloat = 2
        return abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(maxX - other.maxX) <= tolerance && abs(maxY - other.maxY) <= tolerance
    }
}
