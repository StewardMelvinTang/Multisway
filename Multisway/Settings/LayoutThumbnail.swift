import AppKit
import SwiftUI

/// Small diagrams of a layout's zones, for menus (template `NSImage`) and SwiftUI.
enum LayoutThumbnail {
    /// A template image that draws lazily, so building a menu allocates no bitmaps.
    static func image(for layout: WindowLayout, size: CGSize = CGSize(width: 20, height: 13)) -> NSImage {
        template(size) { rect in
            for zone in layout.geometry(in: rect.insetBy(dx: 0.5, dy: 0.5)).zones {
                let path = NSBezierPath(roundedRect: zone.frame.insetBy(dx: 0.75, dy: 0.75), xRadius: 1.5, yRadius: 1.5)
                path.lineWidth = 1
                path.stroke()
            }
        }
    }

    /// The screen with this zone filled, as macOS shows the places for its own window tiling. `zone` is one of `WindowLayout.zones`.
    static func image(of zone: WindowLayout.Zone) -> NSImage {
        template(zoneSize) { rect in
            let screen = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
            screen.lineWidth = 1.2
            screen.stroke()
            let inner = rect.insetBy(dx: 2.75, dy: 2.75), share = CGAffineTransform(scaleX: inner.width / 1000, y: inner.height / 1000)
            let filled = zone.frame.applying(share).offsetBy(dx: inner.minX, dy: inner.minY)
            NSBezierPath(roundedRect: filled, xRadius: 1, yRadius: 1).fill()
        }
    }

    /// A symbol as wide as the pictures of zones, so the names beside them begin in one line.
    static func image(ofSymbol name: String) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        return template(zoneSize) { rect in
            let place = rect.insetBy(dx: (rect.width - symbol.size.width) / 2, dy: (rect.height - symbol.size.height) / 2)
            symbol.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    private static let zoneSize = CGSize(width: 20, height: 14)

    private static func template(_ size: CGSize, draw: @escaping (CGRect) -> Void) -> NSImage {
        let image = NSImage(size: size, flipped: true) { rect in
            NSColor.black.set()
            draw(rect)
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
