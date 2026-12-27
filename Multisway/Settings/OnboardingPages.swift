import AppKit
import SwiftUI

// The pages of the welcome window but the tour. Each is 820 × 580 pt, and its zones lie on the sheet's grid.

// MARK: - Welcome

struct WelcomePage: View {
    /// The page draws itself once, when the window opens.
    @State private var isDrawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 110, height: 110)
                .modifier(Rise(isUp: isDrawn, delay: 0.08))
                .offset(x: 355, y: 100)
                .accessibilityHidden(true)
            SheetTitle("Welcome to Multisway", size: 50, tracking: -1.6)
                .frame(width: 574, height: 78)
                .frame(height: 82, alignment: .top)
                .background(Sheet.pale)
                // The zone opens from the left.
                .mask(alignment: .leading) {
                    Rectangle().frame(width: isDrawn ? 574 : 0)
                }
                .animation(.timingCurve(0.22, 0.9, 0.24, 1, duration: 0.7).delay(0.22), value: isDrawn)
                .offset(x: 123, y: 246)
            ForEach(Array([(123.0, 246.0), (123, 328), (697, 246), (697, 328)].enumerated()), id: \.offset) { index, place in
                SheetPoint()
                    .scaleEffect(isDrawn ? 1 : 0)
                    .animation(.timingCurve(0.3, 1.5, 0.5, 1, duration: 0.34).delay(0.12 + 0.13 * Double(index)), value: isDrawn)
                    .offset(x: place.0 - 3, y: place.1 - 3)
            }
            Text("Multitasking on your Mac, now with tabs")
                .font(.system(size: 17))
                .foregroundStyle(Sheet.quiet)
                .frame(width: 820, height: 26)
                .modifier(Rise(isUp: isDrawn, delay: 0.62))
                .offset(y: 353)
        }
        .onAppear {
            var transaction = Transaction()
            transaction.disablesAnimations = reduceMotion
            withTransaction(transaction) { isDrawn = true }
        }
    }

    private struct Rise: ViewModifier {
        let isUp: Bool
        let delay: Double

        func body(content: Content) -> some View {
            content
                .opacity(isUp ? 1 : 0)
                .offset(y: isUp ? 0 : 10)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.5).delay(delay), value: isUp)
        }
    }
}

// MARK: - Permission

struct PermissionPage: View {
    let text: PermissionText
    let access: WindowAccess

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The line keeps its place while it is empty, so nothing jumps.
            SheetHeading(title: text.title(access)) { if access == .none { Text("You only need to do this once.") } }
            Group {
                if text.addsApps, access != .all { WarningPicture() } else { SettingsPagePicture(text: text, isAllowed: access == .all) }
            }
            .frame(width: 369, height: 287, alignment: .topLeading)
            .background(Sheet.pale)
            .offset(x: 41, y: 123)
            VStack(alignment: .leading, spacing: 0) {
                let words = text.welcome(access)
                Text(words.title)
                    .font(.system(size: 21, weight: .semibold))
                    .tracking(-0.34)
                    .lineSpacing(3)
                Text(words.detail)
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.top, 11)
                if text.addsApps, access != .all { WhyRow().padding(.top, 19) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(.white)
            .padding(.leading, 40).padding(.trailing, 32)
            .frame(width: 369, height: 287, alignment: .leading)
            .background(Sheet.blue)
            .offset(x: 410, y: 123)
            SheetPoints(x: [41, 410, 779], y: [123, 410])
        }
    }
}

/// The question behind Apple's warning. The answer opens by growing: its text is there from the first moment.
private struct WhyRow: View {
    @State private var isOpen = false
    @State private var height: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 1)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Text("Why is this required?")
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10.5, weight: .bold))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .font(.system(size: 14, weight: .semibold))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            VStack(alignment: .leading, spacing: 11) {
                Text(PermissionText.why).lineSpacing(3).foregroundStyle(.white.opacity(0.88))
                Button {
                    if let url = URL(string: "https://multisway.com/#macos-warning") { NSWorkspace.shared.open(url) }
                } label: {
                    Text("Learn more").fontWeight(.medium).underline()
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isLink)
            }
            .font(.system(size: 14))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 11)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(height: isOpen ? height : 0, alignment: .top)
            .clipped()
            // Out of sight, out of reach.
            .disabled(!isOpen)
            .accessibilityHidden(!isOpen)
        }
    }
}

