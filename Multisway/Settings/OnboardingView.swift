import AppKit
import SwiftUI

/// The welcome window: one drawn sheet with five pages side by side. It slides, and the footer stands still. Light for
/// everyone, whatever the Mac is set to.
struct OnboardingView: View {
    static let windowSize = CGSize(width: 820, height: 580)
    /// How the sheet slides from page to page, and how long until a page has arrived.
    private static let slide = Animation.spring(response: 0.56, dampingFraction: 1)
    private static let arrival = 0.55

    enum Page: Int, CaseIterable {
        case welcome, tour, permission, layout, ready
    }

    let layouts: [WindowLayout]
    let shortcuts: ShortcutSettings
    let chooseLayout: (String) -> Void
    let finish: () -> Void
    private let text = PermissionText.current
    @State private var page: Page
    /// The page that has come to rest in the window. Nil while the sheet slides.
    @State private var arrived: Page?
    @State private var layoutID: String
    @State private var access = WindowAccess.current
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(layouts: [WindowLayout], currentLayout: String, shortcuts: ShortcutSettings, startingAt page: Page = .welcome,
         chooseLayout: @escaping (String) -> Void, finish: @escaping () -> Void) {
        self.layouts = layouts
        self.shortcuts = shortcuts
        self.chooseLayout = chooseLayout
        self.finish = finish
        _page = State(initialValue: page)
        _layoutID = State(initialValue: currentLayout)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                ForEach(Page.allCases, id: \.self) { item in
                    content(of: item)
                        .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .topLeading)
                        .clipped()
                        // Out of sight, out of reach. Each page is an element of its own, so that showing it doesn't show what
                        // is hidden in it. It is read before the footer.
                        .disabled(item != page)
                        .accessibilityElement(children: .contain)
                        .accessibilityHidden(item != page)
                        .accessibilitySortPriority(1)
                }
            }
            .background(alignment: .topLeading) { SheetLines() }
            .offset(x: -Self.windowSize.width * CGFloat(page.rawValue))
            footer
        }
        // The window's size is set by `MultiswayApp.hostedWindow`, never by this view. It fills the window exactly, also under
        // the transparent title bar.
        .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .topLeading)
        .background(Sheet.paper)
        .clipped()
        .foregroundStyle(Sheet.ink)
        .environment(\.colorScheme, .light)
        .ignoresSafeArea()
        .task(id: page) {
            arrived = nil
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.3 : Self.arrival))
            if !Task.isCancelled { arrived = page }
        }
        .task(id: page) {
            // macOS doesn't tell when the permission changes.
            while page == .permission, !Task.isCancelled {
                access = WindowAccess.current
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder
    private func content(of item: Page) -> some View {
        switch item {
        case .welcome: WelcomePage()
        case .tour: TourPage(nextKeys: shortcuts.next, isShown: arrived == .tour)
        case .permission: PermissionPage(text: text, access: access)
        case .layout: LayoutPage(layouts: layouts, selection: layoutID) { id in
            layoutID = id
            chooseLayout(id)
        }
        case .ready: ReadyPage(isShown: arrived == .ready)
        }
    }

    // MARK: The footer

    private var asksForPermission: Bool { page == .permission && access != .all }

    private var footer: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(Page.allCases, id: \.self) { item in
                    Sheet.pale
                        .overlay { Rectangle().strokeBorder(Sheet.guide, lineWidth: 1) }
                        .overlay { Sheet.blue.opacity(item == page ? 1 : 0) }
                        .frame(width: item == page ? 24 : 9, height: 8)
                }
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel("Step \(page.rawValue + 1) of \(Page.allCases.count)")
            HStack(spacing: 10) {
                if page != .welcome {
                    Button("Back") { turn(by: -1) }.buttonStyle(SheetButtonStyle(isMain: false))
                }
                Spacer()
                if asksForPermission {
                    Button("Not Now") { turn(by: 1) }.buttonStyle(SheetButtonStyle(isMain: false))
                }
                Button(mainTitle, action: goOn)
                    .buttonStyle(SheetButtonStyle(isMain: true))
                    .keyboardShortcut(.defaultAction)
            }
            // The words change at once, only the marks move with the sheet.
            .transaction { $0.animation = nil }
        }
        .padding(.horizontal, 41)
        .frame(width: Self.windowSize.width, height: 36)
        .offset(y: 514)
    }

    private var mainTitle: String {
        switch page {
        case .welcome: "Get Started"
        case .permission where asksForPermission: "Open System Settings"
        case .ready: "Start Using Multisway"
        default: "Continue"
        }
    }

    private func goOn() {
        // Return held down would run through all pages.
        if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat { return }
        // On these two pages the button means something new. The second click of a double click isn't meant for that.
        if page == .permission || page == .ready, arrived != page { return }
        if page == .ready {
            finish()
        } else if asksForPermission {
            PermissionGuideWindow.shared.open()
        } else {
            turn(by: 1)
        }
    }

    private func turn(by step: Int) {
        guard let next = Page(rawValue: page.rawValue + step) else { return }
        withAnimation(reduceMotion ? nil : Self.slide) { page = next }
    }
}

