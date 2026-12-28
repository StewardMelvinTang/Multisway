import SwiftUI

/// What is on a small picture of a Mac's display at one moment. A script (`SettingsPictures`) turns the time into a scene,
/// and `MiniDesktop` draws it.
struct MiniScene {
    typealias Kind = MiniWindow.Kind

    struct Window: Identifiable {
        let kind: Kind
        var frame: CGRect
        /// The one with the highest depth is in front.
        var depth: Double
        /// Held by its title bar (0…1): a deeper shadow.
        var lifted = 0.0
        var opacity = 1.0
        var scale = 1.0
        /// Under a tab bar its upper corners are filled.
        var underTabs = false
        /// The same window once more, where it was at the beginning, while the end of the script fades into it.
        var isNext = false

        var id: String { "\(kind) \(isNext)" }
    }

    /// The pill or the tab bar of the stack in `zone`.
    struct Bar: Identifiable {
        struct Tab: Identifiable {
            let kind: Kind
            /// 0…1 while it joins or leaves the stack.
            var presence = 1.0
            /// 0…1 while its window is dragged elsewhere.
            var dimmed = 0.0

            var id: Kind { kind }
        }

        let id: String
        let zone: CGRect
        let style: StackStyle
        var tabs: [Tab]
        /// Where the selected tab's mark is, in tabs from the first one. In between while it slides.
        var selection: Double
        /// 0…1 while the pill opens under the pointer.
        var expansion = 0.0
        var opacity = 1.0
        /// Where the middle of the pill was dragged to. Nil at the top of its zone.
        var place: CGPoint?
        /// 0…1 as the pill stands up at the right side of its zone.
        var upright = 0.0
    }

    /// A zone lit up under a dragged window or tab.
    struct Highlight: Identifiable {
        let title: String
        let frame: CGRect
        let amount: Double

        var id: String { title }
    }

    /// A tab pulled out of its stack: its app's icon under the pointer, as `TabLift` shows it.
    struct Carried {
        let kind: Kind
        /// 0…1 as it leaves the bar.
        let shown: Double
        /// Over another zone it grows. Far enough from its bar it turns into a window's outline.
        var overZone = 0.0
        var floating = 0.0
    }

    struct Caption: Equatable {
        /// The keys it is about, and which of them are held.
        struct Key: Equatable, Identifiable {
            let symbol: String
            let held: Bool

            var id: String { symbol }
        }

        var keys: [Key] = []
        let text: String
    }

    var windows: [Window]
    var bars: [Bar] = []
    var highlights: [Highlight] = []
    var carried: Carried?
    var pointer: CGPoint
    /// 0…1 while the button is down.
    var pressed = 0.0
    var caption: Caption?
    /// 0…1 while the caption changes.
    var captionShown = 1.0
}

/// Where things are in the picture, in points from its upper left corner.
enum MiniLayout {
    static let size = CGSize(width: 540, height: 212)
    /// The display goes on below the picture.
    static let display = CGRect(x: 25, y: 3, width: 490, height: 330)
    static let screen = display.insetBy(dx: 7, dy: 7)
    static let menuBar: CGFloat = 16
    /// What windows can use.
    static let area = CGRect(x: screen.minX, y: screen.minY + menuBar, width: screen.width, height: screen.height - menuBar)
    static let tabBar: CGFloat = 21

    /// Columns `from…to` of `count` equal ones.
    static func columns(_ from: Int, _ to: Int, of count: Int) -> CGRect {
        let width = area.width / CGFloat(count)
        return CGRect(x: area.minX + CGFloat(from) * width, y: area.minY, width: CGFloat(to - from + 1) * width, height: area.height)
    }
}

/// How the scripts turn a time into positions.
enum MiniMotion {
    /// 0…1 across `from…to`, slow at both ends.
    static func ramp(_ time: Double, _ from: Double, _ to: Double) -> Double {
        let x = min(max((time - from) / (to - from), 0), 1)
        return x * x * x * (x * (6 * x - 15) + 10)
    }

