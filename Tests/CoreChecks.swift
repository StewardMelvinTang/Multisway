import CoreGraphics
import Foundation

@main
struct CoreChecks {
    static func main() {
        checkLayouts()
        checkStacks()
        print("Multisway geometry and stack checks passed.")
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
        stacks.place(safari1, in: right, frame: frame)
        stacks.place(notes, in: right, frame: frame)
        stacks.place(safari2, in: right, frame: frame)
        precondition(candidate(safari2, .next) == safari1)
        precondition(candidate(safari2, .previous) == notes)
        precondition(candidate(safari1, .next, skipping: [notes]) == safari2)
        precondition(candidate(safari1, .next, skipping: [safari1, safari2, notes]) == nil)
        precondition(stacks.cycleZone(focused: pdf, display: 1) == left)
        precondition(stacks.cycleZone(focused: nil, display: 1) == right)
        precondition(stacks.cycleZone(focused: nil, display: 2) == nil)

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
    }
}
