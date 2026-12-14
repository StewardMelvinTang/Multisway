import AppKit
import SwiftUI

/// First-run welcome: what Multisway does (animated), Accessibility access, a starting layout,
/// and the shortcuts to remember. Always dark: deep ink with a calm blue accent and slate greys.
struct OnboardingView: View {
    static let windowSize = CGSize(width: 820, height: 580)

    enum Page: Int, CaseIterable {
        case welcome, tour, permission, layout, ready
    }

    let layouts: [WindowLayout]
    let shortcuts: ShortcutSettings
    let chooseLayout: (String) -> Void
    let finish: () -> Void
    @State private var page: Page
    @State private var forward = true
    @State private var layoutID: String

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
        VStack(spacing: 0) {
            ZStack {
                content
                    .id(page)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(x: forward ? 46 : -46)),
                        removal: .opacity.combined(with: .offset(x: forward ? -46 : 46))))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            footer
        }
        // Fill the window exactly, including the area under the transparent title bar.
        // The window's size is set by `MultiswayApp.hostedWindow`, never by this view.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A background takes its size from the content. The backdrop's glows are larger than the
        // window, so placing the backdrop *beside* the content in a ZStack stretched the whole layout
        // to their height and pushed the footer out of the window.
        .background { OnboardingBackdrop() }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .welcome: WelcomePage()
        case .tour: TourPage(shortcuts: shortcuts)
        case .permission: PermissionPage()
        case .layout: LayoutPage(layouts: layouts, selection: $layoutID, choose: chooseLayout)
        case .ready: ReadyPage(shortcuts: shortcuts)
        }
    }

    private var footer: some View {
        HStack {
            Button("Back") { go(-1) }
                .buttonStyle(QuietButtonStyle())
                .opacity(page == .welcome ? 0 : 1)
                .disabled(page == .welcome)
                .frame(width: 210, alignment: .leading)
            Spacer()
            HStack(spacing: 7) {
                ForEach(Page.allCases, id: \.self) { item in
                    RoundedRectangle(cornerRadius: 3.5)
                        .fill(item == page ? Brand.accentBright : Color.white.opacity(0.22))
                        .frame(width: item == page ? 22 : 7, height: 7)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(page.rawValue + 1) of \(Page.allCases.count)")
            Spacer()
            Button(page == .welcome ? "Get Started" : page == .ready ? "Start Using Multisway" : "Continue") {
                if page == .ready { finish() } else { go(1) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
            .frame(width: 210, alignment: .trailing)
        }
        .padding(.horizontal, 34)
        .padding(.bottom, 26)
        .padding(.top, 8)
    }

    private func go(_ delta: Int) {
        guard let next = Page(rawValue: page.rawValue + delta) else { return }
        forward = delta > 0
        withAnimation(MotionPreference.reduce ? nil : .spring(response: 0.5, dampingFraction: 0.86)) { page = next }
    }
}

// MARK: - Backdrop

/// Ink gradient with three slowly drifting glows and a faint grid of zones.
/// The glows are radial gradients (no blur pass) and the drift is one repeating Core Animation
/// transaction, so the backdrop costs no per-frame work in the app.
private struct OnboardingBackdrop: View {
    @State private var drift = false

    var body: some View {
        LinearGradient(colors: [Brand.ink800, Brand.ink950], startPoint: .top, endPoint: .bottom)
            .overlay {
                Glow(color: Brand.accent, strength: 0.26, size: 760)
                    .offset(x: drift ? 250 : 170, y: drift ? -200 : -130)
            }
            .overlay {
                Glow(color: Brand.slate, strength: 0.30, size: 720)
                    .offset(x: drift ? -280 : -200, y: drift ? 150 : 230)
            }
            .overlay {
                Glow(color: Brand.accentDeep, strength: 0.20, size: 560)
                    .offset(x: drift ? 90 : -30, y: drift ? 250 : 200)
            }
            .overlay {
                ZoneGrid()
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
                    .mask(RadialGradient(colors: [.white, .clear], center: .center, startRadius: 120, endRadius: 520))
            }
            .clipped()
        .onAppear {
            guard !MotionPreference.reduce else { return }
            withAnimation(.easeInOut(duration: 12).repeatForever(autoreverses: true)) { drift = true }
        }
        .accessibilityHidden(true)
    }
}

/// A soft circular glow that fades to nothing at its edge.
private struct Glow: View {
    let color: Color
    let strength: Double
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(strength), color.opacity(strength * 0.45), color.opacity(0)],
                                 center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
    }
}

private struct ZoneGrid: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let columns = 6, rows = 4, gap: CGFloat = 10
        let width = (rect.width - gap * CGFloat(columns + 1)) / CGFloat(columns)
        let height = (rect.height - gap * CGFloat(rows + 1)) / CGFloat(rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let frame = CGRect(x: gap + CGFloat(column) * (width + gap), y: gap + CGFloat(row) * (height + gap),
                                   width: width, height: height)
                path.addRoundedRect(in: frame, cornerSize: CGSize(width: 12, height: 12))
            }
        }
        return path
    }
}

