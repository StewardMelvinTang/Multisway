import AppKit
import SwiftUI

/// The moving picture above Settings → Window Stacks → Style: how a stack looks in the chosen style, and what its tabs can do.
struct StackPicture: View {
    let style: StackStyle

    var body: some View {
        SettingsPicture(length: StackScript.length, still: StackScript.still) { StackScript.scene(at: $0, style: style) }
            // Another style starts from the beginning.
            .id(style)
            .accessibilityLabel(style == .pill
                ? "A click on an app’s icon in the pill shows its window. An icon is dragged to another zone, and down from the pill to make its window a floating one."
                : "A click on a tab shows its window. A tab is dragged to another zone, and down from the tab bar to make its window a floating one.")
    }
}

/// The moving picture above Settings → Window Stacks → Pill: the pill can be dragged to a side of its zone, and back.
struct PillPicture: View {
    var body: some View {
        SettingsPicture(length: PillScript.length, still: PillScript.still, scene: PillScript.scene)
            .accessibilityLabel("The pill is dragged to the right side of its zone and turns upright there. Then it is dragged back to the top.")
    }
}

/// The moving picture above Settings → Snapping & Movement → Snapping: ⇧ while dragging a window, and ⌘ for several zones.
struct SnapPicture: View {
    var body: some View {
        SettingsPicture(length: SnapScript.length, still: SnapScript.still, scene: SnapScript.scene)
            .accessibilityLabel("A window is dragged with Shift held and fills a zone. With Command held too, another one fills two zones.")
    }
}

/// Plays a script over and over while Settings is the window in use. After that it goes on to the end of its round, and then
/// rests at the beginning. Where nobody can see it, it rests at once. Nothing runs while it rests. With Reduce Motion it is
/// a still.
private struct SettingsPicture: View {
    let length: Double
    /// The moment that shows the most, for the still.
    let still: Double
    let scene: (Double) -> MiniScene
    /// When the first round began. Nil while it rests.
    @State private var start: Date?
    @State private var isInView = true
    @State private var isWindowVisible = true
    @Environment(\.controlActiveState) private var active
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isInUse: Bool { active != .inactive }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: start == nil)) { context in
            let time = start.map { max(0, context.date.timeIntervalSince($0)).truncatingRemainder(dividingBy: length) } ?? 0
            MiniDesktop(scene: scene(reduceMotion ? still : time))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .onGeometryChange(for: Bool.self) { proxy in
            guard let room = proxy.bounds(of: .scrollView) else { return true }
            return room.intersects(CGRect(origin: .zero, size: proxy.size))
        } action: { isInView = $0 }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
            // Hidden, minimized, covered, or on another Space.
            guard let window = note.object as? NSWindow, window.contentView is NSHostingView<SettingsView> else { return }
            isWindowVisible = window.occlusionState.contains(.visible)
        }
        .task(id: [isInUse, isInView, isWindowVisible, reduceMotion]) {
            if isInUse, isInView, !reduceMotion {
                if start == nil { start = .now }
            } else if isInView, isWindowVisible, !reduceMotion, let start {
                let round = Date.now.timeIntervalSince(start).truncatingRemainder(dividingBy: length)
                try? await Task.sleep(for: .seconds(length - round))
                if !Task.isCancelled { self.start = nil }
            } else {
                start = nil
            }
        }
    }
}

/// Click a tab, drag one to the other zone, then pull it down from there: its window floats.
enum StackScript {
    static let length = 11.6
    static let still = 4.3
    private static let left = MiniLayout.columns(0, 0, of: 2), right = MiniLayout.columns(1, 1, of: 2)
    /// Where the floating window ends up, its middle under the pointer.
    private static let loose = CGRect(x: 82, y: 68, width: 190, height: 124)

    private static let click = 1.35
    /// The tab is pulled, is over the other zone, and is let go there. Then it is pulled again, is far enough from its bar, and
    /// is let go in its own zone.
    private static let toZone = (pull: 2.75, over: 3.5, drop: 4.75)
    private static let out = (pull: 6.35, far: 6.74, drop: 8.25)
    /// Everything goes back to how it was.
    private static let back = 10.4