// MARK: - The sheet

/// The sheet's grid and colors. They are the website's.
enum Sheet {
    /// One cell of the grid. A page has 20 cells across.
    static let cell: CGFloat = 41
    static let paper = color(0xEBE9E7)
    static let ink = color(0x1C1C1E)
    static let quiet = color(0x5A5A5F)
    static let blue = color(0x2856B5)
    static let pale = color(0xD6E3FA)
    static let guide = color(0x6282BA).opacity(0.62)
    static let point = color(0x1E3865)
    /// macOS's own blue, for what looks like a part of the system.
    static let system = color(0x0088FF)

    static func color(_ hex: Int) -> Color {
        Color(.sRGB, red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// The grid and the guide lines of all five pages, drawn once.
private struct SheetLines: View {
    var body: some View {
        Canvas { context, size in
            func line(_ x: CGFloat, _ y: CGFloat, width: CGFloat = 1, height: CGFloat = 1, _ color: Color) {
                context.fill(Path(CGRect(x: x, y: y, width: width, height: height)), with: .color(color))
            }
            let fine = Sheet.color(0x6186BB).opacity(0.17), page = OnboardingView.windowSize.width
            for x in stride(from: 0, to: size.width, by: Sheet.cell) { line(x, 0, height: size.height, fine) }
            for y in stride(from: 0, to: size.height, by: Sheet.cell) { line(0, y, width: size.width, fine) }
            // Two lines go through all pages but the first, along the zones. The upright ones stand at the zones' edges.
            for y in [246.0, 328] { line(0, y, width: page, Sheet.guide) }
            line(page, 123, width: 4 * page, Sheet.guide)
            line(page, 410, width: 4 * page, Sheet.guide)
            line(4 * page, 287, width: page, Sheet.guide)
            for x in [123.0, 697] { line(x, 226, height: 122, Sheet.guide) }
            for (index, places) in [(1.0, [41.0, 779]), (2, [41, 410, 779]), (3, [41, 451])] {
                for x in places { line(index * page + x, 103, height: 327, Sheet.guide) }
            }
            for x in [41.0, 287, 533, 779] { line(4 * page + x, 103, height: 204, Sheet.guide) }
        }
        .frame(width: 5 * OnboardingView.windowSize.width, height: OnboardingView.windowSize.height)
        .accessibilityHidden(true)
    }
}

/// Dots where lines cross.
struct SheetPoints: View {
    let places: [CGPoint]

    init(x: [CGFloat], y: [CGFloat]) { places = x.flatMap { x in y.map { CGPoint(x: x, y: $0) } } }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(places.enumerated()), id: \.offset) { SheetPoint().offset(x: $1.x - 3, y: $1.y - 3) }
        }
    }
}

struct SheetPoint: View {
    var body: some View { Circle().fill(Sheet.point).frame(width: 7, height: 7) }
}