// MARK: - Buttons

private struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 9)
            .background(LinearGradient(colors: [Brand.accent, Brand.accentDeep], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.white.opacity(0.18)) }
            .shadow(color: Brand.accentDeep.opacity(0.35), radius: configuration.isPressed ? 3 : 10, y: 3)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.5 : 0.75))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.white.opacity(configuration.isPressed ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 17))
            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(Color.white.opacity(0.12)) }
    }
}

private struct PageHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 30, weight: .bold))
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 720)
    }
}

// MARK: - Welcome

/// The mark, alive: the pane on the left never moves while the two stacked windows trade places.
struct SwayMark: View {
    var animated = true
    @State private var swapped = false

    var body: some View {
        GeometryReader { proxy in
            let unit = min(proxy.size.width, proxy.size.height) / 256
            ZStack(alignment: .topLeading) {
                card(front: swapped, unit: unit)
                card(front: !swapped, unit: unit)
                RoundedRectangle(cornerRadius: 16 * unit)
                    .fill(LinearGradient(colors: [.white, Color(red: 0.78, green: 0.81, blue: 0.87)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 76 * unit, height: 160 * unit)
                    .shadow(color: .black.opacity(0.35), radius: 9 * unit, y: 4 * unit)
                    .offset(x: 26 * unit, y: 48 * unit)
                    .zIndex(3)
            }
            // Children are offset from the top-left corner of a 256-unit square. Without this alignment
            // the stack (only as large as one pane) is centred in the square first, which shifts the
            // whole mark right and down.
            .frame(width: 256 * unit, height: 256 * unit, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            guard animated, !MotionPreference.reduce else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.1))
                withAnimation(.spring(response: 0.62, dampingFraction: 0.72)) { swapped.toggle() }
            }
        }
        .accessibilityHidden(true)
    }

    private func card(front: Bool, unit: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 16 * unit)
            .fill(LinearGradient(colors: [Brand.slate, Brand.slateDeep], startPoint: .top, endPoint: .bottom))
            .overlay {
                RoundedRectangle(cornerRadius: 16 * unit)
                    .fill(LinearGradient(colors: [Brand.accentBright, Brand.accentDeep], startPoint: .top, endPoint: .bottom))
                    .opacity(front ? 1 : 0)
            }
            .frame(width: 80 * unit, height: 136 * unit)
            .shadow(color: .black.opacity(front ? 0.40 : 0), radius: 10 * unit, y: 4 * unit)
            .rotationEffect(.degrees(front ? 0 : 15), anchor: UnitPoint(x: 1, y: 0.97))
            .offset(x: 122 * unit, y: (front ? 72 : 64) * unit)
            .zIndex(front ? 2 : 1)
    }
}

private struct WelcomePage: View {
    @State private var float = false

    var body: some View {
        VStack(spacing: 20) {
            SwayMark()
                .frame(width: 230, height: 230)
                .offset(y: float ? -6 : 6)
                .background { Glow(color: Brand.accent, strength: 0.24, size: 420) }
            PageHeading(title: "Welcome to Multisway",
                        subtitle: "Snap windows into zones, stack several in the same zone,\nand switch between them while the rest of your layout stays put.")
        }
        .padding(.top, 12)
        .onAppear {
            guard !MotionPreference.reduce else { return }
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) { float = true }
        }
    }
}

// MARK: - Tour

private struct TourPage: View {
    let shortcuts: ShortcutSettings
    @State private var start = Date()

    var body: some View {
        let previous = shortcuts.previous?.displayString ?? "⌃⌥Q"
        let next = shortcuts.next?.displayString ?? "⌃⌥E"
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: MotionPreference.reduce)) { context in
            let time = MotionPreference.reduce ? DemoScript.stillTime
                : context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: DemoScript.duration)
            let phase = DemoScript.phase(at: time)
            VStack(spacing: 14) {
                PageHeading(title: "One window stays. The others take turns.",
                            subtitle: "Keep a reference in view while your working windows share the other zone.")
                DemoStage(time: time, previousKeys: previous, nextKeys: next)
                    .frame(width: 548, height: 300)
                let steps = [
                    ("Snap", "Hold ⇧ and drag a window by its title bar onto a zone."),
                    ("Stack", "Drop another window on the same zone. Tabs appear at the top."),
                    ("Switch", "Press \(previous) or \(next), or click a tab. The other zone doesn’t move."),
                    ("Resize", "Drag a divider to resize neighbouring windows together. Its grip appears where they meet."),
                    ("Tab bar", "Prefer a strip of tabs? Click the pill’s switch button, or pick Tab bar in Settings → Window Stacks."),
                ]
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        ForEach(steps.indices, id: \.self) { index in step(index, phase, steps[index].0) }
                    }
                    Text(steps[phase].1)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.78))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .frame(width: 620, height: 36, alignment: .top)
                        .id(phase)
                        .transition(.opacity)
                }
                .animation(.easeOut(duration: 0.25), value: phase)
            }
            .padding(.top, 34)
        }
    }

    /// One step of the tour: its number and name, lit while the animation shows it.
    private func step(_ index: Int, _ phase: Int, _ title: String) -> some View {
        let active = phase == index
        return HStack(spacing: 7) {
            Text("\(index + 1)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(active ? 1 : 0.8))
                .frame(width: 20, height: 20)
                .background(active ? Brand.accent : Color.white.opacity(0.14), in: Circle())
            Text(title).font(.system(size: 13, weight: .semibold))
        }
        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 5)
        .background(Color.white.opacity(active ? 0.10 : 0.04), in: Capsule())
        .overlay { Capsule().strokeBorder(active ? Brand.accentBright.opacity(0.6) : Color.white.opacity(0.08)) }
        .opacity(active ? 1 : 0.62)
    }
}