    static func scene(at time: Double, style: StackStyle) -> MiniScene {
        typealias Motion = MiniMotion
        let back = Motion.ramp(time, back, back + 0.55)
        let clicked = Motion.ramp(time, click, click + 0.26) * (1 - back)
        // The window goes to the left stack, then out of it, and at the end back to where it was.
        let moved = Motion.ramp(time, toZone.drop, toZone.drop + 0.28), freed = Motion.ramp(time, out.drop, out.drop + 0.28)
        let outZone = Motion.pulse(time, toZone.pull + 0.06, toZone.drop, over: 0.12)
        let outFree = Motion.pulse(time, out.pull + 0.06, out.drop, over: 0.12)

        var leftBar = MiniScene.Bar(id: "left", zone: left, style: style,
                                    tabs: [.init(kind: .document), .init(kind: .calendar),
                                           .init(kind: .chat, presence: moved * (1 - freed), dimmed: outFree)], selection: 0)
        var rightBar = MiniScene.Bar(id: "right", zone: right, style: style,
                                     tabs: [.init(kind: .mail), .init(kind: .notes), .init(kind: .chat, presence: max(1 - moved, back), dimmed: outZone)],
                                     selection: clicked)
        leftBar.selection = 1 + moved * (1 - freed)
        if style == .pill {
            rightBar.expansion = Motion.pulse(time, click - 0.55, toZone.pull + 0.22, over: 0.3)
            leftBar.expansion = Motion.pulse(time, out.pull - 0.6, out.pull + 0.3, over: 0.3)
        }

        // Where the pointer goes. The bars are taken as they are when it gets there.
        func at(_ kind: MiniScene.Kind, _ bar: MiniScene.Bar, _ tabs: [MiniScene.Kind]) -> CGPoint {
            var bar = bar
            bar.tabs = tabs.map { .init(kind: $0) }
            bar.expansion = 1
            let middle = bar.middle(of: kind)
            return CGPoint(x: middle.x - 1, y: middle.y + 1)
        }
        let rest = CGPoint(x: 432, y: 132), over = CGPoint(x: left.minX + 58, y: 90), free = CGPoint(x: loose.midX, y: loose.midY)
        let point = Motion.point(on: [(0.35, rest), (click - 0.15, at(.notes, rightBar, [.mail, .notes, .chat])), (click + 0.45, at(.notes, rightBar, [.mail, .notes, .chat])),
                                      (toZone.pull - 0.25, at(.chat, rightBar, [.mail, .notes, .chat])), (toZone.pull, at(.chat, rightBar, [.mail, .notes, .chat])),
                                      (toZone.over + 0.35, over), (toZone.drop + 0.35, over),
                                      (out.pull - 0.25, at(.chat, leftBar, [.document, .calendar, .chat])), (out.pull, at(.chat, leftBar, [.document, .calendar, .chat])),
                                      (out.far + 0.66, free), (out.drop + 0.35, free), (Self.back + 0.7, rest)], at: time)

        let windowTop = style == .tabBar ? MiniLayout.tabBar : 0
        func inside(_ zone: CGRect) -> CGRect { CGRect(x: zone.minX, y: zone.minY + windowTop, width: zone.width, height: zone.height - windowTop) }
        let tabs = style == .tabBar
        var windows = [MiniScene.Window(kind: .calendar, frame: inside(left), depth: 1, underTabs: tabs),
                       .init(kind: .mail, frame: inside(right), depth: 2, underTabs: tabs)]
        if time >= click, back < 1 { windows.append(.init(kind: .notes, frame: inside(right), depth: 3, opacity: 1 - back, underTabs: tabs)) }
        if time >= toZone.drop, freed <= 0 { windows.append(.init(kind: .chat, frame: inside(left), depth: 4, underTabs: tabs)) }
        if freed > 0, back < 1 {
            let grown = Motion.spring(time, out.drop, response: 0.42)
            windows.append(.init(kind: .chat, frame: loose, depth: 5, lifted: 1, opacity: min(1, 3 * freed) * (1 - back), scale: 0.25 + 0.75 * grown - 0.08 * back))
        }

        var scene = MiniScene(windows: windows, bars: [leftBar, rightBar], pointer: point)
        scene.highlights = [.init(title: "Left Zone", frame: left, amount: Motion.pulse(time, toZone.over, toZone.drop))]
        if outZone > 0 {
            scene.carried = .init(kind: .chat, shown: outZone, overZone: Motion.spring(time, toZone.over) * (1 - Motion.ramp(time, toZone.drop, toZone.drop + 0.12)))
        } else if outFree > 0 {
            scene.carried = .init(kind: .chat, shown: outFree, floating: Motion.spring(time, out.far))
        }
        scene.pressed = max(Motion.pulse(time, click - 0.06, click + 0.06, over: 0.07), Motion.pulse(time, toZone.pull - 0.2, toZone.drop, over: 0.08),
                            Motion.pulse(time, out.pull - 0.2, out.drop, over: 0.08))
        let texts = style == .pill
            ? ["Click an icon to switch windows", "Drag an icon to another zone", "Drag an icon down for a floating window"]
            : ["Click a tab to switch windows", "Drag a tab to another zone", "Drag a tab down for a floating window"]
        (scene.caption, scene.captionShown) = caption(at: time, [(0, texts[0]), (2.35, texts[1]), (5.95, texts[2])].map { ($0.0, MiniScene.Caption(text: $0.1)) },
                                                      length: length)
        return scene
    }
}

