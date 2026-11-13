import AppKit
import SwiftUI

/// Small diagrams of a layout's zones, for menus (template `NSImage`) and SwiftUI.
enum LayoutThumbnail {
    /// A template image that draws lazily, so building a menu allocates no bitmaps.
    static func image(for layout: WindowLayout, size: CGSize = CGSize(width: 20, height: 13)) -> NSImage {
        let image = NSImage(size: size, flipped: true) { rect in
            NSColor.black.setStroke()
            for zone in layout.geometry(in: rect.insetBy(dx: 0.5, dy: 0.5)).zones {
                let path = NSBezierPath(roundedRect: zone.frame.insetBy(dx: 0.75, dy: 0.75), xRadius: 1.5, yRadius: 1.5)
                path.lineWidth = 1
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct LayoutThumbnailView: View {
    let layout: WindowLayout
    var fill: Color = .primary.opacity(0.10)
    var stroke: Color = .primary.opacity(0.55)
    var gap: CGFloat = 3
    var corner: CGFloat = 3

    var body: some View {
        Canvas { context, size in
            for zone in layout.geometry(in: CGRect(origin: .zero, size: size)).zones {
                let path = Path(roundedRect: zone.frame.insetBy(dx: gap / 2, dy: gap / 2), cornerRadius: corner)
                context.fill(path, with: .color(fill))
                context.stroke(path, with: .color(stroke), lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
    }
}