/// The tour's script, in seconds. It follows what a person actually does:
/// three loose windows → Shift-drag the PDF to the left zone → Shift-drag Safari to the right zone →
/// Notes opens and is Shift-dragged onto the same zone (a stack, with tabs) →
/// previous / next shortcuts and a tab click switch the stack while the PDF stays where it is →
/// the divider's grip is dragged and both sides resize together →
/// the pill's switch button turns it into a tab bar, the stack moves below the strip, and a tab is clicked.
private enum DemoScript {
    static let duration = 17.6
    static let stillTime = 9.5
    static let snap = 0.28
    static let pdfGrab = 1.0, pdfDrop = 1.9
    static let safariGrab = 2.9, safariDrop = 3.8
    static let notesAppear = 4.5, notesGrab = 5.5, notesDrop = 6.4
    static let previousKey = 7.7, nextKey = 8.9, tabClick = 10.4
    /// The divider: the grip shows as the pointer arrives, then it is pressed, dragged and let go.
    static let gripShow = 11.35, dividerPress = 11.75, dividerRelease = 12.85
    /// The divider's position (share of the width for the left zone) before and after the drag.
    static let dividerFrom = 0.40, dividerTo = 0.52
    /// The pill shows its switch button, which is clicked; the tab bar takes its place; a tab is clicked.
    static let switchShow = 13.25, switchClick = 14.0, tabBarIn = 14.15, tabBarDone = 14.55, stripTabClick = 15.6
    static let fadeOut = 16.7

    static func phase(at time: Double) -> Int {
        time < 4.3 ? 0 : time < 7.2 ? 1 : time < 11.0 ? 2 : time < 13.15 ? 3 : 4
    }

    static func shiftHeld(at t: Double) -> Bool {
        [(pdfGrab, pdfDrop), (safariGrab, safariDrop), (notesGrab, notesDrop)].contains { t >= $0.0 - 0.15 && t < $0.1 + 0.05 }
    }

    static func previousHeld(at t: Double) -> Bool { t >= previousKey - 0.15 && t < previousKey + 0.4 }
    static func nextHeld(at t: Double) -> Bool { t >= nextKey - 0.15 && t < nextKey + 0.4 }

    /// 0…1 across `from…to`, eased.
    static func ramp(_ time: Double, _ from: Double, _ to: Double) -> Double {
        let x = min(max((time - from) / (to - from), 0), 1)
        return x * x * (3 - 2 * x)
    }
}

/// Everything on the miniature desktop at one moment of the script.
private struct DemoScene {
    let area: CGRect
    let left: CGRect
    let right: CGRect
    let pdf: CGRect
    let safari: CGRect
    let notes: CGRect
    let cursor: CGPoint
    let pressed: Bool
    let lifted: DemoWindow.Kind?
    let leftHighlight: Double
    let rightHighlight: Double
    let notesAppear: Double
    let notesInFront: Bool
    let pdfRaised: Bool
    let pill: Double
    let pillSelection: Double
    let pillOrigin: CGPoint
    let staysPut: Double
    let fade: Double
    /// Where the zones meet, and how far the divider's grip is shown (0…1) and pressed.
    let divider: CGFloat
    let gripShown: Double
    let gripPressed: Bool
    /// How far the pill's switch button is shown, and the tab bar has replaced the pill (0…1).
    let switchButton: Double
    let tabBar: Double
    /// The tab bar strip over the right zone, and which of its tabs is selected (0 Safari, 1 Notes).
    let strip: CGRect
    let stripSelection: Double