/// The pill is dragged to the side of its zone, by its end, and turns upright there. Then back to the top, by the row with its
/// buttons.
enum PillScript {
    static let length = 10.0
    static let still = 3.2
    private static let left = MiniLayout.columns(0, 0, of: 2), right = MiniLayout.columns(1, 1, of: 2)

    /// The pill is grabbed, is close enough to the side (or far enough from it), and is let go.
    private static let there = (grab: 1.6, turn: 2.15, drop: 3.5)
    private static let back = (grab: 6.2, turn: 6.75, drop: 7.9)

    static func scene(at time: Double) -> MiniScene {
        typealias Motion = MiniMotion
        var bar = MiniScene.Bar(id: "right", zone: right, style: .pill, tabs: [.init(kind: .mail), .init(kind: .notes), .init(kind: .chat)], selection: 1)
        // At the top, and where it is dropped at the side, open.
        bar.expansion = 1
        let top = CGPoint(x: bar.flat.midX, y: bar.flat.midY), drop = CGPoint(x: right.maxX - 54, y: 98)
        let end = CGPoint(x: bar.flat.minX + 4, y: top.y + 1)
        bar.place = drop
        let row = CGPoint(x: bar.standing.minX + 13, y: bar.standing.maxY - 10)
        func from(_ start: CGPoint, _ a: CGPoint, to b: CGPoint) -> CGPoint { CGPoint(x: start.x + b.x - a.x, y: start.y + b.y - a.y) }
        // At the side the pill stops, and the pointer goes on over it.
        let dropped = CGPoint(x: bar.standing.minX + 20, y: end.y + drop.y - top.y), returned = from(row, drop, to: top), rest = CGPoint(x: 356, y: 134)
        let point = Motion.point(on: [(0.4, rest), (there.grab - 0.25, end), (there.grab, end), (there.drop - 0.35, dropped), (there.drop + 0.35, dropped),
                                      (there.drop + 1.05, rest), (back.grab - 0.95, rest), (back.grab - 0.25, row), (back.grab, row),
                                      (back.drop - 0.35, returned), (back.drop + 0.35, returned), (back.drop + 1.1, rest)], at: time)

        // While it is held it goes where the pointer goes.
        bar.place = time < there.grab ? nil : time < there.drop ? from(top, end, to: point) : time < back.grab ? drop
            : time < back.drop ? from(drop, row, to: point) : nil
        bar.upright = Motion.pulse(time, there.turn, back.turn, over: 0.26)
        bar.expansion = max(Motion.pulse(time, there.grab - 0.7, there.drop + 0.6, over: 0.3), Motion.pulse(time, back.grab - 0.7, back.drop + 0.55, over: 0.3))

        var scene = MiniScene(windows: [.init(kind: .document, frame: left, depth: 1), .init(kind: .notes, frame: right, depth: 2)], bars: [bar], pointer: point)
        scene.pressed = max(Motion.pulse(time, there.grab - 0.12, there.drop, over: 0.08), Motion.pulse(time, back.grab - 0.12, back.drop, over: 0.08))
        (scene.caption, scene.captionShown) = caption(at: time, [(0, .init(text: "Drag the pill to a side to turn it upright")),
                                                                 (5.0, .init(text: "Drag it back to the top any time"))], length: length)
        return scene
    }
}

/// ⇧ and a drag fill a zone. With ⌘ as well, a second window fills two.
enum SnapScript {
    static let length = 11.2
    static let still = 6.9
    private static let first = MiniLayout.columns(0, 0, of: 3), last = MiniLayout.columns(2, 2, of: 3), both = MiniLayout.columns(1, 2, of: 3)
    private static let calendar = CGRect(x: 196, y: 48, width: 176, height: 122), mail = CGRect(x: 292, y: 72, width: 182, height: 122)

