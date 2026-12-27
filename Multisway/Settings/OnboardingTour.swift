import AppKit
import SwiftUI

// The second page of the welcome window: the tour. `TourScene` says where everything is at a moment, `TourStage` draws it.

/// How the tour's script turns a time into positions.
private enum TourMotion {
    static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }

    /// 0…1 across `from…to`, as a hand moves: slow, fast, slow.
    static func ramp(_ time: Double, _ from: Double, _ to: Double) -> Double { MiniMotion.ramp(time, from, to) }

    /// 0…1 from `start` on, as something comes to rest.
    static func settle(_ time: Double, _ start: Double, over length: Double = 0.34) -> Double {
        1 - pow(1 - clamp((time - start) / length), 4)
    }

    /// Up at `on`, down again at `off`.
    static func pulse(_ time: Double, _ on: Double, _ off: Double, over length: Double = 0.16) -> Double {
        min(settle(time, on, over: length), 1 - settle(time, off, over: length))
    }

    static func mix(_ from: CGFloat, _ to: CGFloat, _ amount: Double) -> CGFloat { MiniMotion.mix(from, to, amount) }
    static func mix(_ from: CGRect, _ to: CGRect, _ amount: Double) -> CGRect { MiniMotion.mix(from, to, amount) }
}

/// The time in the script. It stands still while nobody looks.
private struct TourClock {
    /// The script's time at `since`, or as long as the clock stands.
    private var reached = 0.0
    private var since: Date?

    var isRunning: Bool { since != nil }

    func time(at date: Date) -> Double {
        (reached + (since.map { max(0, date.timeIntervalSince($0)) } ?? 0)).truncatingRemainder(dividingBy: TourScript.length)
    }

    mutating func run(_ runs: Bool) {
        reached = time(at: .now)
        since = runs ? .now : nil
    }

    mutating func jump(to time: Double) {
        reached = time
        if isRunning { since = .now }
    }
}

/// The steps below the picture, the headline of each, and the hints that come up in it. Times are in seconds.
private enum TourScript {
    struct Step {
        let start: Double
        let name: String
        let title: String
        /// For Reduce Motion: a moment in the middle of the action.
        let still: Double
    }

    static let steps = [
        Step(start: 0, name: "Snap", title: "Snap a window into a zone", still: 1.9),
        Step(start: 3.6, name: "Stack", title: "Stack windows from any app", still: 5.7),
        Step(start: 7.5, name: "Switch", title: "Switch in place", still: 10.9),
        Step(start: 12.2, name: "Move", title: "Move a window by its tab", still: 14.1),
        Step(start: 16.1, name: "Resize", title: "Resize both sides at once", still: 17.6),
        Step(start: 19.4, name: "Tab bar", title: "Choose a pill or a tab bar", still: 22.8),
    ]

    enum Keys { case none, shift, next }

    struct Hint {
        let on: Double, off: Double
        var keys = Keys.none
        var held = 0.0..<0.0
        let text: String
        /// Shows the pill's button for the tab bar in the middle of the text.
        var hasButton = false
    }

    static let hints = [
        Hint(on: 0.9, off: 3.1, keys: .shift, held: 1.15..<2.35, text: "Hold Shift and drag"),
        Hint(on: 4.6, off: 7.1, keys: .shift, held: 4.85..<6.1, text: "Drop it on the same zone"),
        Hint(on: 8.2, off: 10, text: "Click a tab"),
        Hint(on: 10.2, off: 11.9, keys: .next, held: 10.75..<11.05, text: "Next window"),
        Hint(on: 12.9, off: 15.5, text: "Drag a tab to another zone"),
        Hint(on: 16.8, off: 18.9, text: "Drag the line between two windows"),
        Hint(on: 20.2, off: 22.9, text: "in the pill", hasButton: true),
    ]

    /// The scene leaves to the left at the end, and a fresh one follows.
    static let leaves = 23.4, length = 24.2

    static func step(at time: Double) -> Int { steps.lastIndex { time >= $0.start } ?? 0 }
}

/// Everything in the picture at one moment, in points of the page.
private struct TourScene {
    typealias Kind = TourWindow.Kind

    struct Window {
        var frame: CGRect
        var depth: Double
        var isLifted = false
        var shown = 1.0
    }

    /// The pill of a zone, the tab bar, or anything between them.
    struct Bar {
        var zone: CGRect
        var kinds: [Kind]
        /// Where the mark of the selected tab is, in tabs from the first one.
        var selection: Double
        /// 0…1 while the pill is open.
        var opened = 0.0
        /// 0: a pill. 1: a tab bar.
        var flat = 0.0
        var shown: Double
        /// 0…1 while the second tab's window is dragged elsewhere.
        var dimmed = 0.0
        /// The pointer is on the button for the tab bar.
        var isButtonLit = false
    }

    static let top: CGFloat = 123, height: CGFloat = 287, edges = (left: CGFloat(41), right: CGFloat(779))
    private static let middle: CGFloat = 410, wide: CGFloat = 492

    var seam: CGFloat
    var windows: [Kind: Window]
    var front: Kind
    var lit: (frame: CGRect, amount: Double)
    var leftBar: Bar
    var rightBar: Bar
    var pointer: CGPoint
    var isPressed: Bool
    /// The tab that is dragged, under the pointer, and how far it has grown over the other zone.
    var lift: Double
    var liftGrowth: Double
    var grip: Double
    var isGripPressed: Bool
    /// How far the scene has left.
    var gone: Double

