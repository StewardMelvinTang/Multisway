// Context previews for the Multisway icon pack, drawn with AppKit at real point sizes.
// usage:
//   previews menubar <pack> <out.png> <scale 1|2>
//   previews finder  <pack> <out.png>
//   previews symbols <pack> <out.png>
import AppKit

let args = CommandLine.arguments
let mode = args[1], pack = args[2], out = args[3]

func canvas(_ w: CGFloat, _ h: CGFloat, scale: CGFloat, _ draw: () -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(h * scale), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: w, height: h)
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx
    draw()
    NSGraphicsContext.restoreGraphicsState()
    let srgb = rep.retagging(with: .sRGB) ?? rep
    try! srgb.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    print("wrote \(out) \(rep.pixelsWide)x\(rep.pixelsHigh)")
}

func text(_ s: String, _ p: NSPoint, size: CGFloat = 11, weight: NSFont.Weight = .regular, color: NSColor = .black) {
    (s as NSString).draw(at: p, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
}

func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
    let o = NSImage(size: image.size)
    o.lockFocus()
    image.draw(in: NSRect(origin: .zero, size: image.size))
    color.set()
    NSRect(origin: .zero, size: image.size).fill(using: .sourceAtop)
    o.unlockFocus()
    return o
}

/// Load an image set exactly the way the app will: 1x + 2x reps, logical size from the 1x file.
func imageSet(_ dir: String, _ base: String) -> NSImage {
    let one = NSImageRep(contentsOfFile: "\(dir)/\(base).png")!
    let two = NSImageRep(contentsOfFile: "\(dir)/\(base)@2x.png")!
    let size = NSSize(width: one.pixelsWide, height: one.pixelsHigh)
    one.size = size; two.size = size
    let img = NSImage(size: size)
    img.addRepresentations([one, two])
    img.isTemplate = true
    return img
}

func appIcon(pt: Int) -> NSImage {
    let dir = "\(pack)/macOS/Assets.xcassets/AppIcon.appiconset"
    let img = NSImage(size: NSSize(width: pt, height: pt))
    for (f, _) in [("icon_\(pt)x\(pt).png", 1), ("icon_\(pt)x\(pt)@2x.png", 2)] {
        if let r = NSImageRep(contentsOfFile: "\(dir)/\(f)") { r.size = img.size; img.addRepresentation(r) }
    }
    return img
}

func sysIcon(_ path: String) -> NSImage { NSWorkspace.shared.icon(forFile: path) }

switch mode {
case "menubar":
    let scale = CGFloat(Double(args[4])!)
    let glyph = imageSet("\(pack)/macOS/Assets.xcassets/MenuBarIcon.imageset", "MenuBarIcon")
    let current = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil)!
    let neighbours = ["magnifyingglass", "wifi", "battery.75percent", "switch.2"].map { NSImage(systemSymbolName: $0, accessibilityDescription: nil)! }
    struct T { let name: String; let bar: NSColor; let fg: NSColor; let hl: NSColor?; let sel: NSColor? }
    let themes = [
        T(name: "Light", bar: NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1), fg: NSColor(white: 0, alpha: 0.85), hl: nil, sel: nil),
        T(name: "Dark", bar: NSColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 1), fg: NSColor(white: 1, alpha: 0.9), hl: nil, sel: nil),
        T(name: "Light, selected", bar: NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1), fg: NSColor(white: 0, alpha: 0.85), hl: NSColor(white: 0, alpha: 0.12), sel: NSColor(white: 0, alpha: 0.85)),
        T(name: "Dark, selected", bar: NSColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 1), fg: NSColor(white: 1, alpha: 0.9), hl: NSColor(white: 1, alpha: 0.22), sel: NSColor(white: 1, alpha: 0.95)),
        T(name: "Accent, selected", bar: NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1), fg: NSColor(white: 0, alpha: 0.85), hl: NSColor(srgbRed: 0.04, green: 0.42, blue: 0.95, alpha: 1), sel: .white),
        T(name: "Photo wallpaper", bar: NSColor(srgbRed: 0.55, green: 0.62, blue: 0.70, alpha: 1), fg: NSColor(white: 1, alpha: 0.95), hl: nil, sel: nil),
    ]
    let barH: CGFloat = 24, gap: CGFloat = 8, labelW: CGFloat = 120
    let W: CGFloat = 640, H: CGFloat = CGFloat(themes.count) * (barH + gap) + 62
    canvas(W, H, scale: scale) {
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        text("Multisway menu bar glyph — \(Int(scale))x pixels (view at 100%\(scale == 2 ? " on a Retina display" : ""))", NSPoint(x: 10, y: H - 20), size: 11, weight: .semibold)
        text("current", NSPoint(x: labelW + 84, y: H - 38), size: 9, color: .gray)
        text("new", NSPoint(x: labelW + 132, y: H - 38), size: 9, weight: .semibold, color: .darkGray)
        text("Neighbours are live SF Symbols: magnifyingglass, wifi, rectangle.split.2x1 (current Multisway item), battery.75percent, switch.2", NSPoint(x: 10, y: 4), size: 8, color: .gray)
        for (i, t) in themes.enumerated() {
            let y = H - 46 - CGFloat(i + 1) * (barH + gap) + gap
            t.bar.setFill(); NSRect(x: labelW, y: y, width: W - labelW, height: barH).fill()
            text(t.name, NSPoint(x: 10, y: y + 5), size: 11, weight: .medium)
            var x = labelW + 14
            ("Thu 12 Nov  9:41" as NSString).draw(at: NSPoint(x: W - 120, y: y + 4), withAttributes: [.font: NSFont.menuBarFont(ofSize: 0), .foregroundColor: t.fg])
            for img in neighbours.prefix(2) { tinted(img, t.fg).draw(in: NSRect(x: x, y: y + (barH - img.size.height) / 2, width: img.size.width, height: img.size.height)); x += img.size.width + 22 }
            // current symbol
            tinted(current, t.fg).draw(in: NSRect(x: x, y: y + (barH - current.size.height) / 2, width: current.size.width, height: current.size.height)); x += current.size.width + 22
            // new glyph (status item squareLength = 24pt slot)
            let slot = NSRect(x: x - 4, y: y + 2, width: glyph.size.width + 8, height: barH - 4)
            var fg = t.fg
            if let hl = t.hl { hl.setFill(); NSBezierPath(roundedRect: slot, xRadius: 5, yRadius: 5).fill(); fg = t.sel ?? fg }
            tinted(glyph, fg).draw(in: NSRect(x: x, y: y + (barH - glyph.size.height) / 2, width: glyph.size.width, height: glyph.size.height))
            x += glyph.size.width + 22
            for img in neighbours.suffix(2) { tinted(img, t.fg).draw(in: NSRect(x: x, y: y + (barH - img.size.height) / 2, width: img.size.width, height: img.size.height)); x += img.size.width + 22 }
        }
    }