    private static let one = (grab: 1.15, shift: 1.75, over: 2.1, drop: 3.15)
    private static let two = (grab: 4.55, shift: 5.15, over: 5.55, command: 6.35, drop: 7.7)
    private static let back = 10.0

    static func scene(at time: Double) -> MiniScene {
        typealias Motion = MiniMotion
        let back = Motion.ramp(time, back, back + 0.55)
        // Held near the middle of its title bar.
        func hold(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.minX + frame.width * 0.5, y: frame.minY + 11) }
        let atFirst = CGPoint(x: first.midX, y: 74), atLast = CGPoint(x: last.midX - 8, y: 86), atBoth = CGPoint(x: both.midX - 34, y: 90)
        let point = Motion.point(on: [(0.3, CGPoint(x: 404, y: 150)), (one.grab - 0.15, hold(calendar)), (one.grab, hold(calendar)), (one.over + 0.35, atFirst),
                                      (one.drop + 0.35, atFirst), (two.grab - 0.15, hold(mail)), (two.grab, hold(mail)), (two.over + 0.3, atLast),
                                      (two.command + 0.05, atLast), (two.command + 0.65, atBoth), (two.drop + 0.6, atBoth), (Self.back + 0.7, CGPoint(x: 404, y: 150))], at: time)

        func window(_ kind: MiniScene.Kind, _ loose: CGRect, _ grab: Double, _ drop: Double, at end: CGPoint, _ target: CGRect, depth: Double) -> MiniScene.Window {
            let held = CGPoint(x: point.x - hold(loose).x, y: point.y - hold(loose).y), snapped = Motion.ramp(time, drop, drop + 0.3)
            var frame = time < grab ? loose : loose.offsetBy(dx: held.x, dy: held.y)
            if time >= drop { frame = Motion.mix(loose.offsetBy(dx: end.x - hold(loose).x, dy: end.y - hold(loose).y), target, snapped) }
            return .init(kind: kind, frame: frame, depth: depth, lifted: Motion.pulse(time, grab, drop, over: 0.18))
        }
        // The one that was dragged last is in front.
        var windows = [window(.calendar, calendar, one.grab, one.drop, at: atFirst, first, depth: time < two.grab ? 4 : 2),
                       window(.mail, mail, two.grab, two.drop, at: atBoth, both, depth: 3)]
        if back > 0 {
            for index in windows.indices { windows[index].opacity = 1 - back }
            windows += [.init(kind: .calendar, frame: calendar, depth: 6, opacity: back, isNext: true), .init(kind: .mail, frame: mail, depth: 5, opacity: back, isNext: true)]
        }

        var scene = MiniScene(windows: windows, pointer: point)
        scene.highlights = [.init(title: "Left Zone", frame: first, amount: Motion.pulse(time, one.over, one.drop)),
                            .init(title: "Right Zone", frame: last, amount: Motion.pulse(time, two.over, two.command + 0.2)),
                            .init(title: "2 Zones", frame: both, amount: Motion.pulse(time, two.command + 0.2, two.drop))]
        scene.pressed = max(Motion.pulse(time, one.grab - 0.1, one.drop, over: 0.08), Motion.pulse(time, two.grab - 0.1, two.drop, over: 0.08))
        let shift = time > one.shift && time < one.drop + 0.2 || time > two.shift && time < two.drop + 0.2
        let command = time > two.command && time < two.drop + 0.2
        (scene.caption, scene.captionShown) = caption(at: time, [
            (0, .init(keys: [.init(symbol: "⇧", held: shift)], text: "Hold Shift while you drag a window")),
            (5.95, .init(keys: [.init(symbol: "⇧", held: shift), .init(symbol: "⌘", held: command)], text: "Add Command to cover several zones")),
        ], length: length)
        return scene
    }
}

/// Which of the captions shows at `time`, and how far it has faded in. Each stays until the next one starts.
private func caption(at time: Double, _ captions: [(start: Double, caption: MiniScene.Caption)], length: Double) -> (MiniScene.Caption?, Double) {
    guard let index = captions.lastIndex(where: { time >= $0.start }) else { return (nil, 0) }
    let end = index + 1 < captions.count ? captions[index + 1].start : length
    return (captions[index].caption, min(MiniMotion.ramp(time, captions[index].start, captions[index].start + 0.2), 1 - MiniMotion.ramp(time, end - 0.18, end)))
}