    var left: CGRect { CGRect(x: Self.edges.left, y: Self.top, width: seam - Self.edges.left, height: Self.height) }
    var right: CGRect { CGRect(x: seam, y: Self.top, width: Self.edges.right - seam, height: Self.height) }

    /// A window in its zone. Below a tab bar it starts lower.
    static func inside(_ zone: CGRect, top: CGFloat = 0) -> CGRect {
        CGRect(x: zone.minX + 3, y: zone.minY + 3 + top, width: zone.width - 6, height: zone.height - 6 - top)
    }

    init(at t: Double) {
        typealias Motion = TourMotion
        let seam = Motion.mix(Self.middle, Self.wide, Motion.ramp(t, 17.15, 18))
        let left = CGRect(x: Self.edges.left, y: Self.top, width: seam - Self.edges.left, height: Self.height)
        let right = CGRect(x: seam, y: Self.top, width: Self.edges.right - seam, height: Self.height)
        // The left pill turns into a tab bar.
        let flat = Motion.settle(t, 21.35, over: 0.5)

        // The pointer rests at every stop. A tab of an open pill lies 54 from its middle.
        let rightPill = (Self.middle + Self.edges.right) / 2, leftPill = (Self.edges.left + Self.wide) / 2
        let way: [(Double, CGFloat, CGFloat)] = [
            (0, 700, 366), (0.35, 700, 366), (1, 470, 187), (1.3, 470, 187), (2.2, 624, 213), (3.9, 624, 213), (4.6, 446, 171), (4.95, 446, 171),
            (5.9, 606, 204), (7.7, 606, 204), (8.3, rightPill - 12, 149), (8.45, rightPill - 12, 149), (8.85, rightPill - 54, 153),
            (9.4, rightPill - 54, 153), (10, 660, 330), (12.3, 660, 330), (12.9, rightPill + 17, 149), (13.35, rightPill + 17, 149),
            (14.3, 232, 270), (16.2, 232, 270), (16.8, Self.middle, 270), (17.15, Self.middle, 270), (18, Self.wide, 270), (19.6, Self.wide, 270),
            (20.25, leftPill + 12, 149), (20.45, leftPill + 12, 149), (20.95, leftPill + 92, 151), (21.7, leftPill + 92, 151), (22.4, 430, 334),
            (TourScript.leaves, 430, 334), (TourScript.length, 700, 366),
        ]
        var pointer = CGPoint(x: way[0].1, y: way[0].2)
        for (from, to) in zip(way, way.dropFirst()) where t >= from.0 {
            let amount = Motion.ramp(t, from.0, to.0)
            pointer = CGPoint(x: Motion.mix(from.1, to.1, amount), y: Motion.mix(from.2, to.2, amount))
        }

        /// A window that is held at `place` from `grab` on, carried along, and let go at `drop`.
        func dragged(_ loose: CGRect, at place: CGPoint, from grab: Double, by way: CGVector, until drop: Double) -> CGRect {
            if t < grab { return loose }
            if t < drop { return loose.offsetBy(dx: pointer.x - place.x, dy: pointer.y - place.y) }
            return Motion.mix(loose.offsetBy(dx: way.dx, dy: way.dy), Self.inside(right), Motion.settle(t, drop, over: 0.32))
        }
        let inbox = dragged(CGRect(x: 286, y: 166, width: 322, height: 196), at: CGPoint(x: 470, y: 187), from: 1.3, by: CGVector(dx: 154, dy: 26), until: 2.35)
        var calendar = dragged(CGRect(x: 270, y: 150, width: 330, height: 212), at: CGPoint(x: 446, y: 171), from: 4.95, by: CGVector(dx: 160, dy: 33), until: 6.05)
        let inLeft = Self.inside(left, top: 30 * flat), hasMoved = t >= 14.5
        if hasMoved { calendar = Motion.mix(Self.inside(right), inLeft, Motion.settle(t, 14.5, over: 0.36)) }
        let isInboxSelected = t >= 9.02 && t < 10.85

        self.seam = seam
        self.pointer = pointer
        windows = [
            .reference: Window(frame: inLeft, depth: 1),
            .inbox: Window(frame: inbox, depth: isInboxSelected || t < 3.7 ? 6 : 3, isLifted: t >= 1.3 && t < 2.35),
            .calendar: Window(frame: calendar, depth: hasMoved ? 6 : 5, isLifted: t >= 4.95 && t < 6.05, shown: Motion.settle(t, 3.75, over: 0.3)),
        ]
        front = t < 1.1 ? .reference : t < 3.75 || isInboxSelected ? .inbox : .calendar
        lit = t < 10 ? (Self.inside(right), max(Motion.pulse(t, 1.42, 2.35), Motion.pulse(t, 5.02, 6.05))) : (Self.inside(left), Motion.pulse(t, 13.95, 14.5))
        rightBar = Bar(zone: right, kinds: [.inbox, .calendar],
                       selection: 1 - Motion.settle(t, 9.02, over: 0.2) + Motion.settle(t, 10.85, over: 0.2),
                       opened: Motion.pulse(t, 8.33, 9.7, over: 0.3) + Motion.pulse(t, 12.95, 13.75, over: 0.3),
                       shown: Motion.settle(t, 6.4, over: 0.3) * (1 - Motion.settle(t, 14.5, over: 0.22)),
                       dimmed: Motion.pulse(t, 13.42, 14.5, over: 0.12))
        leftBar = Bar(zone: left, kinds: [.reference, .calendar], selection: 1, opened: Motion.pulse(t, 20.28, 21.35, over: 0.3), flat: flat,
                      shown: Motion.settle(t, 14.86, over: 0.3), isButtonLit: t > 20.85 && t < 21.6)
        isPressed = [(1.15, 2.35), (4.8, 6.05), (9, 9.14), (13.15, 14.5), (17, 18.15), (21.2, 21.34)].contains { t >= $0.0 && t < $0.1 }
        lift = Motion.pulse(t, 13.42, 14.5, over: 0.13)
        liftGrowth = Motion.pulse(t, 13.95, 14.5, over: 0.2)
        grip = Motion.pulse(t, 16.62, 18.5, over: 0.18)
        isGripPressed = t >= 17 && t < 18.15
        gone = Motion.ramp(t, TourScript.leaves, TourScript.length)
    }