    /// Up at `on`, down again at `off`.
    static func pulse(_ time: Double, _ on: Double, _ off: Double, over: Double = 0.16) -> Double {
        min(ramp(time, on, on + over), 1 - ramp(time, off, off + over))
    }

    /// 0…1 from `start` on, a little past 1 and back, as a spring.
    static func spring(_ time: Double, _ start: Double, response: Double = 0.34) -> Double {
        let t = time - start
        guard t > 0 else { return 0 }
        let omega = 2 * Double.pi / response, damping = 0.72
        let decay = exp(-damping * omega * t), wave = omega * (1 - damping * damping).squareRoot() * t
        return 1 - decay * (cos(wave) + damping / (1 - damping * damping).squareRoot() * sin(wave))
    }

    static func mix(_ from: CGFloat, _ to: CGFloat, _ amount: Double) -> CGFloat { from + (to - from) * amount }

    static func mix(_ from: CGRect, _ to: CGRect, _ amount: Double) -> CGRect {
        CGRect(x: mix(from.minX, to.minX, amount), y: mix(from.minY, to.minY, amount),
               width: mix(from.width, to.width, amount), height: mix(from.height, to.height, amount))
    }

    /// The point on a path of (time, place) stops. The hand slows down at each of them and swings out a little on the way.
    static func point(on path: [(Double, CGPoint)], at time: Double) -> CGPoint {
        guard var last = path.first else { return .zero }
        for stop in path.dropFirst() {
            if time < stop.0 {
                let x = ramp(time, last.0, stop.0), swing = sin(.pi * x) * 0.06
                let dx = stop.1.x - last.1.x, dy = stop.1.y - last.1.y
                return CGPoint(x: last.1.x + dx * x - dy * swing, y: last.1.y + dy * x + dx * swing)
            }
            last = stop
        }
        return last.1
    }
}

extension MiniScene.Bar {
    /// How many tabs lie before `kind`. A tab that is coming or going counts in part.
    static func position(of kind: MiniScene.Kind, in tabs: [Tab]) -> Double {
        tabs.prefix { $0.kind != kind }.reduce(0) { $0 + $1.presence }
    }

    var count: Double { max(1, tabs.reduce(0) { $0 + $1.presence }) }
    /// The round button for the other style, and on the open pill the one that hides it.
    var controls: CGFloat { style == .tabBar ? 19 : 34 * expansion }

    /// The bar itself. A pill opens as far as its zone allows.
    var frame: CGRect {
        guard style == .pill else { return CGRect(x: zone.minX, y: zone.minY, width: zone.width, height: MiniLayout.tabBar) }
        return upright == 0 ? flat : MiniMotion.mix(flat, standing, upright)
    }

    /// The pill along the top, and the one at the side.
    var flat: CGRect {
        let height = 21 + 2.5 * expansion
        let width = min(zone.width - 12, (22 + 70 * expansion) * count + controls + 6)
        let x = min(max((place?.x ?? zone.midX) - width / 2, zone.minX + 6), zone.maxX - 6 - width)
        return CGRect(x: x, y: max((place?.y ?? 0) - height / 2, zone.minY + 5), width: width, height: height)
    }
    var standing: CGRect {
        let width = 21 + 77 * expansion, height = rowHeight * count + 18 * expansion + 6
        return CGRect(x: zone.maxX - 5 - width, y: max((place?.y ?? zone.midY) - height / 2, zone.minY + 5), width: width, height: height)
    }
    /// The height of an app in the pill at the side.
    var rowHeight: CGFloat { 22 + 1.5 * expansion }

    /// Where the first tab starts in the bar, and the width of each.
    var tabStart: CGFloat { style == .tabBar ? 6 : 3 }
    var tabWidth: CGFloat { max(0, (style == .tabBar ? frame : flat).width - controls - 2 * tabStart) / count }