case "finder":
    let neighbours = ["/System/Applications/Notes.app", "/Applications/Safari.app", "/System/Applications/Preview.app", "/System/Applications/System Settings.app"]
    let W: CGFloat = 760, H: CGFloat = 560
    canvas(W, H, scale: 2) {
        NSColor(white: 0.96, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        text("Multisway app icon in context (2x pixels; view at 100% on Retina)", NSPoint(x: 14, y: H - 24), size: 12, weight: .semibold)
        for (j, dark) in [false, true].enumerated() {
            let x0: CGFloat = 14 + CGFloat(j) * 372, top = H - 44
            let win = NSRect(x: x0, y: 170, width: 358, height: top - 170)
            (dark ? NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1) : NSColor.white).setFill()
            NSBezierPath(roundedRect: win, xRadius: 10, yRadius: 10).fill()
            let fg: NSColor = dark ? .white : .black
            text(dark ? "Finder · icon view · Dark" : "Finder · icon view · Light", NSPoint(x: x0 + 12, y: top - 22), size: 11, weight: .semibold, color: fg.withAlphaComponent(0.7))
            // icon view, 64 pt icons
            let apps: [(String, NSImage)] = [("Multisway", appIcon(pt: 128))] + neighbours.map { (URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent, sysIcon($0)) }
            for (i, a) in apps.enumerated() {
                let col = CGFloat(i % 3), row = CGFloat(i / 3)
                let r = NSRect(x: x0 + 24 + col * 110, y: top - 120 - row * 112, width: 64, height: 64)
                if i == 0 { NSColor.controlAccentColor.withAlphaComponent(0.18).setFill(); NSBezierPath(roundedRect: r.insetBy(dx: -6, dy: -6), xRadius: 6, yRadius: 6).fill() }
                a.1.draw(in: r)
                let p = NSMutableParagraphStyle(); p.alignment = .center
                (a.0 as NSString).draw(in: NSRect(x: r.minX - 20, y: r.minY - 20, width: 104, height: 16), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: fg, .paragraphStyle: p])
            }
            // list view rows, 16 pt
            for (i, a) in [("Multisway", appIcon(pt: 16)), ("Notes", sysIcon(neighbours[0])), ("Safari", sysIcon(neighbours[1]))].enumerated() {
                let y = 186 + CGFloat(2 - i) * 22
                if i == 0 { NSColor.controlAccentColor.setFill(); NSBezierPath(roundedRect: NSRect(x: x0 + 8, y: y - 3, width: 342, height: 21), xRadius: 4, yRadius: 4).fill() }
                a.1.draw(in: NSRect(x: x0 + 16, y: y, width: 16, height: 16))
                text(a.0, NSPoint(x: x0 + 40, y: y), size: 12, color: i == 0 ? .white : fg)
                text("Application", NSPoint(x: x0 + 240, y: y), size: 12, color: i == 0 ? .white : fg.withAlphaComponent(0.5))
            }
        }
        // Dock strip
        let dock = NSRect(x: 120, y: 30, width: 520, height: 96)
        NSColor(srgbRed: 0.42, green: 0.5, blue: 0.62, alpha: 1).setFill(); NSRect(x: 14, y: 14, width: W - 28, height: 140).fill()
        text("Dock · 64 pt", NSPoint(x: 24, y: 128), size: 11, weight: .semibold, color: .white)
        NSColor(white: 1, alpha: 0.35).setFill(); NSBezierPath(roundedRect: dock, xRadius: 22, yRadius: 22).fill()
        let dockApps = [sysIcon("/System/Library/CoreServices/Finder.app"), sysIcon(neighbours[1]), appIcon(pt: 128), sysIcon(neighbours[0]), sysIcon(neighbours[2]), sysIcon(neighbours[3])]
        for (i, img) in dockApps.enumerated() { img.draw(in: NSRect(x: dock.minX + 16 + CGFloat(i) * 84, y: dock.minY + 16, width: 64, height: 64)) }
    }