    /// On the way from this scene to `other`: everything travels from where it is. For a jump to another step.
    func moved(to other: TourScene, _ amount: Double) -> TourScene {
        typealias Motion = TourMotion
        func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * amount }
        func mix(_ from: Bar, _ to: Bar) -> Bar {
            var bar = to
            bar.zone = Motion.mix(from.zone, to.zone, amount)
            bar.selection = mix(from.selection, to.selection)
            bar.opened = mix(from.opened, to.opened)
            bar.flat = mix(from.flat, to.flat)
            bar.shown = mix(from.shown, to.shown)
            bar.dimmed = mix(from.dimmed, to.dimmed)
            return bar
        }
        var scene = other
        scene.seam = Motion.mix(seam, other.seam, amount)
        for (kind, window) in windows {
            guard let end = other.windows[kind] else { continue }
            scene.windows[kind]?.frame = Motion.mix(window.frame, end.frame, amount)
            scene.windows[kind]?.shown = mix(window.shown, end.shown)
        }
        scene.lit = (Motion.mix(lit.frame, other.lit.frame, amount), mix(lit.amount, other.lit.amount))
        scene.leftBar = mix(leftBar, other.leftBar)
        scene.rightBar = mix(rightBar, other.rightBar)
        scene.pointer = CGPoint(x: Motion.mix(pointer.x, other.pointer.x, amount), y: Motion.mix(pointer.y, other.pointer.y, amount))
        scene.lift = mix(lift, other.lift)
        scene.liftGrowth = mix(liftGrowth, other.liftGrowth)
        scene.grip = mix(grip, other.grip)
        scene.gone = mix(gone, other.gone)
        return scene
    }
}

// MARK: - The page