    /// The middle of a tab, in the picture.
    func middle(of kind: MiniScene.Kind) -> CGPoint {
        CGPoint(x: frame.minX + tabStart + (Self.position(of: kind, in: tabs) + 0.5) * tabWidth, y: frame.midY)
    }
}

// MARK: - Drawing

/// Draws a `MiniScene`: the upper part of a display that fades out below, with nothing painted around it.
struct MiniDesktop: View {
    let scene: MiniScene
    @Environment(\.colorScheme) private var scheme

    private var isDark: Bool { scheme == .dark }
    private var accent: Color { HighlightPreference.color }

    var body: some View {
        ZStack(alignment: .topLeading) {
            display
                // One picture first: masked one by one, the windows would shine through each other below.
                .compositingGroup()
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0.74), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
            if let caption = scene.caption {
                MiniCaption(caption: caption)
                    .opacity(scene.captionShown)
                    .frame(width: MiniLayout.size.width, height: MiniLayout.size.height - 3, alignment: .bottom)
            }
            pointer
        }
        .frame(width: MiniLayout.size.width, height: MiniLayout.size.height, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
    }

    private var display: some View {
        ZStack(alignment: .topLeading) {
            MiniDisplay(app: scene.windows.max { $0.depth < $1.depth }?.kind.app ?? "Finder").equatable()
            ZStack(alignment: .topLeading) {
                ForEach(scene.windows) { window($0).zIndex($0.depth) }
                ForEach(scene.bars) { MiniBar(bar: $0).zIndex(20) }
                ForEach(scene.highlights) { highlight($0).zIndex(21) }
            }
            .frame(width: MiniLayout.size.width, height: MiniLayout.size.height, alignment: .topLeading)
            .mask(alignment: .topLeading) {
                Rectangle().frame(width: MiniLayout.screen.width, height: MiniLayout.screen.height)
                    .offset(x: MiniLayout.screen.minX, y: MiniLayout.screen.minY)
            }
            if let carried = scene.carried, carried.shown > 0 { self.carried(carried) }
        }
        .frame(width: MiniLayout.size.width, height: MiniLayout.size.height, alignment: .topLeading)
    }

    private func window(_ window: MiniScene.Window) -> some View {
        MiniWindow(kind: window.kind, isDark: isDark, underTabs: window.underTabs).equatable()
            .frame(width: window.frame.width, height: window.frame.height)
            .shadow(color: .black.opacity(isDark ? 0.5 : 0.22 + 0.12 * window.lifted), radius: 4 + 7 * window.lifted, y: 2 + 5 * window.lifted)
            .scaleEffect(window.scale)
            .opacity(window.opacity)
            .offset(x: window.frame.minX, y: window.frame.minY)
    }

    private func highlight(_ highlight: MiniScene.Highlight) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        return shape.fill(accent.opacity(0.24))
            .overlay { shape.strokeBorder(accent, lineWidth: 1.5) }
            .overlay(alignment: .top) {
                Text(highlight.title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(isDark ? Color(white: 0.2) : .white, in: Capsule())
                    .offset(y: 104)
            }
            .frame(width: highlight.frame.width - 5, height: highlight.frame.height - 5)
            .offset(x: highlight.frame.minX + 2.5, y: highlight.frame.minY + 2.5)
            .opacity(highlight.amount)
    }

