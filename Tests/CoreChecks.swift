import CoreGraphics
import Foundation

@main
struct CoreChecks {
    static func main() {
        checkLayouts()
        checkStacks()
        checkDrag()
        print("Multisway geometry, stack and drag checks passed.")
    }

    static func checkLayouts() {
        let usable = CGRect(x: -137, y: 44, width: 1001, height: 743)
        for (layout, leftWidth) in [(WindowLayout.halves, 500.0), (.wideRight, 400.0)] {
            let left = layout.frame(for: .left, in: usable)
            let right = layout.frame(for: .right, in: usable)
            precondition(left == CGRect(x: -137, y: 44, width: leftWidth, height: 743))
            precondition(right == CGRect(x: left.maxX, y: 44, width: 1001 - leftWidth, height: 743))
            precondition(left.union(right) == usable)
            precondition(left.maxX == right.minX)
        }
    }

    static func checkStacks() {
        let left = ZoneID(display: 1, side: .left)
        let right = ZoneID(display: 1, side: .right)
        let frame = CGRect(x: 0, y: 24, width: 400, height: 650)
        let pdf = WindowID()
        let safari1 = WindowID()
        let notes = WindowID()
        let safari2 = WindowID()
        var stacks = WindowStacks()

        func candidate(_ from: WindowID?, _ direction: StackDirection,
                       skipping: Set<WindowID> = []) -> WindowID? {
            stacks.candidate(in: right, from: from, direction: direction, skipping: skipping)
        }

        stacks.place(pdf, in: left, frame: frame)
        let restoreSize = CGSize(width: 360, height: 480)
        stacks.place(safari1, in: right, frame: frame, restoreSize: restoreSize)
        stacks.place(notes, in: right, frame: frame)
        stacks.place(safari2, in: right, frame: frame)
        precondition(candidate(safari2, .next) == safari1)
        precondition(candidate(safari2, .previous) == notes)
        precondition(candidate(safari1, .next, skipping: [notes]) == safari2)
        precondition(candidate(safari1, .next, skipping: [safari1, safari2, notes]) == nil)
        precondition(stacks.cycleZone(focused: pdf, display: 1) == left)
        precondition(stacks.cycleZone(focused: nil, display: 1) == right)
        precondition(stacks.cycleZone(focused: nil, display: 2) == nil)
        precondition(stacks.switcherZones(focused: pdf, display: 1) == [right])
        precondition(stacks.switcherZones(focused: pdf, display: 2).isEmpty)

        stacks.place(notes, in: right, frame: frame)
        precondition(stacks.members(in: right).map(\.id) == [safari1, notes, safari2])
        stacks.remove(notes)
        precondition(candidate(nil, .next) == safari2)
        precondition(candidate(nil, .previous) == safari1)
        precondition(candidate(safari1, .next) == safari2)
        precondition(candidate(safari1, .previous) == safari2)

        stacks.reconcile(safari2, observedFrame: frame.offsetBy(dx: 1, dy: 0))
        precondition(stacks.zone(of: safari2) == right)
        stacks.reconcile(safari2, observedFrame: frame.offsetBy(dx: 60, dy: 0))
        precondition(stacks.zone(of: safari2) == nil)
        precondition(candidate(nil, .next) == safari1)

        let wider = frame.insetBy(dx: -20, dy: 0)
        stacks.updateFrame(of: safari1, in: right, to: wider)
        stacks.reconcile(safari1, observedFrame: wider)
        precondition(stacks.zone(of: safari1) == right)
        precondition(stacks.members(in: left).map(\.id) == [pdf])
        precondition(stacks.members(in: left).first?.frame == frame)

        stacks.place(safari1, in: left, frame: frame)
        precondition(stacks.members(in: right).isEmpty)
        precondition(stacks.members(in: left).map(\.id) == [pdf, safari1])
        precondition(stacks.selectedWindow(in: left) == safari1)
        precondition(stacks.member(safari1)?.restoreSize == restoreSize)
        precondition(stacks.switcherZones(focused: safari1, display: 1) == [left])
    }

    static func checkDrag() {
        var modifier = DragSnapModifier(shifting: false)
        precondition(!modifier.shifting && !modifier.wasEngaged)
        modifier.update(shifting: true)
        precondition(modifier.shifting && modifier.wasEngaged)
        modifier.update(shifting: false)
        precondition(!modifier.shifting && modifier.wasEngaged)

        let usable = CGRect(x: -600, y: 39, width: 1200, height: 800)
        let layout = WindowLayout.halves
        precondition(layout.side(at: CGPoint(x: -1, y: 70), in: usable) == .left)
        precondition(layout.side(at: CGPoint(x: 0, y: 70), in: usable) == .right)
        precondition(layout.side(at: CGPoint(x: 50, y: 20), in: usable) == nil)

        let start = CGPoint(x: -150, y: 64)
        let frame = CGRect(x: -300, y: 39, width: 400, height: 700)
        let drag = TitleBarDrag(start: start, frame: frame)
        precondition(drag.startsInTitleBar)
        precondition(!TitleBarDrag(start: CGPoint(x: -150, y: 100), frame: frame).startsInTitleBar)
        precondition(!drag.hasMoved(window: frame, pointer: CGPoint(x: 150, y: 150)))
        precondition(!drag.hasMoved(window: frame.insetBy(dx: 10, dy: 10), pointer: CGPoint(x: 150, y: 150)))
        precondition(drag.hasMoved(window: frame.offsetBy(dx: 300, dy: 86), pointer: CGPoint(x: 150, y: 150)))
        let restored = drag.restoredFrame(size: CGSize(width: 600, height: 500),
                                          at: CGPoint(x: 150, y: 150), in: usable)
        precondition(restored == CGRect(x: -75, y: 125, width: 600, height: 500))
    }
}