/// Plays the tour while its page is in place and the window can be seen. All else rests. With Reduce Motion each step is a still.
struct TourPage: View {
    let nextKeys: KeyCombo?
    let isShown: Bool
    @State private var clock = TourClock()
    /// A click on a step: the scene it left, the step it left, and when.
    @State private var jump: (scene: TourScene, step: Int, at: Date)?
    @State private var isVisible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var runs: Bool { isShown && isVisible && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !clock.isRunning)) { context in
            let time = clock.time(at: context.date), scene = scene(at: context.date), step = shownStep(in: scene, time)
            ZStack(alignment: .topLeading) {
                headline(step, time, context.date)
                TourStage(scene: scene).offset(x: -820 * scene.gone)
                if scene.gone > 0 { TourStage(scene: TourScene(at: 0)).offset(x: 820 * (1 - scene.gone)).accessibilityHidden(true) }
                if !reduceMotion { TourPointer(isResizing: scene.grip > 0.5, isPressed: scene.isPressed).offset(x: scene.pointer.x - 2, y: scene.pointer.y - 2) }
                hint(at: time)
                TourSteps(current: step, areStills: reduceMotion, choose: go).equatable()
                    .frame(width: 820)
                    .offset(y: 452)
            }
        }
        .onChange(of: runs) { _, runs in
            clock.run(runs)
            if !runs { jump = nil }
        }
        // Also when it is switched on meanwhile.
        .onChange(of: reduceMotion, initial: true) {
            if reduceMotion { clock.jump(to: TourScript.steps[TourScript.step(at: clock.time(at: .now))].still) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
            guard let window = note.object as? NSWindow, window.contentView is NSHostingView<OnboardingView> else { return }
            isVisible = window.occlusionState.contains(.visible)
        }
    }

    private func scene(at date: Date) -> TourScene {
        let scene = TourScene(at: clock.time(at: date))
        guard let jump else { return scene }
        let amount = TourMotion.settle(date.timeIntervalSince(jump.at), 0, over: 0.5)
        return amount < 1 ? jump.scene.moved(to: scene, amount) : scene
    }

    private func shownStep(in scene: TourScene, _ time: Double) -> Int { scene.gone > 0.4 ? 0 : TourScript.step(at: time) }

    private func go(to step: Int) {
        guard !reduceMotion else { return clock.jump(to: TourScript.steps[step].still) }
        let now = Date.now, left = scene(at: now)
        jump = (left, shownStep(in: left, clock.time(at: now)), now)
        clock.jump(to: TourScript.steps[step].start + (step > 0 ? 0.05 : 0))
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            if jump?.at == now { jump = nil }
        }
    }

    /// The old line goes out at one side, the new one comes in at the other.
    private func headline(_ step: Int, _ time: Double, _ date: Date) -> some View {
        let count = TourScript.steps.count
        var from = (step + count - 1) % count, seconds = time - TourScript.steps[step].start
        if let jump {
            (from, seconds) = (jump.step, date.timeIntervalSince(jump.at))
        } else if step == 0 {
            // The first line comes back while the scene leaves, and the next round begins with it.
            seconds = time > TourScript.leaves ? time - Self.firstLineReturns : 1
        }
        let isForward = step > from || from == count - 1 && step == 0
        let amount = reduceMotion || from == step ? 1 : Self.rolling.value(at: TourMotion.clamp(seconds / 0.42)), height = isForward ? 46.0 : -46
        return ZStack {
            if amount < 1 { SheetTitle(TourScript.steps[from].title).offset(y: -height * amount).accessibilityHidden(true) }
            SheetTitle(TourScript.steps[step].title).offset(y: height * (1 - amount))
        }
        .frame(width: 820, height: 46)
        .clipped()
        .offset(y: 40)
    }

    private static let rolling = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.22, y: 1), endControlPoint: UnitPoint(x: 0.36, y: 1))
    /// The moment `gone` passes 0.4.
    private static let firstLineReturns = TourScript.leaves + 0.447 * (TourScript.length - TourScript.leaves)

    @ViewBuilder
    private func hint(at time: Double) -> some View {
        if let index = TourScript.hints.firstIndex(where: { time >= $0.on && time < $0.off + 0.2 }) {
            let hint = TourScript.hints[index]
            let coming = TourMotion.settle(time, hint.on, over: 0.4), leaving = TourMotion.settle(time, hint.off, over: 0.2)
            TourHint(index: index, isHeld: hint.held.contains(time), nextKeys: nextKeys).equatable()
                .scaleEffect(0.95 + 0.05 * coming)
                .offset(y: (1 - coming) * 18 + leaving * 8)
                .opacity(min(1, coming * 1.6) * (1 - leaving))
                .frame(width: 820)
                .offset(y: 388)
                .accessibilityHidden(true)
        }
    }
}

/// The steps below the picture. A click goes there.
private struct TourSteps: View, Equatable {
    let current: Int
    /// With Reduce Motion a click shows the step's still (`choose` is another one then).
    let areStills: Bool
    let choose: (Int) -> Void

    nonisolated static func == (one: Self, other: Self) -> Bool { one.current == other.current && one.areStills == other.areStills }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(TourScript.steps.indices, id: \.self) { index in
                Button(TourScript.steps[index].name) { choose(index) }
                    .buttonStyle(StepStyle(isCurrent: index == current))
                    .accessibilityAddTraits(index == current ? .isSelected : [])
            }
        }
    }

    private struct StepStyle: ButtonStyle {
        let isCurrent: Bool

        func makeBody(configuration: Configuration) -> some View { StepLabel(label: configuration.label, isCurrent: isCurrent) }
    }

    private struct StepLabel<Label: View>: View {
        let label: Label
        let isCurrent: Bool
        @State private var isHovered = false

        var body: some View {
            label
                .font(.system(size: 13, weight: isCurrent ? .semibold : .medium))
                .foregroundStyle(isCurrent ? Sheet.blue : Sheet.quiet)
                .padding(.horizontal, 13)
                .frame(height: 28)
                .background(isCurrent ? Sheet.pale : isHovered ? Sheet.color(0x1C2846).opacity(0.07) : .clear, in: Capsule())
                .contentShape(Capsule())
                .onHover { isHovered = $0 }
        }
    }
}

/// What to do, with the keys it takes.
private struct TourHint: View, Equatable {
    let index: Int
    let isHeld: Bool
    let nextKeys: KeyCombo?

    private var keys: [String] {
        switch TourScript.hints[index].keys {
        case .none: []
        case .shift: ["⇧"]
        case .next: nextKeys?.parts ?? []
        }
    }

    var body: some View {
        let hint = TourScript.hints[index]
        HStack(spacing: 6) {
            ForEach(keys, id: \.self) { key in
                let shape = RoundedRectangle(cornerRadius: 7)
                Text(key)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isHeld ? .white : Sheet.ink)
                    .padding(.horizontal, key.count > 1 ? 7 : 0)
                    .frame(minWidth: 28, minHeight: 28)
                    .background(isHeld ? Sheet.blue : .white, in: shape)
                    .overlay { shape.strokeBorder(.black.opacity(isHeld ? 0 : 0.12), lineWidth: 1) }
                    .background { shape.fill(Sheet.color(0x142242).opacity(isHeld ? 0 : 0.24)).offset(y: 2) }
                    .offset(y: isHeld ? 2 : 0)
            }
            HStack(spacing: 7) {
                if hint.hasButton {
                    Text("Click")
                    Image(systemName: StackStyle.tabBar.switchSymbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Sheet.blue)
                        .frame(width: 26, height: 26)
                        .background(TourBar.mark, in: Circle())
                }
                Text(hint.text)
            }
            .padding(.leading, 5)
        }
        .font(.system(size: 16, weight: .semibold))
        .tracking(-0.2)
        .fixedSize()
        .padding(.leading, keys.isEmpty ? 15 : 8).padding(.trailing, 20)
        .frame(height: 44)
        .modifier(TourGlass(shape: Capsule()))
    }
}