    private func carried(_ tab: MiniScene.Carried) -> some View {
        let nothing = 1 - min(1, max(tab.overZone, tab.floating)), free = tab.floating > 0.5
        let outline = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return VStack(spacing: 3 + 5 * tab.overZone) {
            ZStack {
                outline.fill(isDark ? Color(white: 0.18) : .white)
                    .overlay { outline.strokeBorder(accent, style: StrokeStyle(lineWidth: 1.5, dash: [3.5, 2.2])) }
                    .frame(width: 41, height: 32)
                    .scaleEffect(0.6 + 0.4 * tab.floating)
                    .opacity(min(1, tab.floating))
                Image(tab.kind.icon).resizable()
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.3), radius: 4 + 3 * tab.overZone, y: 2 + 2 * tab.overZone)
                    .scaleEffect((0.7 + 0.3 * tab.shown) * (1 + 0.35 * tab.overZone - 0.3 * tab.floating))
            }
            .frame(width: 41, height: 32)
            Text(free ? "Floating window" : tab.kind.title)
                .font(.system(size: 8.5, weight: free ? .semibold : .medium))
                .fixedSize()
                .padding(.horizontal, 7).padding(.vertical, 2.5)
                .background(isDark ? Color(white: 0.2) : .white, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(free ? accent.opacity(0.8) : Color.primary.opacity(0.12), lineWidth: free ? 1.2 : 0.5)
                }
        }
        .opacity(min(1, tab.shown) * (1 - 0.45 * nothing))
        // The middle of the icon is where the pointer is.
        .frame(width: 120, height: 70, alignment: .top)
        .offset(x: scene.pointer.x - 60, y: scene.pointer.y - 16)
    }

    private var pointer: some View {
        ZStack {
            PointerShape().stroke(.white, style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
            PointerShape().fill(.black)
        }
        .frame(width: 12, height: 18)
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        .scaleEffect(1 - 0.12 * scene.pressed, anchor: .topLeading)
        .offset(x: scene.pointer.x, y: scene.pointer.y)
    }
}

/// The macOS pointer, its tip in the upper left corner.
private struct PointerShape: Shape {
    func path(in rect: CGRect) -> Path {
        let corners: [(CGFloat, CGFloat)] = [(0, 0), (0, 16.2), (3.9, 12.7), (6.5, 18), (9.1, 16.9), (6.7, 11.7), (12, 11.5)]
        var path = Path()
        path.addLines(corners.map { CGPoint(x: rect.minX + $0.0 / 12 * rect.width, y: rect.minY + $0.1 / 18 * rect.height) })
        path.closeSubpath()
        return path
    }
}

/// The display: its frame, the desktop picture and the menu bar of `app`.
private struct MiniDisplay: View, Equatable {
    let app: String
    @Environment(\.colorScheme) private var scheme

    nonisolated static func == (one: Self, other: Self) -> Bool { one.app == other.app }

    var body: some View {
        let screen = MiniLayout.screen, display = MiniLayout.display
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(Color(white: 0.04))
                .overlay {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(Color(white: scheme == .dark ? 0.42 : 0.3), lineWidth: 1)
                }
                .frame(width: display.width, height: display.height)
                .offset(x: display.minX, y: display.minY)
            MiniWallpaper(isDark: scheme == .dark)
                .frame(width: screen.width, height: screen.height)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .offset(x: screen.minX, y: screen.minY)
            HStack(spacing: 7) {
                Text(app).fontWeight(.bold)
                ForEach(["File", "Edit", "View", "Window"], id: \.self) { Text($0) }
                Spacer()
                Image("MenuBarIcon").resizable().renderingMode(.template).frame(width: 9.5, height: 8.5)
                Image(systemName: "battery.75percent")
                Image(systemName: "wifi")
                Text("Thu 17 Dec  10:24")
            }
            .font(.system(size: 7, weight: .medium))
            .foregroundStyle(.white)
            .padding(.leading, 13).padding(.trailing, 11)
            .frame(width: screen.width, height: MiniLayout.menuBar)
            .offset(x: screen.minX, y: screen.minY)
            // The camera housing: twice as wide as high, in the middle of the menu bar.
            Capsule().fill(.black)
                .frame(width: 20, height: 10)
                .offset(x: screen.midX - 10, y: screen.minY + 3)
        }
        .frame(width: MiniLayout.size.width, height: MiniLayout.size.height, alignment: .topLeading)
        .drawingGroup()
    }
}

/// The desktop picture: two peaks in the first light, over a lake.
private struct MiniWallpaper: View {
    let isDark: Bool