/// The parts of small pictures of macOS's own windows.
private enum SystemPicture {
    static let line = Sheet.color(0x141C2E).opacity(0.09)
    static let faint = Sheet.color(0xD5D6DB)
    static let button = Sheet.color(0xE7E7EB)
    static let dim = Sheet.color(0x77777D)

    static func bar(_ width: CGFloat) -> some View { Capsule().fill(faint).frame(width: width, height: 5) }
}

/// Apple's warning on macOS 27.3, after the real window: five OKs with red letters, and Allow stays grey until each is clicked.
private struct WarningPicture: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                StopSign().frame(width: 26, height: 26)
                Text("Your Mac will not be able to protect\nyour data from “Multisway”.")
                    .font(.system(size: 12.5, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineSpacing(1)
                    .padding(.top, 6.5)
                VStack(spacing: 0) {
                    ForEach([168.0, 142, 156, 128, 112], id: \.self) { width in
                        HStack {
                            SystemPicture.bar(width)
                            Spacer()
                            button("OK", .semibold, Sheet.color(0xC81E17), inset: 8, height: 15).modifier(Ring())
                        }
                        .frame(height: 23)
                    }
                }
                .padding(.top, 8.5)
                Spacer(minLength: 0)
                HStack {
                    button("Allow System & App Protection Override", .medium, SystemPicture.dim, inset: 6, height: 17).modifier(Ring()).padding(.leading, 2)
                    Spacer()
                    button("Cancel", .medium, Sheet.ink, inset: 8, height: 17)
                }
                .frame(height: 40)
                .overlay(alignment: .top) { SystemPicture.line.frame(height: 1).padding(.horizontal, -16) }
            }
            .padding(.horizontal, 16).padding(.top, 12)
            .frame(width: 291, height: 247)
            .modifier(SystemWindow(corner: 13, lifted: true))
            .offset(x: 39, y: 20)
            number(1).offset(x: 319, y: 150)
            number(2).offset(x: 28, y: 236)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("macOS’s warning. Click all five OK buttons, then Allow System and App Protection Override.")
    }

    private func button(_ title: String, _ weight: Font.Weight, _ color: Color, inset: CGFloat, height: CGFloat) -> some View {
        Text(title).font(.system(size: 9.5, weight: weight)).tracking(-0.05).foregroundStyle(color)
            .fixedSize()
            .padding(.horizontal, inset)
            .frame(height: height)
            .background(SystemPicture.button, in: RoundedRectangle(cornerRadius: 5))
    }

    private struct Ring: ViewModifier {
        func body(content: Content) -> some View {
            content.background {
                RoundedRectangle(cornerRadius: 7.5).fill(Sheet.color(0x2F68D8)).padding(-2.5)
                RoundedRectangle(cornerRadius: 6).fill(.white).padding(-1)
            }
        }
    }

    private func number(_ number: Int) -> some View {
        Text("\(number)").font(.system(size: 12.5, weight: .bold)).foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Sheet.blue, in: Circle())
            .background { Circle().fill(Sheet.pale).padding(-2).shadow(color: Sheet.color(0x0A183C).opacity(0.3), radius: 2.5, y: 2) }
    }

    private struct StopSign: View {
        var body: some View {
            ZStack {
                Path { path in
                    path.addLines([(8.2, 1.5), (17.8, 1.5), (24.5, 8.2), (24.5, 17.8), (17.8, 24.5), (8.2, 24.5), (1.5, 17.8), (1.5, 8.2)].map { CGPoint(x: $0.0, y: $0.1) })
                    path.closeSubpath()
                }
                .fill(Sheet.color(0xD92B22))
                Capsule().fill(.white).frame(width: 2.6, height: 10.1).position(x: 13, y: 10.75)
                Circle().fill(.white).frame(width: 3.2, height: 3.2).position(x: 13, y: 18.6)
            }
        }
    }
}