/// Something light that floats over the picture. No blur: it is nearly opaque.
private struct TourGlass<Outline: InsettableShape>: ViewModifier {
    let shape: Outline

    func body(content: Content) -> some View {
        content
            .background(LinearGradient(colors: [.white.opacity(0.95), Sheet.color(0xF6F9FF).opacity(0.86)], startPoint: .top, endPoint: .bottom), in: shape)
            .background {
                ZStack {
                    shape.inset(by: 10).fill(.white).shadow(color: Sheet.color(0x0F1D40).opacity(0.36), radius: 12, y: 10)
                    shape.fill(Sheet.color(0x18243C).opacity(0.15)).padding(-0.75)
                }
            }
    }
}

private struct TourPointer: View {
    let isResizing: Bool
    let isPressed: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isResizing {
                arrows.fill(.black).overlay { arrows.stroke(.white, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round)) }.offset(x: -10, y: -6)
            } else {
                arrow.fill(.black).overlay { arrow.stroke(.white, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round)) }
                    .frame(width: 20, height: 24)
                    .scaleEffect(isPressed ? 0.88 : 1, anchor: UnitPoint(x: 0.1, y: 0.08))
            }
        }
        .frame(width: 24, height: 28, alignment: .topLeading)
        .shadow(color: .black.opacity(0.32), radius: 0.75, y: 1.5)
        .accessibilityHidden(true)
    }

    private var arrow: Path {
        Path { path in
            path.addLines([(2, 1.6), (2, 18.7), (6.2, 14.8), (8.9, 21.1), (12.1, 19.7), (9.4, 13.6), (15.2, 13.6)].map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
        }
    }

    private var arrows: Path {
        Path { path in
            path.addLines([(1.5, 8), (7.1, 2.8), (7.1, 6.3), (16.9, 6.3), (16.9, 2.8), (22.5, 8), (16.9, 13.2), (16.9, 9.7), (7.1, 9.7), (7.1, 13.2)].map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
        }
    }
}

// MARK: - The stage

/// Draws a `TourScene`: two zones on the sheet, three windows, and what Multisway shows above them. No desktop behind it.
private struct TourStage: View {
    let scene: TourScene

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array([scene.left, scene.right].enumerated()), id: \.offset) { _, zone in
                Sheet.pale.opacity(0.5).modifier(Placed(frame: zone))
            }
            SheetPoints(x: [TourScene.edges.left, scene.seam, TourScene.edges.right], y: [TourScene.top, TourScene.top + TourScene.height])
            ForEach(TourWindow.Kind.allCases, id: \.self) { kind in
                if let window = scene.windows[kind], window.shown > 0.002 { self.window(kind, window).zIndex(window.depth) }
            }
            // Under a tab bar the window's upper corners are filled.
            if scene.leftBar.flat > 0.8 {
                TourBar.surface.modifier(Placed(frame: CGRect(x: scene.left.minX + 3, y: scene.left.minY + 33, width: scene.left.width - 6, height: 12)))
                    .opacity(TourMotion.clamp(scene.leftBar.flat * 8 - 7))
                    .zIndex(2)
            }
            TourBar(bar: scene.rightBar).zIndex(20)
            TourBar(bar: scene.leftBar).zIndex(20)
            lit.zIndex(30)
            seam.zIndex(31)
            if scene.lift > 0 { lifted.zIndex(40) }
        }
        .frame(width: 820, height: 580, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("Animation. A window is dragged into the right zone with Shift held. A second one is dropped on the same zone and the two become a stack with a pill on top. A click on a tab and a shortcut switch between them. A tab is dragged to the left zone and its window goes with it. The line between the zones is dragged and both sides resize. Last, the pill becomes a tab bar.")
    }

    private func window(_ kind: TourWindow.Kind, _ window: TourScene.Window) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous), shade = Sheet.color(0x0F1D40)
        return TourWindow(kind: kind, isFront: scene.front == kind).equatable()
            .clipShape(shape)
            .background {
                ZStack {
                    shape.inset(by: window.isLifted ? 14 : 10).fill(.white)
                        .shadow(color: shade.opacity(window.isLifted ? 0.5 : 0.34), radius: window.isLifted ? 22 : 10, y: window.isLifted ? 28 : 10)
                    shape.fill(Sheet.color(0x0F1423).opacity(0.18)).padding(-0.75)
                }
            }
            .frame(width: window.frame.width, height: window.frame.height)
            .scaleEffect(0.86 + 0.14 * window.shown)
            .opacity(TourMotion.clamp(window.shown * 1.5))
            .offset(x: window.frame.minX, y: window.frame.minY)
    }

    /// The zone under a dragged window or tab.
    private var lit: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return shape.fill(Sheet.system.opacity(0.12))
            .overlay { shape.strokeBorder(Sheet.color(0x3D97F2), lineWidth: 2) }
            .modifier(Placed(frame: scene.lit.frame))
            .opacity(scene.lit.amount)
    }

    /// The line between the zones with its grip.
    private var seam: some View {
        ZStack(alignment: .topLeading) {
            Sheet.system.opacity(scene.isGripPressed ? 1 : 0)
                .modifier(Placed(frame: CGRect(x: scene.seam - 1, y: TourScene.top + 3, width: 2, height: TourScene.height - 6)))
            Capsule().fill(.white)
                .background { Capsule().fill(Sheet.blue.opacity(0.6)).padding(-1).shadow(color: .black.opacity(0.3), radius: 3, y: 2) }
                .frame(width: 7, height: 52)
                .scaleEffect(y: 0.6 + 0.4 * scene.grip)
                .offset(x: scene.seam - 3.5, y: 244)
                .opacity(scene.grip)
        }
    }

    private var lifted: some View {
        VStack(spacing: 4) {
            Image(TourWindow.Kind.calendar.icon).resizable().frame(width: 24, height: 24)
                .frame(width: 38, height: 38)
                .modifier(TourGlass(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
            Text(TourWindow.Kind.calendar.name).font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 7).padding(.vertical, 1)
                .modifier(TourGlass(shape: RoundedRectangle(cornerRadius: 8, style: .continuous)))
        }
        .frame(width: 90)
        .scaleEffect((0.7 + 0.3 * scene.lift) * (1 + 0.12 * scene.liftGrowth))
        .opacity(TourMotion.clamp(scene.lift * 1.3))
        .offset(x: scene.pointer.x - 45, y: scene.pointer.y - 19)
    }
}