    init(size: CGSize, time t: Double) {
        typealias S = DemoScript
        let inset: CGFloat = 9, bar: CGFloat = 15
        let area = CGRect(x: inset, y: inset + bar, width: size.width - inset * 2, height: size.height - inset * 2 - bar)
        // The divider moves during the resize scene; every snapped window follows its zone.
        let share = CGFloat(S.dividerFrom + (S.dividerTo - S.dividerFrom) * S.ramp(t, S.dividerPress, S.dividerRelease))
        let left = CGRect(x: area.minX, y: area.minY, width: area.width * share - 2, height: area.height)
        let right = CGRect(x: area.minX + area.width * share + 2, y: area.minY,
                           width: area.width * (1 - share) - 2, height: area.height)
        // In tab bar style the stack sits below a strip along the top of its zone.
        let tabBar = S.ramp(t, S.tabBarIn, S.tabBarDone)
        let stripHeight: CGFloat = 20
        let strip = CGRect(x: right.minX, y: right.minY, width: right.width, height: stripHeight)
        let stackZone = CGRect(x: right.minX, y: right.minY + stripHeight * CGFloat(tabBar), width: right.width,
                               height: right.height - stripHeight * CGFloat(tabBar))
        func loose(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: area.minX + area.width * x, y: area.minY + area.height * y, width: area.width * w, height: area.height * h)
        }
        let pdfLoose = loose(0.10, 0.12, 0.34, 0.66)
        let safariLoose = loose(0.40, 0.22, 0.46, 0.62)
        let notesLoose = loose(0.31, 0.15, 0.38, 0.56)
        // A window is dragged by its title bar: the pointer keeps the same offset inside it.
        func grip(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.width * 0.46, y: 8) }
        func point(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.minX + grip(frame).x, y: frame.minY + grip(frame).y) }
        let pdfDrop = CGPoint(x: left.midX + 4, y: left.minY + 40)
        let safariDrop = CGPoint(x: right.midX + 14, y: right.minY + 46)
        let notesDrop = CGPoint(x: right.midX - 10, y: right.minY + 52)
        let rest = CGPoint(x: right.midX + 46, y: right.maxY - 40)
        let switchButton = S.ramp(t, S.switchShow, S.switchShow + 0.3) * (1 - S.ramp(t, S.tabBarIn, S.tabBarDone))
        let pillWidth = 68 + 24 * CGFloat(switchButton)
        let pillOrigin = CGPoint(x: right.midX - pillWidth / 2, y: right.minY + 5)
        let tab = CGPoint(x: pillOrigin.x + 18, y: pillOrigin.y + 12)
        // Positions in the old and new layout, so the pointer heads for where things will be.
        let fromX = area.minX + area.width * CGFloat(S.dividerFrom), toX = area.minX + area.width * CGFloat(S.dividerTo)
        let gripFrom = CGPoint(x: fromX, y: area.midY), gripTo = CGPoint(x: toX, y: area.midY)
        let finalRight = CGRect(x: toX + 2, y: area.minY, width: area.maxX - toX - 2, height: area.height)
        let switchPoint = CGPoint(x: finalRight.midX - 46 + 68 + 6, y: area.minY + 17)
        let notesTab = CGPoint(x: finalRight.minX + finalRight.width * 0.75 - 12, y: area.minY + 11)
        let path: [(Double, CGPoint)] = [
            (0, CGPoint(x: area.midX + 20, y: area.maxY - 22)), (0.35, CGPoint(x: area.midX + 20, y: area.maxY - 22)),
            (S.pdfGrab, point(pdfLoose)), (S.pdfDrop, pdfDrop), (S.pdfDrop + 0.4, pdfDrop),
            (S.safariGrab, point(safariLoose)), (S.safariDrop, safariDrop), (S.notesAppear + 0.4, safariDrop),
            (S.notesGrab, point(notesLoose)), (S.notesDrop, notesDrop), (S.notesDrop + 0.4, notesDrop),
            (S.notesDrop + 0.9, rest), (S.tabClick - 0.7, rest), (S.tabClick - 0.15, tab), (S.tabClick + 0.5, tab),
            (S.gripShow + 0.25, gripFrom), (S.dividerPress, gripFrom), (S.dividerRelease, gripTo),
            (S.dividerRelease + 0.3, gripTo), (S.switchClick - 0.15, switchPoint), (S.tabBarDone + 0.4, switchPoint),
            (S.stripTabClick - 0.15, notesTab), (S.duration, notesTab),
        ]
        var cursor = path[0].1
        for (from, to) in zip(path, path.dropFirst()) where t >= from.0 {
            let x = CGFloat(S.ramp(t, from.0, to.0))
            cursor = CGPoint(x: from.1.x + (to.1.x - from.1.x) * x, y: from.1.y + (to.1.y - from.1.y) * x)
        }
        func frame(_ loose: CGRect, grab: Double, drop: Double, at dropPoint: CGPoint, zone: CGRect) -> CGRect {
            if t < grab { return loose }
            let offset = grip(loose)
            if t < drop { return CGRect(x: cursor.x - offset.x, y: cursor.y - offset.y, width: loose.width, height: loose.height) }
            let from = CGRect(x: dropPoint.x - offset.x, y: dropPoint.y - offset.y, width: loose.width, height: loose.height)
            let to = zone.insetBy(dx: 1.5, dy: 1.5)
            let x = CGFloat(S.ramp(t, drop, drop + S.snap))
            return CGRect(x: from.minX + (to.minX - from.minX) * x, y: from.minY + (to.minY - from.minY) * x,
                          width: from.width + (to.width - from.width) * x, height: from.height + (to.height - from.height) * x)
        }
        func dragging(_ grab: Double, _ drop: Double) -> Bool { t >= grab && t < drop }
        func highlight(_ grab: Double, _ drop: Double) -> Double {
            min(S.ramp(t, grab + 0.12, grab + 0.27), 1 - S.ramp(t, drop, drop + 0.15))
        }

        self.area = area
        self.left = left
        self.right = right
        pdf = frame(pdfLoose, grab: S.pdfGrab, drop: S.pdfDrop, at: pdfDrop, zone: left)
        safari = frame(safariLoose, grab: S.safariGrab, drop: S.safariDrop, at: safariDrop, zone: stackZone)
        notes = frame(notesLoose, grab: S.notesGrab, drop: S.notesDrop, at: notesDrop, zone: stackZone)
        self.cursor = cursor
        gripPressed = t >= S.dividerPress && t < S.dividerRelease
        pressed = dragging(S.pdfGrab, S.pdfDrop) || dragging(S.safariGrab, S.safariDrop)
            || dragging(S.notesGrab, S.notesDrop) || (t >= S.tabClick && t < S.tabClick + 0.16) || gripPressed
            || (t >= S.switchClick && t < S.switchClick + 0.16) || (t >= S.stripTabClick && t < S.stripTabClick + 0.16)
        lifted = dragging(S.pdfGrab, S.pdfDrop) ? .pdf : dragging(S.safariGrab, S.safariDrop) ? .safari
            : dragging(S.notesGrab, S.notesDrop) ? .notes : nil
        leftHighlight = highlight(S.pdfGrab, S.pdfDrop)
        rightHighlight = max(highlight(S.safariGrab, S.safariDrop), highlight(S.notesGrab, S.notesDrop))
        notesAppear = S.ramp(t, S.notesAppear, S.notesAppear + 0.25)
        notesInFront = t < S.previousKey || (t >= S.nextKey && t < S.tabClick) || t >= S.stripTabClick
        pdfRaised = t >= S.pdfGrab && t < S.safariGrab
        pill = S.ramp(t, S.notesDrop + S.snap, S.notesDrop + S.snap + 0.3)
        pillSelection = 1 - S.ramp(t, S.previousKey, S.previousKey + 0.18) + S.ramp(t, S.nextKey, S.nextKey + 0.18)
            - S.ramp(t, S.tabClick, S.tabClick + 0.18)
        self.pillOrigin = pillOrigin
        staysPut = S.ramp(t, S.previousKey - 0.2, S.previousKey + 0.1) * (1 - S.ramp(t, S.gripShow - 0.3, S.gripShow))
        fade = min(S.ramp(t, 0, 0.35), 1 - S.ramp(t, S.fadeOut, S.fadeOut + 0.5))
        divider = area.minX + area.width * share
        gripShown = S.ramp(t, S.gripShow, S.gripShow + 0.2) * (1 - S.ramp(t, S.dividerRelease + 0.25, S.dividerRelease + 0.5))
        self.switchButton = switchButton
        self.tabBar = tabBar
        self.strip = strip
        stripSelection = S.ramp(t, S.stripTabClick, S.stripTabClick + 0.18)
    }
}

