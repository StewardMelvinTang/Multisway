import CoreGraphics
import Foundation

struct WindowID: Hashable, Sendable {
    let value = UUID()
}

enum StackDirection: Sendable {
    case next
    case previous
}

struct WindowStacks {
    struct Member {
        let id: WindowID
        let frame: CGRect
        let restoreSize: CGSize
    }

    private enum Cursor {
        case window(WindowID)
        case gap(Int)
    }

    private struct Stack {
        var members: [Member] = []
        var cursor: Cursor = .gap(0)
    }

    private var zones: [ZoneID: Stack] = [:]
    private var lastUsedZone: ZoneID?

    func zone(of id: WindowID) -> ZoneID? {
        zones.first { $0.value.members.contains { $0.id == id } }?.key
    }

    func members(in zone: ZoneID) -> [Member] {
        zones[zone]?.members ?? []
    }

    func member(_ id: WindowID) -> Member? {
        guard let zone = zone(of: id) else { return nil }
        return members(in: zone).first { $0.id == id }
    }

    func selectedWindow(in zone: ZoneID) -> WindowID? {
        guard let stack = zones[zone], case .window(let id) = stack.cursor else { return nil }
        return id
    }

    mutating func place(_ id: WindowID, in zone: ZoneID, frame: CGRect, restoreSize: CGSize? = nil) {
        let size = member(id)?.restoreSize ?? restoreSize ?? frame.size
        if let previous = self.zone(of: id), previous != zone {
            remove(id)
        }
        var stack = zones[zone, default: Stack()]
        let member = Member(id: id, frame: frame, restoreSize: size)
        if let index = stack.members.firstIndex(where: { $0.id == id }) {
            stack.members[index] = member
        } else {
            stack.members.append(member)
        }
        stack.cursor = .window(id)
        zones[zone] = stack
        lastUsedZone = zone
    }

    mutating func remove(_ id: WindowID) {
        guard let zone = zone(of: id), var stack = zones[zone],
              let index = stack.members.firstIndex(where: { $0.id == id }) else { return }
        stack.members.remove(at: index)
        switch stack.cursor {
        case .window(id):
            stack.cursor = .gap(index)
        case .gap(let gap) where index < gap:
            stack.cursor = .gap(gap - 1)
        default:
            break
        }
        zones[zone] = stack.members.isEmpty ? nil : stack
    }

    mutating func reconcile(_ id: WindowID, observedFrame: CGRect) {
        guard let zone = zone(of: id),
              let member = members(in: zone).first(where: { $0.id == id }) else { return }
        if !observedFrame.matchesWindowFrame(member.frame) {
            remove(id)
        }
    }

    func cycleZone(focused: WindowID?, display: UInt32?) -> ZoneID? {
        if let focused, let zone = zone(of: focused) { return zone }
        guard let lastUsedZone, display == nil || lastUsedZone.display == display else { return nil }
        return lastUsedZone
    }

    func switcherZones(focused: WindowID?, display: UInt32?) -> [ZoneID] {
        let preferred = [focused.flatMap(zone(of:)), lastUsedZone].compactMap { $0 }
        let ordered = zones.keys.sorted { lhs, rhs in
            if lhs.display != rhs.display { return lhs.display < rhs.display }
            return lhs.side.rawValue < rhs.side.rawValue
        }
        var seen: Set<ZoneID> = []
        return (preferred + ordered).filter { zone in
            (display == nil || zone.display == display)
                && (zones[zone]?.members.count ?? 0) >= 2 && seen.insert(zone).inserted
        }
    }

    func candidate(in zone: ZoneID, from focused: WindowID?, direction: StackDirection,
                   skipping unavailable: Set<WindowID>) -> WindowID? {
        guard let stack = zones[zone], !stack.members.isEmpty else { return nil }
        let ids = stack.members.map(\.id)
        let start: Int
        if let focused, let index = ids.firstIndex(of: focused) {
            start = index
        } else {
            switch stack.cursor {
            case .window(let selected):
                guard let index = ids.firstIndex(of: selected) else { return nil }
                start = index
            case .gap(let index):
                start = direction == .next ? index - 1 : index
            }
        }
        let step = direction == .next ? 1 : -1
        for offset in 1...ids.count {
            let index = (start + step * offset + ids.count) % ids.count
            if !unavailable.contains(ids[index]) {
                return ids[index]
            }
        }
        return nil
    }

    mutating func select(_ id: WindowID, in zone: ZoneID) {
        guard self.zone(of: id) == zone else { return }
        zones[zone]?.cursor = .window(id)
        lastUsedZone = zone
    }

    mutating func updateFrame(of id: WindowID, in zone: ZoneID, to frame: CGRect) {
        guard let index = zones[zone]?.members.firstIndex(where: { $0.id == id }) else { return }
        guard let member = zones[zone]?.members[index] else { return }
        zones[zone]?.members[index] = Member(id: id, frame: frame, restoreSize: member.restoreSize)
    }
}