private struct Placed: ViewModifier {
    let frame: CGRect

    func body(content: Content) -> some View {
        content.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }
}

/// One shape that is a pill, a tab bar, or anything between. Its measures are the app's own.
private struct TourBar: View {
    private typealias Motion = TourMotion
    static let surface = Sheet.color(0xF0F4FC).opacity(0.985)
    static let mark = Sheet.color(0x2F68D8).opacity(0.17)
    let bar: TourScene.Bar

    var body: some View {
        if bar.shown > 0.002 {
            let opened = Motion.clamp(bar.opened), flat = bar.flat, count = CGFloat(bar.kinds.count)
            let cell = Motion.mix(30, 100, opened), width = 8 + cell * count + 48 * opened
            let frame = Motion.mix(CGRect(x: bar.zone.midX - width / 2, y: bar.zone.minY + 10, width: width, height: Motion.mix(30, 34, opened)),
                                   CGRect(x: bar.zone.minX + 3, y: bar.zone.minY + 3, width: bar.zone.width - 6, height: 30), flat)
            let tab = Motion.mix(cell, (bar.zone.width - 42) / count, flat), half = frame.height / 2
            let shape = UnevenRoundedRectangle(topLeadingRadius: Motion.mix(half, 11, flat), bottomLeadingRadius: half * (1 - flat),
                                               bottomTrailingRadius: half * (1 - flat), topTrailingRadius: Motion.mix(half, 11, flat), style: .continuous)
            ZStack(alignment: .topLeading) {
                Self.surface
                Capsule().fill(Self.mark)
                    .frame(width: tab - 4, height: frame.height - 6)
                    .offset(x: 6 + tab * bar.selection, y: 3)
                Capsule().fill(Sheet.system)
                    .frame(width: 12 + 4 * flat, height: 2)
                    .offset(x: 4 + tab * (bar.selection + 0.5) - 6 - 2 * flat, y: frame.height - 7)
                ForEach(Array(bar.kinds.enumerated()), id: \.offset) { index, kind in
                    self.tab(kind, isSelected: abs(bar.selection - Double(index)) < 0.5, width: tab, height: frame.height, opened: opened)
                        .opacity(index == 1 ? 1 - 0.65 * bar.dimmed : 1)
                        .offset(x: 4 + tab * CGFloat(index))
                }
                let buttons = Motion.clamp((opened - 0.4) / 0.5) * (1 - Motion.clamp(flat * 2)), top = half - 10
                button(StackStyle.tabBar.switchSymbol, isLit: bar.isButtonLit).offset(x: frame.width - 46, y: top).opacity(buttons)
                button("xmark", isLit: false).offset(x: frame.width - 24, y: top).opacity(buttons)
                button(StackStyle.pill.switchSymbol, isLit: false).offset(x: frame.width - 27, y: top).opacity(Motion.clamp(flat * 2 - 1))
            }
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .clipShape(shape)
            .background {
                ZStack {
                    if flat < 0.5 { shape.inset(by: 8).fill(.white).shadow(color: Sheet.color(0x0F1D40).opacity(0.36), radius: 12, y: 10) }
                    shape.fill(Sheet.color(0x18243C).opacity(0.15)).padding(-0.75)
                }
            }
            .scaleEffect(0.8 + 0.2 * bar.shown, anchor: UnitPoint(x: 0.5, y: 0.5))
            .opacity(Motion.clamp(bar.shown * 1.6))
            .offset(x: frame.minX, y: frame.minY)
        }
    }