    var body: some View {
        Canvas { context, size in
            func colour(_ hex: Int, _ dark: Double = 0.62) -> Color {
                let shade = isDark ? dark : 1
                return Color(red: Double(hex >> 16) / 255 * shade, green: Double(hex >> 8 & 255) / 255 * shade, blue: Double(hex & 255) / 255 * shade)
            }
            let width = size.width, shown = MiniLayout.size.height - MiniLayout.screen.minY
            func gradient(_ colours: [Int], _ from: CGFloat, _ to: CGFloat) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: colours.map { colour($0) }), startPoint: CGPoint(x: 0, y: from * shown), endPoint: CGPoint(x: 0, y: to * shown))
            }
            func ridge(_ points: [(CGFloat, CGFloat)]) -> Path {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for point in points { path.addLine(to: CGPoint(x: point.0 * width, y: point.1 * shown)) }
                path.addLine(to: CGPoint(x: width, y: size.height))
                path.closeSubpath()
                return path
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: gradient([0x6F82C4, 0x98A0D6, 0xE3BFCB], 0, 0.78))
            let far = ridge([(0, 0.66), (0.1, 0.57), (0.16, 0.6), (0.25, 0.46), (0.31, 0.52), (0.42, 0.24), (0.46, 0.3), (0.5, 0.28), (0.57, 0.45),
                             (0.62, 0.41), (0.72, 0.33), (0.76, 0.4), (0.84, 0.54), (0.9, 0.5), (1, 0.62)])
            context.fill(far, with: gradient([0xF6D9CE, 0xA59CC6, 0x7E86BC], 0.24, 0.8))
            let near = ridge([(0, 0.74), (0.12, 0.69), (0.22, 0.75), (0.35, 0.7), (0.5, 0.78), (0.66, 0.71), (0.8, 0.76), (0.92, 0.69), (1, 0.73)])
            context.fill(near, with: gradient([0x5D679F, 0x49528A], 0.68, 0.95))
            context.fill(Path(CGRect(x: 0, y: 0.86 * shown, width: width, height: size.height)), with: gradient([0x7C89C2, 0x5C69A8], 0.86, 1.1))
        }
    }
}

/// The caption below, with the keys it is about.
private struct MiniCaption: View {
    let caption: MiniScene.Caption
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 5) {
            ForEach(caption.keys) { key in
                Text(key.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(key.held ? .white : .primary)
                    .frame(width: 18, height: 17)
                    .background(key.held ? HighlightPreference.color : .primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
            }
            Text(caption.text).font(.system(size: 11, weight: .semibold))
        }
        .fixedSize()
        .padding(.leading, caption.keys.isEmpty ? 13 : 5).padding(.trailing, 13)
        .frame(height: 26)
        .background(scheme == .dark ? Color(white: 0.23) : .white, in: Capsule())
        .overlay { Capsule().strokeBorder(.primary.opacity(scheme == .dark ? 0.16 : 0.08), lineWidth: 0.5) }
        .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.18), radius: 6, y: 2)
    }
}

/// The pill or the tab bar, drawn small as Multisway draws it.
private struct MiniBar: View {
    let bar: MiniScene.Bar
    @Environment(\.colorScheme) private var scheme

    private var isPill: Bool { bar.style == .pill }