/// A page's title, its first word blue, and the line below it. An empty line keeps its place, so nothing jumps.
struct SheetHeading<Subtitle: View>: View {
    let title: String
    @ViewBuilder let subtitle: () -> Subtitle

    var body: some View {
        ZStack(alignment: .top) {
            SheetTitle(title).offset(y: 35)
            subtitle()
                .font(.system(size: 15))
                .foregroundStyle(Sheet.quiet)
                .frame(height: 22)
                .offset(y: 76)
        }
        .frame(width: OnboardingView.windowSize.width)
    }
}

struct SheetTitle: View {
    let text: String
    var size: CGFloat = 30
    var tracking: CGFloat = -0.6

    init(_ text: String, size: CGFloat = 30, tracking: CGFloat = -0.6) {
        self.text = text
        self.size = size
        self.tracking = tracking
    }

    var body: some View {
        let words = text.split(separator: " ", maxSplits: 1)
        Text("\(Text(words[0]).foregroundStyle(Sheet.blue)) \(String(words.dropFirst().joined()))")
            .font(.system(size: size, weight: .semibold))
            .tracking(tracking)
            .lineLimit(1)
            .frame(height: size + 8)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The website's buttons: a light upper half and a darker lip that goes in when pressed.
struct SheetButtonStyle: ButtonStyle {
    let isMain: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed, shape = Capsule()
        let body = isMain
            ? Gradient(stops: [.init(color: Sheet.color(0x5183E3), location: 0), .init(color: Sheet.color(0x2A5BC1), location: 0.38),
                               .init(color: Sheet.color(0x2450B2), location: 1)])
            : Gradient(colors: [Sheet.color(0xFBFCFE), Sheet.color(0xE3E8F0)])
        let shine = isMain
            ? Gradient(stops: [.init(color: .white.opacity(0.47), location: 0), .init(color: .white.opacity(0.056), location: 0.29), .init(color: .clear, location: 0.6)])
            : Gradient(stops: [.init(color: .white.opacity(0.9), location: 0), .init(color: .white.opacity(0.3), location: 0.4), .init(color: .clear, location: 0.72)])
        configuration.label
            .font(.system(size: 14, weight: isMain ? .semibold : .medium))
            .tracking(-0.11)
            .foregroundStyle(isMain ? .white : Sheet.ink)
            .shadow(color: isMain ? Sheet.color(0x0A1E5A).opacity(0.35) : .clear, radius: 0, y: 1)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 19)
            .frame(height: 36)
            .background {
                ZStack {
                    // Its shadow is narrower than the button, as on the website.
                    shape.inset(by: 8).fill(.white)
                        .shadow(color: isMain ? Sheet.color(0x2F63CC).opacity(0.6) : Sheet.color(0x101B2D).opacity(0.4), radius: 8, y: 9)
                    shape.fill(isMain ? Sheet.color(0x1C4192) : Sheet.color(0xC3CAD6)).offset(y: 1.5)
                    if isMain {
                        shape.fill(LinearGradient(gradient: body, startPoint: .top, endPoint: .bottom)
                            .shadow(.inner(color: Sheet.color(0x0E2878).opacity(0.3), radius: 4.5, y: -5))
                            .shadow(.inner(color: .white.opacity(0.4), radius: 0, y: 1)))
                    } else {
                        shape.fill(LinearGradient(gradient: body, startPoint: .top, endPoint: .bottom))
                            .overlay { shape.strokeBorder(Sheet.color(0x101B2D).opacity(0.1), lineWidth: 1) }
                    }
                    shape.fill(LinearGradient(gradient: shine, startPoint: .top, endPoint: .bottom))
                        .padding(.horizontal, 2).padding(.vertical, 1.5)
                }
            }
            .brightness(isPressed ? -0.03 : 0)
            .offset(y: isPressed ? 1.5 : 0)
            .animation(.easeOut(duration: 0.12), value: isPressed)
            .contentShape(shape)
    }
}