case "symbols":
    struct Row { let feature: String; let status: String; let name: String; let custom: Bool }
    let rows = [
        Row(feature: "Stack switching", status: "Working", name: "ms.stack.switch", custom: true),
        Row(feature: "Stack switching (selected)", status: "Working", name: "ms.stack.switch.fill", custom: true),
        Row(feature: "Zones (custom zones)", status: "In development", name: "rectangle.split.3x1", custom: false),
        Row(feature: "Split horizontally", status: "In development", name: "rectangle.split.1x2", custom: false),
        Row(feature: "Split vertically", status: "In development", name: "rectangle.split.2x1", custom: false),
        Row(feature: "Linked resize", status: "In development", name: "ms.zones.linked", custom: true),
        Row(feature: "Linked resize (active)", status: "In development", name: "ms.zones.linked.fill", custom: true),
        Row(feature: "Presets", status: "In development", name: "rectangle.3.group", custom: false),
        Row(feature: "Saved layouts", status: "In development", name: "square.and.arrow.down.on.square", custom: false),
        Row(feature: "Workspace profiles", status: "Planned", name: "rectangle.stack.badge.person.crop", custom: false),
    ]
    let rowH: CGFloat = 30, W: CGFloat = 760, H: CGFloat = CGFloat(rows.count) * rowH + 70
    canvas(W, H, scale: 2) {
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        text("Multisway in-app symbol map (16 pt, 2x pixels)", NSPoint(x: 14, y: H - 26), size: 13, weight: .semibold)
        for (k, h) in ["Feature", "Status", "Light", "Dark", "Source"].enumerated() {
            text(h, NSPoint(x: [14, 210, 330, 380, 440][k], y: H - 52), size: 10, weight: .semibold, color: .gray)
        }
        for (i, r) in rows.enumerated() {
            let y = H - 60 - CGFloat(i + 1) * rowH
            text(r.feature, NSPoint(x: 14, y: y + 8), size: 12)
            let sc: NSColor = r.status == "Working" ? NSColor(srgbRed: 0.08, green: 0.55, blue: 0.4, alpha: 1) : (r.status == "Planned" ? .gray : NSColor(srgbRed: 0.75, green: 0.5, blue: 0.0, alpha: 1))
            text(r.status, NSPoint(x: 210, y: y + 8), size: 11, weight: .medium, color: sc)
            let img: NSImage
            if r.custom { img = imageSet("\(pack)/ui/Symbols.xcassets/\(r.name).imageset", r.name) }
            else {
                guard let s = NSImage(systemSymbolName: r.name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) else {
                    text("MISSING \(r.name)", NSPoint(x: 330, y: y + 8), color: .red); continue }
                img = s
            }
            let ir = NSRect(x: 330 + (16 - img.size.width) / 2, y: y + 6 + (16 - img.size.height) / 2, width: img.size.width, height: img.size.height)
            tinted(img, NSColor(white: 0, alpha: 0.85)).draw(in: ir)
            NSColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 1).setFill(); NSRect(x: 372, y: y + 2, width: 40, height: rowH - 4).fill()
            tinted(img, NSColor(white: 1, alpha: 0.9)).draw(in: ir.offsetBy(dx: 50, dy: 0))
            text(r.custom ? "custom · \(r.name)" : "SF Symbol · \(r.name)", NSPoint(x: 440, y: y + 8), size: 10, color: r.custom ? NSColor(srgbRed: 0.08, green: 0.5, blue: 0.4, alpha: 1) : .darkGray)
        }
    }
default: print("unknown mode")
}