/// The page in System Settings, with its real name.
private struct SettingsPagePicture: View {
    let text: PermissionText
    let isAllowed: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { Circle().fill(Sheet.color($0)).frame(width: 9.5, height: 9.5) }
                }
                Text(text.page).font(.system(size: 11.5, weight: .semibold)).padding(.leading, 12)
                Spacer()
            }
            .padding(.horizontal, 11)
            .frame(height: 36)
            .background(Sheet.color(0xF4F4F5))
            .overlay(alignment: .bottom) { SystemPicture.line.frame(height: 1) }
            other(92, isOn: true)
            // On macOS 27.3 Multisway isn't in the list before it is added.
            if !text.addsApps || isAllowed { multisway }
            other(70, isOn: false)
            other(108, isOn: true)
            other(84, isOn: false)
            Spacer(minLength: 0)
        }
        .frame(width: 297, height: 211)
        .modifier(SystemWindow(corner: 12, lifted: false))
        .offset(x: 36, y: 38)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(isAllowed ? "System Settings. Multisway is allowed." : "System Settings. Turn on the switch next to Multisway.")
    }

    private var multisway: some View {
        row {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 20, height: 20).padding(.horizontal, -1)
            Text("Multisway").font(.system(size: 12, weight: .medium))
            Spacer()
            if text.addsApps {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Sheet.color(0x1F9D57), in: Circle())
            } else {
                SheetSwitch(isOn: isAllowed, height: 20)
            }
        }
    }

    private func other(_ width: CGFloat, isOn: Bool) -> some View {
        row {
            RoundedRectangle(cornerRadius: 5).fill(SystemPicture.faint).frame(width: 18, height: 18)
            SystemPicture.bar(width)
            Spacer()
            if !text.addsApps { SheetSwitch(isOn: isOn, height: 20) }
        }
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 9, content: content)
            .padding(.horizontal, 13)
            .frame(height: 35)
            .overlay(alignment: .bottom) { SystemPicture.line.frame(height: 1) }
    }
}

/// A white window with macOS's shadow.
private struct SystemWindow: ViewModifier {
    let corner: CGFloat
    let lifted: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous), shade = Sheet.color(0x0F1D40)
        content
            .background(.white)
            .clipShape(shape)
            .background {
                ZStack {
                    shape.inset(by: lifted ? 14 : 10).fill(.white)
                        .shadow(color: shade.opacity(lifted ? 0.5 : 0.34), radius: lifted ? 22 : 10, y: lifted ? 28 : 10)
                    shape.fill(Sheet.color(0x0F1423).opacity(0.18)).padding(-0.75)
                }
            }
    }
}

/// macOS's switch, drawn, so it looks the same in every version of macOS.
struct SheetSwitch: View {
    let isOn: Bool
    let height: CGFloat

    var body: some View {
        let knob = height - 4, width = height * 1.7
        Capsule().fill(isOn ? Sheet.system : Sheet.color(0xD5D6DB))
            .frame(width: width, height: height)
            .overlay(alignment: .leading) {
                Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                    .frame(width: knob, height: knob)
                    .offset(x: isOn ? width - knob - 2 : 2)
            }
    }
}

// MARK: - Layout

struct LayoutPage: View {
    let layouts: [WindowLayout]
    let selection: String
    let choose: (String) -> Void

    private var chosen: WindowLayout { layouts.first { $0.id == selection } ?? .halves }