    private func tab(_ kind: TourWindow.Kind, isSelected: Bool, width: CGFloat, height: CGFloat, opened: Double) -> some View {
        let named = Double(Motion.mix(CGFloat(Motion.clamp((opened - 0.35) / 0.5)), 1, bar.flat))
        // In the tab bar icon and name are in the middle, in the pill they start at the left.
        let lead = Motion.mix(Motion.mix(7, 10, opened), max(10, (width - 22 - kind.nameWidth) / 2), bar.flat)
        return HStack(spacing: 6) {
            Image(kind.icon).resizable().frame(width: 16, height: 16)
            if named > 0.02 {
                Text(kind.name).font(.system(size: 12, weight: isSelected ? .semibold : .regular)).lineLimit(1).opacity(named)
            }
        }
        .padding(.leading, lead)
        .padding(.trailing, 8 * max(opened, bar.flat))
        .frame(width: width, height: height, alignment: .leading)
        .clipped()
    }

    private func button(_ symbol: String, isLit: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(isLit ? Sheet.blue : Sheet.quiet)
            .frame(width: 20, height: 20)
            .background(isLit ? Self.mark : .clear, in: Circle())
    }
}

/// A window with content one recognizes. Drawn once for each size, then only moved.
private struct TourWindow: View, Equatable {
    enum Kind: CaseIterable {
        case reference, inbox, calendar

        var title: String {
            switch self {
            case .reference: "Reference.pdf"
            case .inbox: "Inbox"
            case .calendar: "December"
            }
        }

        /// As its tab shows it, and how wide that is in 12 points.
        var name: String {
            switch self {
            case .reference: "Reference"
            case .inbox: "Inbox"
            case .calendar: "Calendar"
            }
        }

        var nameWidth: CGFloat {
            switch self {
            case .reference: 58
            case .inbox: 34
            case .calendar: 54
            }
        }

        var icon: String {
            switch self {
            case .reference: "PictureDocument"
            case .inbox: "PictureMail"
            case .calendar: "PictureCalendar"
            }
        }
    }

    let kind: Kind
    /// Only the window in front has colored buttons.
    let isFront: Bool

    private static let line = Sheet.color(0x141C2E).opacity(0.09)
    private static let faint = Sheet.color(0xD5D6DB)
    private static let dim = Sheet.color(0x77777D)