    var body: some View {
        let frame = bar.frame, corner = isPill ? bar.flat.height / 2 : 6
        let shape = UnevenRoundedRectangle(topLeadingRadius: corner, bottomLeadingRadius: isPill ? corner : 0,
                                           bottomTrailingRadius: isPill ? corner : 0, topTrailingRadius: corner)
        ZStack(alignment: .topLeading) {
            shape.fill(.ultraThinMaterial)
            shape.fill(scheme == .dark ? Color(white: 0.2).opacity(0.5) : Color(white: 0.96).opacity(isPill ? 0.6 : 0.35))
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.35 : 0.9), .white.opacity(scheme == .dark ? 0.12 : 0.35)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
            if bar.upright < 1 {
                let height = isPill ? bar.flat.height : frame.height
                ZStack(alignment: .topLeading) {
                    mark(height: height)
                    HStack(spacing: 0) {
                        ForEach(bar.tabs) { tab($0, width: bar.tabWidth, height: height) }
                    }
                    .padding(.leading, bar.tabStart)
                    controls.frame(width: (isPill ? bar.flat : frame).width - 4, height: height, alignment: .trailing)
                }
                .opacity(1 - bar.upright)
            }
            if bar.upright > 0 { standing.opacity(bar.upright) }
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .clipShape(shape)
        .shadow(color: .black.opacity(isPill ? 0.22 : 0), radius: 4, y: 1.5)
        .offset(x: frame.minX, y: frame.minY)
        .opacity(bar.opacity)
    }

    /// The pill at the side: one app below the other, and its two buttons side by side.
    private var standing: some View {
        let size = bar.standing.size, row = bar.rowHeight
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: (row - 4) / 2)
                .fill(Color.accentColor.opacity(0.24))
                .overlay(alignment: .bottom) { Capsule().fill(Color.accentColor).frame(width: 9, height: 1.5).padding(.bottom, 1.5) }
                .frame(width: size.width - 6, height: row - 3)
                .offset(x: 3, y: 4.5 + bar.selection * row)
            VStack(spacing: 0) {
                ForEach(bar.tabs) { tab($0, width: size.width - 4, height: row) }
            }
            .padding(.leading, 2).padding(.top, 3)
            controls.frame(width: size.width, height: size.height - 5, alignment: .bottom)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// The selected tab: one shape that slides.
    private func mark(height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: (height - 4) / 2)
            .fill(isPill ? Color.accentColor.opacity(0.24) : Color.primary.opacity(0.13))
            .overlay(alignment: .bottom) { Capsule().fill(Color.accentColor).frame(width: isPill ? 9 : 12, height: 1.5).padding(.bottom, 1.5) }
            .frame(width: max(0, bar.tabWidth - 3), height: height - 4)
            .offset(x: bar.tabStart + 1.5 + bar.selection * bar.tabWidth, y: 2)
    }

    private func tab(_ tab: MiniScene.Bar.Tab, width: CGFloat, height: CGFloat) -> some View {
        let selected = max(0, 1 - abs(bar.selection - MiniScene.Bar.position(of: tab.kind, in: bar.tabs)))
        let named = isPill ? min(max((bar.expansion - 0.3) / 0.5, 0), 1) : 1
        return HStack(spacing: 4) {
            Image(tab.kind.icon).resizable().frame(width: 12, height: 12)
            if named > 0 {
                ZStack(alignment: .leading) {
                    Text(tab.kind.title).font(.system(size: 8.5)).opacity(1 - selected)
                    Text(tab.kind.title).font(.system(size: 8.5, weight: .semibold)).opacity(selected)
                }
                .lineLimit(1)
                .frame(maxWidth: isPill ? max(0, width - 24) * bar.expansion : nil, alignment: .leading)
                .opacity(named)
            }
        }
        .padding(.horizontal, isPill ? 5 : 4)
        .frame(width: width * tab.presence, height: height, alignment: isPill && bar.expansion > 0 ? .leading : .center)
        .clipped()
        .opacity(tab.presence * (1 - 0.65 * tab.dimmed))
    }

    /// The button for the other style, and on the open pill the one that hides it.
    @ViewBuilder private var controls: some View {
        HStack(spacing: 3) {
            ForEach(isPill ? [StackStyle.tabBar.switchSymbol, "xmark"] : [StackStyle.pill.switchSymbol], id: \.self) { symbol in
                Image(systemName: symbol)
                    .font(.system(size: 6.5, weight: .semibold))
                    .frame(width: 13, height: 13)
                    .background(.primary.opacity(0.08), in: Circle())
            }
        }
        .opacity(isPill ? min(max((bar.expansion - 0.5) / 0.5, 0), 1) : 1)
    }
}