/// A miniature desktop that plays `DemoScript`, with the keys being held shown underneath.
private struct DemoStage: View {
    let time: Double
    let previousKeys: String
    let nextKeys: String

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let scene = DemoScene(size: proxy.size, time: time)
                ZStack(alignment: .topLeading) {
                    desktop(proxy.size, scene)
                    Group {
                        // Like the real preview, the highlight floats above every window.
                        highlight("Left Zone", scene.left, scene.leftHighlight).zIndex(5)
                        highlight("Right Zone", scene.right, scene.rightHighlight).zIndex(5)
                        window(.pdf, scene.pdf, lifted: scene.lifted == .pdf).zIndex(scene.pdfRaised ? 2 : 0)
                        window(.safari, scene.safari, lifted: scene.lifted == .safari)
                            .zIndex(scene.notesInFront ? 1 : 4)
                        window(.notes, scene.notes, lifted: scene.lifted == .notes)
                            .opacity(scene.notesAppear)
                            .scaleEffect(0.9 + 0.1 * scene.notesAppear)
                            .zIndex(3)
                        Label("stays put", systemImage: "pin.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Brand.accentDeep, in: RoundedRectangle(cornerRadius: 9))
                            .offset(x: scene.left.minX + 9, y: scene.left.maxY - 28)
                            .opacity(scene.staysPut)
                            .zIndex(6)
                        pill(scene)
                            .offset(x: scene.pillOrigin.x, y: scene.pillOrigin.y)
                            .opacity(scene.pill * (1 - scene.tabBar))
                            .zIndex(6)
                        tabStrip(scene)
                            .frame(width: scene.strip.width, height: scene.strip.height)
                            .offset(x: scene.strip.minX, y: scene.strip.minY)
                            .opacity(scene.tabBar)
                            .zIndex(6)
                        dividerGrip(scene).zIndex(6)
                    }
                    .opacity(scene.fade)
                    Image(systemName: scene.gripShown > 0.5 ? "arrow.left.and.right" : "cursorarrow")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
                        .scaleEffect(scene.pressed ? 0.86 : 1, anchor: .topLeading)
                        .offset(x: scene.cursor.x - (scene.gripShown > 0.5 ? 9 : 3), y: scene.cursor.y - (scene.gripShown > 0.5 ? 7 : 2))
                        .zIndex(7)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            HStack(spacing: 8) {
                key("⇧ Shift", held: DemoScript.shiftHeld(at: time))
                key(previousKeys, held: DemoScript.previousHeld(at: time))
                key(nextKeys, held: DemoScript.nextHeld(at: time))
            }
            .frame(height: 24)
        }
        .accessibilityElement()
        .accessibilityLabel("Animation: three loose windows. A PDF is Shift-dragged onto the left zone and Safari onto the right zone. Notes opens and is dropped on the same zone, so tabs appear. Then the previous and next shortcuts, and a click on a tab, switch between Safari and Notes while the PDF stays in place. Next, the divider between the zones is dragged and the PDF and the stack resize together. Finally the pill's switch button turns it into a tab bar along the top of the zone, the stack moves just below it, and a click on a tab brings Notes forward.")
    }