    var body: some View {
        Canvas { context, size in
            let body = CGRect(x: 0, y: 42, width: size.width, height: max(0, size.height - 42))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            var content = context
            content.clip(to: Path(body))
            switch kind {
            case .reference: Self.drawReference(in: content, body)
            case .inbox: Self.drawInbox(in: content, body)
            case .calendar: Self.drawCalendar(in: content, body)
            }
            context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 42)), with: .color(Sheet.color(0xF4F4F5)))
            context.fill(Path(CGRect(x: 0, y: 41, width: size.width, height: 1)), with: .color(Self.line))
            for (index, color) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
                context.fill(Path(ellipseIn: CGRect(x: 11 + 15.5 * CGFloat(index), y: 16.25, width: 9.5, height: 9.5)), with: .color(isFront ? Sheet.color(color) : Self.faint))
            }
            Self.write(kind.title, 12, .semibold, isFront ? Sheet.ink : Self.dim, at: CGPoint(x: 63.5, y: 21), in: context)
        }
    }

    @discardableResult
    private static func write(_ text: String, _ size: CGFloat, _ weight: Font.Weight, _ color: Color, at point: CGPoint, anchor: UnitPoint = .leading,
                              in context: GraphicsContext) -> CGFloat {
        let text = context.resolve(Text(text).font(.system(size: size, weight: weight)).foregroundStyle(color))
        context.draw(text, at: point, anchor: anchor)
        return text.measure(in: CGSize(width: 1000, height: 100)).width
    }

    private static func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, height: CGFloat = 4, _ color: Color, in context: GraphicsContext) {
        context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: height / 2), with: .color(color))
    }

    /// A page with a chart on a gray desk.
    private static func drawReference(in context: GraphicsContext, _ body: CGRect) {
        context.fill(Path(body), with: .color(Sheet.color(0xDFE0E4)))
        let page = CGRect(x: body.midX - 128, y: body.minY + 14, width: 256, height: 340)
        var shadowed = context
        shadowed.addFilter(.shadow(color: Sheet.color(0x0F1423).opacity(0.16), radius: 2.5, y: 1))
        shadowed.fill(Path(page), with: .color(.white))
        let left = page.minX + 24, width: CGFloat = 208
        var y = page.minY + 18
        bar(left, y, width * 0.52, height: 7, dim.opacity(0.75), in: context)
        y += 19
        for (amount, color) in [(0.96, faint), (0.9, faint), (0.94, Sheet.color(0xFFD84A)), (0.58, faint)] {
            bar(left, y, width * amount, color, in: context)
            y += 11
        }
        y += 7
        for (index, amount) in [0.44, 0.62, 0.52, 0.94, 0.36].enumerated() {
            let height = 72.5 * amount
            context.fill(Path(CGRect(x: left + 6 + 41 * CGFloat(index), y: y + 72.5 - height, width: 32, height: height)), with: .color(index == 3 ? Sheet.color(0xD0533B) : faint))
        }
        context.fill(Path(CGRect(x: left + 6, y: y + 72.5, width: width - 12, height: 1.5)), with: .color(faint))
        y += 88
        for amount in [0.92, 0.97, 0.84, 0.95, 0.46, 0.9, 0.88] {
            bar(left, y, width * amount, faint, in: context)
            y += 11
        }
    }

    private static func drawInbox(in context: GraphicsContext, _ body: CGRect) {
        let mails: [(name: String, time: String, text: String, color: Int)] = [
            ("Priya Kamath", "09:12", "Notes from the review", 0x8E6BBF), ("June Okafor", "08:40", "Figure 3.2 is updated", 0xC0803A),
            ("Marco Bellini", "08:05", "Outline for chapter 3", 0x3E7FB8), ("Ana Costa", "Fri", "Lunch on Thursday?", 0x5B9A62),
            ("Sam Keller", "Fri", "Photos from the walk", 0xB8596F), ("City Library", "Thu", "Your book is here", 0x5D6FB0),
        ]
        for (index, mail) in mails.enumerated() {
            let y = body.minY + 46 * CGFloat(index), isSelected = index == 0
            if isSelected { context.fill(Path(CGRect(x: 0, y: y, width: body.width, height: 46)), with: .color(Sheet.system)) }
            context.fill(Path(ellipseIn: CGRect(x: 11, y: y + 8, width: 28, height: 28)), with: .color(Sheet.color(mail.color)))
            write(String(mail.name.prefix(1)), 10.5, .semibold, .white, at: CGPoint(x: 25, y: y + 22), anchor: .center, in: context)
            write(mail.name, 11, .semibold, isSelected ? .white : Sheet.ink, at: CGPoint(x: 48, y: y + 15.25), in: context)
            write(mail.time, 10, .regular, isSelected ? .white.opacity(0.86) : dim, at: CGPoint(x: body.width - 13, y: y + 15.25), anchor: .trailing, in: context)
            write(mail.text, 11, .regular, isSelected ? .white.opacity(0.86) : dim, at: CGPoint(x: 48, y: y + 29.75), in: context)
            if !isSelected { context.fill(Path(CGRect(x: 0, y: y + 45, width: body.width, height: 1)), with: .color(line)) }
        }
    }

    private static func drawCalendar(in context: GraphicsContext, _ body: CGRect) {
        typealias Event = (name: String, top: CGFloat, height: CGFloat, color: Int)
        let blue = 0x2E9BDA, orange = 0xE59A2F, green = 0x3BA55D
        let days: [(name: String, events: [Event])] = [
            ("Mon", [("Write", 44, 58, orange), ("Dentist", 148, 30, green)]), ("Tue", [("Standup", 34, 22, blue), ("Review", 82, 50, blue)]),
            ("Wed", [("Standup", 34, 22, blue), ("Focus", 66, 84, orange)]), ("Thu", [("Lunch", 98, 40, 0x9A5BD0), ("Edit", 160, 46, orange)]),
            ("Fri", [("Standup", 34, 22, blue), ("Plan", 74, 40, blue), ("Library", 172, 28, green)]),
        ]
        let width = body.width / 5
        for y in stride(from: body.minY + 25, to: body.maxY, by: 34) { context.fill(Path(CGRect(x: 0, y: y, width: body.width, height: 1)), with: .color(line)) }
        for (index, day) in days.enumerated() {
            let x = width * CGFloat(index), isToday = index == 3
            if index > 0 { context.fill(Path(CGRect(x: x, y: body.minY, width: 1, height: body.height)), with: .color(line)) }
            let name = context.resolve(Text("\(day.name) ").font(.system(size: 10.5)).foregroundStyle(dim))
            let number = context.resolve(Text("\(14 + index)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(isToday ? .white : Sheet.ink))
            let room = CGSize(width: 100, height: 40), first = name.measure(in: room).width, second = isToday ? 17 : number.measure(in: room).width
            let left = x + (width - first - second) / 2, middle = body.minY + 13
            context.draw(name, at: CGPoint(x: left, y: middle), anchor: .leading)
            if isToday { context.fill(Path(ellipseIn: CGRect(x: left + first, y: middle - 8.5, width: 17, height: 17)), with: .color(Sheet.color(0xE8453C))) }
            context.draw(number, at: CGPoint(x: left + first + second / 2, y: middle), anchor: .center)
            for event in day.events {
                let frame = CGRect(x: x + 2, y: body.minY + event.top, width: width - 4, height: event.height), color = Sheet.color(event.color)
                var card = context
                card.clip(to: Path(roundedRect: frame, cornerRadius: 4))
                card.fill(Path(frame), with: .color(.white))
                card.fill(Path(frame), with: .color(color.opacity(0.2)))
                card.fill(Path(CGRect(x: frame.minX, y: frame.minY, width: 3, height: frame.height)), with: .color(color))
                // The name is darker than its color.
                write(event.name, 9.5, .semibold, Sheet.ink, at: CGPoint(x: frame.minX + 6, y: frame.minY + 8), in: card)
                card.opacity = 0.62
                write(event.name, 9.5, .semibold, color, at: CGPoint(x: frame.minX + 6, y: frame.minY + 8), in: card)
            }
        }
    }
}