    var body: some View {
        ZStack(alignment: .topLeading) {
            SheetHeading(title: "Start with a layout") { Text("Equal Halves is a good one to begin with. Change it any time in the menu bar.") }
            LayoutPreview(layout: chosen).offset(x: 41, y: 123)
            Text(chosen.name)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 410, height: 21)
                .offset(x: 41, y: 430)
                .accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(82), spacing: 20.5), count: 3), spacing: 20.5) {
                ForEach(layouts.prefix(12)) { button($0) }
            }
            .frame(width: 287)
            .offset(x: 492, y: 123)
        }
    }

    private func button(_ layout: WindowLayout) -> some View {
        let isChosen = layout.id == selection
        return Button { choose(layout.id) } label: { Text(layout.name) }
            .buttonStyle(LayoutButtonStyle(layout: layout, isChosen: isChosen))
            .help(layout.name)
            .accessibilityLabel(layout.name)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct LayoutButtonStyle: ButtonStyle {
    let layout: WindowLayout
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View { SmallLayout(layout: layout, isChosen: isChosen) }
}

private struct SmallLayout: View {
    let layout: WindowLayout
    let isChosen: Bool
    @State private var isHovered = false

    var body: some View {
        let size = CGSize(width: 82, height: 56.375)
        ZStack(alignment: .topLeading) {
            ForEach(layout.zones) { zone in
                Rectangle().fill(isChosen ? Sheet.blue : Sheet.pale)
                    .overlay { if !isChosen, isHovered { Sheet.blue.opacity(0.16) } }
                    .overlay { Rectangle().strokeBorder(isChosen ? Sheet.paper : Sheet.guide, lineWidth: 0.75) }
                    .frame(width: zone.frame.width / 1000 * size.width - 2, height: zone.frame.height / 1000 * size.height - 2)
                    .offset(x: zone.frame.minX / 1000 * size.width + 1, y: zone.frame.minY / 1000 * size.height + 1)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .overlay { if isChosen { Rectangle().strokeBorder(Sheet.blue, lineWidth: 2).padding(-5) } }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }
}

/// The chosen layout, large. A choice moves the lines between its zones to their new places (`LayoutShape`).
private struct LayoutPreview: View {
    private static let size = CGSize(width: 410, height: 287)
    private static let length = 0.5
    let layout: WindowLayout
    @State private var from: LayoutShape
    @State private var to: LayoutShape
    /// When the last change began. Nil at rest.
    @State private var start: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(layout: WindowLayout) {
        self.layout = layout
        _from = State(initialValue: LayoutShape(layout))
        _to = State(initialValue: LayoutShape(layout))
    }

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { context in
            let cells = shape(at: context.date).cells, numbers = LayoutShape(layout).numbers, count = numbers.compactMap { $0 }.count
            ZStack(alignment: .topLeading) {
                ForEach(cells.indices, id: \.self) { index in
                    let frame = CGRect(x: cells[index].minX * Self.size.width, y: cells[index].minY * Self.size.height,
                                       width: cells[index].width * Self.size.width, height: cells[index].height * Self.size.height)
                    if frame.width > 1, frame.height > 1 {
                        zone(numbers[index], isBlue: numbers[index] == min(2, count), frame)
                    }
                }
            }
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        }
        .onChange(of: layout) { _, layout in
            let next = LayoutShape(layout)
            (from, to) = reduceMotion ? (next, next) : shape(at: .now).path(to: next)
            start = reduceMotion ? nil : .now
        }
        .task(id: start) {
            guard start != nil else { return }
            try? await Task.sleep(for: .seconds(Self.length))
            if !Task.isCancelled { start = nil }
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("Layout: \(layout.name)")
    }

    private func shape(at date: Date) -> LayoutShape {
        guard let start else { return to }
        let left = 1 - min(max(date.timeIntervalSince(start) / Self.length, 0), 1)
        return from.mixed(with: to, 1 - left * left * left * left)
    }

    /// One zone with its number and a point at each corner. One that is going has no number any more.
    private func zone(_ number: Int?, isBlue: Bool, _ frame: CGRect) -> some View {
        Rectangle().fill(isBlue ? Sheet.blue : Sheet.pale)
            .overlay { Rectangle().strokeBorder(Sheet.guide, lineWidth: 0.5) }
            .overlay {
                Text(number.map(String.init) ?? "")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(isBlue ? .white : Sheet.blue)
                    .fixedSize()
                    .opacity(min(max((min(frame.width, frame.height) - 26) / 26, 0), 1))
            }
            .clipped()
            .animation(.easeInOut(duration: 0.3), value: isBlue)
            .overlay {
                GeometryReader { proxy in
                    ForEach(0..<4, id: \.self) { corner in
                        SheetPoint().position(x: (corner % 2 == 0 ? 0 : proxy.size.width) + 0.5, y: (corner < 2 ? 0 : proxy.size.height) + 0.5)
                    }
                }
            }
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }
}

// MARK: - Ready

struct ReadyPage: View {
    let isShown: Bool
    @State private var launchesAtLogin = false
    @State private var macOSTiles = false
    @State private var holdsShift = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            SheetHeading(title: "You’re all set") {
                HStack(spacing: 5) {
                    Text("Multisway is in your menu bar:")
                    Image(decorative: "MenuBarIcon").resizable().renderingMode(.template).scaledToFit()
                        .frame(height: 20.5)
                        .foregroundStyle(Sheet.ink)
                }
            }
            zone(at: 41, "Snap a window", isBlue: true) {
                key(.shift, "shift", width: 78, isHeld: holdsShift)
                key(.drag, "drag", width: 78)
            }
            zone(at: 287, "Switch windows") { key(.click, "click a tab", width: 108) }
            zone(at: 533, "Resize both sides") { key(.line, "drag the line", width: 108) }
            Sheet.guide.frame(width: 1, height: 164).offset(x: 533, y: 123)
            SheetPoints(x: [41, 287, 533, 779], y: [123, 287])
            Toggle("Open at login", isOn: Binding(get: { launchesAtLogin }, set: { enabled in
                try? LaunchAtLogin.setEnabled(enabled)
                read()
            }))
            .toggleStyle(LoginSwitchStyle())
            .frame(width: 820, height: 44)
            .offset(y: 326)
            if macOSTiles {
                HStack(spacing: 4) {
                    Text("macOS also tiles windows at the screen edges.").foregroundStyle(Sheet.quiet)
                    Button("Turn it off…") { MacTiling.openSettings() }
                        .buttonStyle(.plain)
                        .fontWeight(.semibold)
                        .foregroundStyle(Sheet.blue)
                }
                .font(.system(size: 12.5))
                .frame(width: 820, height: 18)
                .offset(y: 432)
            }
        }
        // Both can be changed in System Settings meanwhile.
        .onAppear(perform: read)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in read() }
        .modifier(ShiftKey(isWatched: isShown, isHeld: $holdsShift))
    }

    private func read() {
        launchesAtLogin = LaunchAtLogin.isEnabled || LaunchAtLogin.needsApproval
        macOSTiles = MacTiling.available && MacTiling.read().tilesAtEdges
    }

    private func zone<Keys: View>(at x: CGFloat, _ title: String, isBlue: Bool = false, @ViewBuilder keys: () -> Keys) -> some View {
        VStack(spacing: 19.5) {
            HStack(spacing: 8, content: keys)
            Text(title).font(.system(size: 16, weight: .semibold)).tracking(-0.16)
        }
        .foregroundStyle(isBlue ? .white : Sheet.ink)
        .frame(width: 246, height: 164)
        .background(isBlue ? Sheet.blue : Sheet.pale)
        .accessibilityElement(children: .combine)
        .offset(x: x, y: 123)
    }

    private func key(_ sign: KeySign, _ name: String, width: CGFloat, isHeld: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11)
        return VStack(spacing: 3) {
            sign.frame(width: 19, height: 19)
            Text(name).font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(isHeld ? .white : Sheet.ink)
        .frame(width: width, height: 56)
        .background(isHeld ? Sheet.system : .white, in: shape)
        .overlay { shape.strokeBorder(.black.opacity(isHeld ? 0 : 0.12), lineWidth: 1) }
        .background {
            shape.fill(Sheet.color(0x142242).opacity(isHeld ? 0 : 0.24)).offset(y: 3)
                .shadow(color: Sheet.color(0x0A183C).opacity(isHeld ? 0 : 0.12), radius: 4.5, y: 1)
        }
        .offset(y: isHeld ? 3 : 0)
        .animation(.easeOut(duration: 0.09), value: isHeld)
    }
}