    private func desktop(_ size: CGSize, _ scene: DemoScene) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [Brand.slateDeep, Brand.ink950], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.18))
            // Menu bar, with Multisway's icon on the right.
            HStack(spacing: 5) {
                Circle().fill(Color.white.opacity(0.55)).frame(width: 5, height: 5)
                ForEach([20, 14, 16], id: \.self) { width in
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.white.opacity(0.28)).frame(width: CGFloat(width), height: 3)
                }
                Spacer()
                Image("MenuBarIcon").resizable().renderingMode(.template).foregroundStyle(.white.opacity(0.9))
                    .frame(width: 11, height: 10)
                RoundedRectangle(cornerRadius: 1.5).fill(Color.white.opacity(0.28)).frame(width: 22, height: 3)
            }
            .padding(.horizontal, 12)
            .frame(width: size.width, height: 15)
            .offset(y: 5)
        }
    }

    private func highlight(_ title: String, _ zone: CGRect, _ amount: Double) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(Brand.accent.opacity(0.20))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.accentBright, lineWidth: 1.5) }
            .overlay {
                Text(title)
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
            }
            .frame(width: zone.width - 4, height: zone.height - 4)
            .offset(x: zone.minX + 2, y: zone.minY + 2)
            .opacity(amount)
    }

    private func window(_ kind: DemoWindow.Kind, _ frame: CGRect, lifted: Bool) -> some View {
        DemoWindow(kind: kind)
            .frame(width: frame.width, height: frame.height)
            .shadow(color: .black.opacity(lifted ? 0.55 : 0.30), radius: lifted ? 12 : 4, y: lifted ? 7 : 2)
            .offset(x: frame.minX, y: frame.minY)
    }

    private func pill(_ scene: DemoScene) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.72))
            RoundedRectangle(cornerRadius: 9).fill(Color.white)
                .frame(width: 30, height: 18)
                .offset(x: 3 + 32 * scene.pillSelection)
            HStack(spacing: 2) {
                ForEach(Array(["safari.fill", "note.text"].enumerated()), id: \.offset) { index, symbol in
                    let active = abs(scene.pillSelection - Double(index)) < 0.5
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(active ? Brand.ink950 : .white.opacity(0.85))
                        .frame(width: 30, height: 18)
                }
                // The pill's switch to the tab bar, shown as it opens up.
                Image(systemName: StackStyle.tabBar.switchSymbol)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 22 * scene.switchButton, height: 18)
                    .opacity(scene.switchButton)
            }
            .padding(.horizontal, 3)
        }
        .frame(width: 68 + 24 * scene.switchButton, height: 24)
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.22)) }
        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
    }

    /// The grip on the divider between the zones, as on the desktop: a short bar on the boundary, with a
    /// thin line along it while it is pressed.
    private func dividerGrip(_ scene: DemoScene) -> some View {
        ZStack {
            Rectangle().fill(Brand.accentBright.opacity(scene.gripPressed ? 0.85 : 0.0))
                .frame(width: 2, height: scene.area.height - 8)
            Capsule().fill(Color.white)
                .overlay { Capsule().strokeBorder(Brand.accentDeep.opacity(0.6), lineWidth: 1) }
                .frame(width: 6, height: 44)
                .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
        }
        .frame(width: 10, height: scene.area.height - 8)
        .offset(x: scene.divider - 5, y: scene.area.minY + 4)
        .opacity(scene.gripShown)
    }

    /// The tab bar style: a strip of tabs along the top of the zone, the selected tab filled and marked.
    private func tabStrip(_ scene: DemoScene) -> some View {
        let tabs = [("safari.fill", "Safari"), ("note.text", "Notes")]
        return GeometryReader { proxy in
            let tabWidth = (proxy.size.width - 26) / CGFloat(tabs.count)
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6).fill(Color(white: 0.30).opacity(0.96))
                RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.16))
                    .overlay(alignment: .bottom) {
                        Capsule().fill(Brand.accentBright).frame(width: 14, height: 2).padding(.bottom, 2)
                    }
                    .frame(width: tabWidth - 4, height: proxy.size.height - 5)
                    .offset(x: 6 + 2 + tabWidth * scene.stripSelection, y: 2.5)
                HStack(spacing: 0) {
                    ForEach(tabs.indices, id: \.self) { index in
                        let active = abs(scene.stripSelection - Double(index)) < 0.5
                        HStack(spacing: 4) {
                            Image(systemName: tabs[index].0).font(.system(size: 8, weight: .semibold))
                            Text(tabs[index].1).font(.system(size: 8.5, weight: active ? .semibold : .regular))
                        }
                        .foregroundStyle(.white.opacity(active ? 1 : 0.62))
                        .offset(y: -1.5)
                        .frame(width: tabWidth, height: proxy.size.height)
                    }
                    Image(systemName: StackStyle.pill.switchSymbol)
                        .font(.system(size: 7, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 20, height: proxy.size.height)
                }
                .padding(.leading, 6)
            }
        }
    }

    private func key(_ text: String, held: Bool) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(held ? 1 : 0.55))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(held ? AnyShapeStyle(Brand.accent) : AnyShapeStyle(Color.white.opacity(0.07)),
                        in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(held ? 0.35 : 0.14)) }
            .scaleEffect(held ? 0.96 : 1)
    }
}

/// A small light-mode window with recognisable content: a PDF page, a web page or a notes list.
private struct DemoWindow: View {
    enum Kind {
        case pdf, safari, notes
    }

    let kind: Kind

    private var title: String {
        switch kind {
        case .pdf: "Report.pdf"
        case .safari: "Safari"
        case .notes: "Notes"
        }
    }

    private var symbol: String {
        switch kind {
        case .pdf: "doc.richtext.fill"
        case .safari: "safari.fill"
        case .notes: "note.text"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                HStack(spacing: 2.5) {
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(Color.black.opacity(0.20)).frame(width: 4.5, height: 4.5) }
                }
                Image(systemName: symbol)
                    .font(.system(size: 7.5, weight: .semibold))
                    .foregroundStyle(kind == .safari ? Brand.accentDeep : Color.black.opacity(0.55))
                Text(title)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.62))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: 15)
            .background(Color(white: 0.89))
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(white: 0.97))
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.black.opacity(0.35), lineWidth: 0.5) }
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .pdf:
            VStack(alignment: .leading, spacing: 5) {
                line(0.55, strong: true)
                ForEach([0.95, 0.88, 0.93, 0.60, 0.90, 0.84, 0.45], id: \.self) { line($0) }
            }
            .padding(9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white)
            .padding(7)
            .background(Color(white: 0.80))
        case .safari:
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.87)).frame(height: 8)
                RoundedRectangle(cornerRadius: 4).fill(Brand.accent.opacity(0.30)).frame(height: 34)
                line(0.50, strong: true)
                ForEach([0.92, 0.80, 0.86], id: \.self) { line($0) }
            }
            .padding(8)
        case .notes:
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(0..<4, id: \.self) { index in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(index == 0 ? Color(red: 0.98, green: 0.84, blue: 0.40).opacity(0.75) : Color.black.opacity(0.07))
                                .frame(height: 11)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(5)
                    .frame(width: proxy.size.width * 0.32)
                    .frame(maxHeight: .infinity)
                    .background(Color(white: 0.91))
                    VStack(alignment: .leading, spacing: 5) {
                        line(0.60, strong: true)
                        ForEach([0.90, 0.72, 0.85, 0.40], id: \.self) { line($0) }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    private func line(_ width: Double, strong: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 1.75)
            .fill(Color.black.opacity(strong ? 0.42 : 0.15))
            .frame(height: strong ? 4.5 : 3.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .scaleEffect(x: width, y: 1, anchor: .leading)
    }
}

// MARK: - Permission

private struct PermissionPage: View {
    @State private var granted = AccessibilityPermission.isGranted
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle().stroke((granted ? Brand.accentBright : Color.white).opacity(0.25), lineWidth: 1.5)
                    .frame(width: 132, height: 132)
                    .scaleEffect(pulse && !granted ? 1.16 : 1)
                    .opacity(pulse && !granted ? 0 : 1)
                Circle().fill((granted ? Brand.accent : Color.white).opacity(0.14)).frame(width: 108, height: 108)
                Image(systemName: granted ? "checkmark" : "accessibility")
                    .font(.system(size: granted ? 44 : 50, weight: .semibold))
                    .foregroundStyle(granted ? Brand.accentBright : .white)
                    .contentTransition(.symbolEffect(.replace))
            }
            PageHeading(title: granted ? "Multisway can arrange your windows" : "Allow Multisway to arrange windows",
                        subtitle: "macOS asks for Accessibility access before an app can move, resize or focus\nother apps’ windows. Multisway works entirely on this Mac and collects nothing.")
            if granted {
                Label("Access granted", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Brand.accentBright)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Brand.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 18))
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            } else {
                VStack(spacing: 10) {
                    Button("Grant Accessibility Access") {
                        AccessibilityPermission.request()
                        AccessibilityPermission.openSystemSettings()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Text("In System Settings, turn on Multisway under Privacy & Security → Accessibility.\nYou can also do this later from Settings → Permissions.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.top, 8)
        .task {
            if !MotionPreference.reduce {
                withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { pulse = true }
            }
            while !Task.isCancelled {
                let now = AccessibilityPermission.isGranted
                if now != granted {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { granted = now }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

// MARK: - Layout

private struct LayoutPage: View {
    let layouts: [WindowLayout]
    @Binding var selection: String
    let choose: (String) -> Void
    private let columns = Array(repeating: GridItem(.fixed(150), spacing: 14), count: 4)

    var body: some View {
        VStack(spacing: 16) {
            PageHeading(title: "Pick a starting layout",
                        subtitle: "You can switch, edit or build your own any time from the menu bar under Layout.")
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(layouts.prefix(12)) { layout in
                    let selected = layout.id == selection
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { selection = layout.id }
                        choose(layout.id)
                    } label: {
                        VStack(spacing: 5) {
                            LayoutThumbnailView(layout: layout,
                                                fill: selected ? Brand.accent.opacity(0.38) : Color.white.opacity(0.08),
                                                stroke: selected ? Brand.accentBright : Color.white.opacity(0.42),
                                                gap: 4, corner: 4)
                                .frame(width: 124, height: 68)
                                .padding(7)
                                .background(Color.white.opacity(selected ? 0.10 : 0.04), in: RoundedRectangle(cornerRadius: 11))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 11)
                                        .strokeBorder(selected ? Brand.accentBright : Color.white.opacity(0.10), lineWidth: selected ? 2 : 1)
                                }
                            Text(layout.name)
                                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                .foregroundStyle(.white.opacity(selected ? 1 : 0.7))
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(layout.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .padding(.top, 34)
    }
}

// MARK: - Ready

private struct ReadyPage: View {
    let shortcuts: ShortcutSettings
    @State private var launchAtLogin = LaunchAtLogin.isEnabled || LaunchAtLogin.needsApproval

    var body: some View {
        VStack(spacing: 20) {
            PageHeading(title: "You’re all set", subtitle: "Three things to remember. Everything else is in the menu bar.")
            HStack(alignment: .top, spacing: 14) {
                card(keys: ["⇧ + drag"], title: "Snap", text: "Hold Shift while dragging a window, then drop it on a zone.")
                card(keys: zoneKeys, title: "Snap with keys", text: "Send the focused window straight to a numbered zone.")
                card(keys: [shortcuts.previous?.displayString ?? "Not set", shortcuts.next?.displayString ?? "Not set"],
                     title: "Switch", text: "Previous and next window in the stack you’re working in.")
            }
            .frame(width: 690)
            HStack(spacing: 12) {
                Image("MenuBarIcon")
                    .renderingMode(.template)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 26)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                Text("Multisway lives in your menu bar.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Toggle("Open at login", isOn: Binding(get: { launchAtLogin }, set: { enabled in
                    try? LaunchAtLogin.setEnabled(enabled)
                    launchAtLogin = LaunchAtLogin.isEnabled || LaunchAtLogin.needsApproval
                }))
                .toggleStyle(.switch)
                .tint(Brand.accent)
                .font(.system(size: 13))
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .frame(width: 690)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.10)) }
            if MacTiling.available, MacTiling.read().tilesAtEdges {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.split.2x1")
                        .foregroundStyle(Brand.accentBright)
                    Text("macOS also tiles windows dragged to a screen edge. If both react to a drag, turn that off in Desktop & Dock.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Desktop & Dock…") { MacTiling.openSettings() }
                        .buttonStyle(QuietButtonStyle())
                }
                .frame(width: 690)
            }
        }
        .padding(.top, 26)
    }

    private var zoneKeys: [String] {
        let keys = shortcuts.zones.sorted { $0.key < $1.key }.prefix(2).map(\.value.displayString)
        return keys.isEmpty ? ["Set in Edit Layouts"] : Array(keys)
    }

    private func card(keys: [String], title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                ForEach(keys, id: \.self) { key in
                    Text(key)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Brand.accentBright)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Brand.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 7))
                        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Brand.accentBright.opacity(0.35)) }
                }
            }
            Text(title).font(.system(size: 16, weight: .semibold))
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.10)) }
    }
}