/// What is on the keys of the last page, drawn with one pen on a square of 24.
private enum KeySign: View {
    case shift, drag, click, line

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 24, y: size.height / 24)
            func draw(_ points: [(Double, Double)], width: Double, isFilled: Bool = false, isClosed: Bool = true) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                if isClosed { path.closeSubpath() }
                if isFilled { context.fill(path, with: .foreground) }
                context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            switch self {
            case .shift:
                draw([(12, 4), (20, 13), (15.6, 13), (15.6, 20), (8.4, 20), (8.4, 13), (4, 13)], width: 2.2)
            case .drag:
                draw([(7, 4), (7, 17), (10.5, 14), (12.7, 19), (15.3, 17.9), (13.1, 13), (18, 13)], width: 1, isFilled: true)
            case .click:
                draw([(10, 9.5), (10, 20.5), (12.9, 18), (14.8, 22.2), (17, 21.2), (15.1, 17.1), (19, 17.1)], width: 1, isFilled: true)
                for ray in [[(9.5, 2.5), (9.5, 5.5)], [(3.8, 4.8), (6, 7)], [(1.5, 10.5), (4.5, 10.5)], [(15.2, 4.8), (13, 7)]] { draw(ray, width: 2, isClosed: false) }
            case .line:
                draw([(12, 3), (12, 21)], width: 2.2, isClosed: false)
                draw([(7.5, 7.8), (3, 12), (7.5, 16.2)], width: 1.2, isFilled: true)
                draw([(16.5, 7.8), (21, 12), (16.5, 16.2)], width: 1.2, isFilled: true)
            }
        }
    }
}

private struct LoginSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 14) {
                configuration.label.font(.system(size: 17)).tracking(-0.17)
                SheetSwitch(isOn: configuration.isOn, height: 27)
                    .animation(.easeOut(duration: 0.2), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The Shift key in the picture goes down with the real one, from macOS 15 on.
private struct ShiftKey: ViewModifier {
    let isWatched: Bool
    @Binding var isHeld: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.onModifierKeysChanged(mask: .shift, initial: false) { _, keys in isHeld = isWatched && keys.contains(.shift) }
                // Let go in another app, nobody would say so here.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in isHeld = false }
        } else {
            content
        }
    }
}
