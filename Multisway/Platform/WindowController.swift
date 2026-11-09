import AppKit
@preconcurrency import ApplicationServices
import os
import OSLog

extension WindowDisplay {
    @MainActor
    static func appKitFrame(_ frame: CGRect) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
    }

    @MainActor
    static var connected: [Self] {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return [] }
        func accessibilityFrame(_ frame: CGRect) -> CGRect {
            CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
        return screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            let displayID = number.uint32Value
            let id = CGDisplayCreateUUIDFromDisplayID(displayID).map {
                CFUUIDCreateString(nil, $0.takeRetainedValue()) as String
            } ?? "display-\(displayID)"
            return Self(id: id, bounds: accessibilityFrame(screen.frame),
                        usableBounds: accessibilityFrame(screen.visibleFrame))
        }
    }
}

struct StackChoice: Identifiable, Equatable, Sendable {
    let id: WindowID
    let title: String
    let appName: String
    let pid: pid_t
}

struct StackSnapshot: Equatable, Sendable {
    let zone: ZoneID
    let frame: CGRect
    let title: String
    let dockEdges: Set<ZoneSide>
    let choices: [StackChoice]
    let memberIDs: Set<WindowID>
    let snapRevision: UUID?
    let selected: WindowID?
}

enum WindowCommand: Sendable {
    case snapSlot(Int)
    case cycle(StackDirection)
    case layout
    case showStack
}

// The serial queue owns the AX handles, menu snapshot and stack state. AX observer sources
// run on the main run loop, and their callbacks hand work back to the queue.
final class WindowController: @unchecked Sendable {
    private struct Window {
        let pid: pid_t
        let element: AXUIElement

        func matches(_ other: Self) -> Bool {
            pid == other.pid && CFEqual(element, other.element)
        }
    }

    private struct DragTarget {
        let token: UUID
        let revision: Int
        let window: Window
        let gesture: TitleBarDrag
        let member: WindowStacks.Member?
        let windowNumber: CGWindowID?
        let motionRevision: Int
    }

    private struct NativeDragTarget {
        let token: UUID
        let revision: Int
        let motionRevision: Int
        let number: CGWindowID
        let pid: pid_t
        let gesture: TitleBarDrag
    }

    enum NativeDrag {
        case titleBar, sharedEdge
    }

    private struct EdgeResize {
        let token: UUID
        let revision: Int
        let id: WindowID
        let zone: ZoneID
        let edge: WindowLayout.SharedEdge
        let original: CGRect
        let number: CGWindowID
        let layoutID: String
        var lastAttempt: CGRect?
        var hasResized = false
    }

    private enum FrameRead {
        case frame(CGRect)
        case closed
        case parked
        case unavailable
    }

    private let log = Logger(subsystem: "com.multisway.app", category: "WindowControl")
    private let queue = DispatchQueue(label: "com.multisway.windows", qos: .userInitiated)
    private let dockQueue = DispatchQueue(label: "com.multisway.dock-badges", qos: .utility)
    private var stacks = WindowStacks()
    private var windows: [WindowID: Window] = [:]
    private var observers: [pid_t: AXObserver] = [:]
    private var dirtyWindows: Set<WindowID> = []
    private var reconcileScheduled = false
    private var lastLinkedResize = -Double.infinity
    private var menuTarget: (token: UUID, window: Window?)?
    private var dragTarget: DragTarget?
    private var nativeDrag: NativeDragTarget?
    private var edgeResize: EdgeResize?
    private var focusGeneration = 0
    private struct DisplayState {
        var revision = 0
        var inputRevision = 0
        var ready = true
    }

    private let displayState = OSAllocatedUnfairLock(initialState: DisplayState())
    private var commandDisplayRevision = 0
    private var settledDisplays: [WindowDisplay] = []
    private var settledLayouts: DisplayLayouts?
    private var recoveryGeneration = 0
    private var sessionSettlingUntil = 0.0
    private var pendingRecovery: Set<WindowID> = []
    private let status: @MainActor @Sendable (String?) -> Void

    private let linkedLayoutChanged: @MainActor @Sendable (DisplayLayouts, DisplayLayouts, String, WindowLayout) -> Void
    private let seamsChanged: @MainActor @Sendable ([ZoneResizeSeam]) -> Void
    private let stackChanged: @MainActor @Sendable () -> Void
    private let displayChanged: @MainActor @Sendable () -> Void

    init(stackChanged: @escaping @MainActor @Sendable () -> Void = {},
         displayChanged: @escaping @MainActor @Sendable () -> Void = {},
         status: @escaping @MainActor @Sendable (String?) -> Void,
         seamsChanged: @escaping @MainActor @Sendable ([ZoneResizeSeam]) -> Void = { _ in },
         linkedLayoutChanged: @escaping @MainActor @Sendable (DisplayLayouts, DisplayLayouts, String, WindowLayout) -> Void = { _, _, _, _ in }) {
        self.linkedLayoutChanged = linkedLayoutChanged
        self.seamsChanged = seamsChanged
        self.stackChanged = stackChanged
        self.displayChanged = displayChanged
        self.status = status
    }

    private func notifyStackChanged() {
        let seams = resizeSeams()
        DispatchQueue.main.async {
            self.seamsChanged(seams)
            self.stackChanged()
        }
    }

    private func resizeSeams() -> [ZoneResizeSeam] {
        guard displaysAreReady, let settledLayouts else { return [] }
        return settledDisplays.flatMap { display -> [ZoneResizeSeam] in
            let layout = settledLayouts.layout(for: display.id)
            let occupied = Set(layout.geometry(in: display.usableBounds).zones.compactMap { zone -> String? in
                let key = ZoneID(display: display.id, key: zone.id)
                return stacks.members(in: key).contains {
                    !$0.isResized && !pendingRecovery.contains($0.id) && $0.frame.matchesWindowFrame(zone.frame)
                } ? zone.id : nil
            })
            return layout.resizeSeams(on: display, occupied: occupied)
        }
    }

    func confirmResizeSeam(_ seam: ZoneResizeSeam, first: CGWindowID, second: CGWindowID,
                           completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            func matches(_ number: CGWindowID, zone: WindowLayout.Zone) -> Bool {
                guard let info = self.windowServerInfo(number), info.frame.matchesWindowFrame(zone.frame) else { return false }
                let key = ZoneID(display: seam.display, key: zone.id)
                return self.stacks.members(in: key).contains {
                    !$0.isResized && !self.pendingRecovery.contains($0.id)
                        && self.windows[$0.id]?.pid == info.pid && $0.frame.matchesWindowFrame(info.frame)
                }
            }
            let valid = self.displaysAreReady && self.permissionAvailable()
                && matches(first, zone: seam.first) && matches(second, zone: seam.second)
            DispatchQueue.main.async { completion(valid) }
        }
    }

    func activeStack(pid: pid_t?, layout: DisplayLayouts, displays: [WindowDisplay],
                     completion: @escaping @MainActor @Sendable (StackSnapshot?) -> Void) {
        queue.async {
            var snapshot: StackSnapshot?
            if self.displaysAreReady, let pid, self.windows.values.contains(where: { $0.pid == pid }),
               self.permissionAvailable(), let focused = self.focusedWindow(pid: pid),
               let id = self.id(for: focused), let zone = self.stacks.zone(of: id) {
                snapshot = self.stackSnapshot(in: zone, focusedID: id, layout: layout, displays: displays)
                if snapshot?.choices.contains(where: { $0.id == id }) != true { snapshot = nil }
            }
            let result = snapshot
            DispatchQueue.main.async { completion(result) }
        }
    }

    func visibleStacks(layout: DisplayLayouts, displays: [WindowDisplay],
                       completion: @escaping @MainActor @Sendable ([StackSnapshot]) -> Void) {
        queue.async {
            let snapshots = self.displaysAreReady && self.permissionAvailable()
                ? self.stacks.occupiedZones.compactMap {
                    self.stackSnapshot(in: $0, focusedID: nil, layout: layout, displays: displays)
                } : []
            DispatchQueue.main.async { completion(snapshots) }
        }
    }

    func readDockBadges(for pids: Set<pid_t>,
                        completion: @escaping @MainActor @Sendable (Set<pid_t>) -> Void) {
        dockQueue.async {
            let result = self.dockBadges(for: pids)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func dockBadges(for pids: Set<pid_t>) -> Set<pid_t> {
        guard permissionAvailable(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return [] }
        var apps: [URL: Set<pid_t>] = [:]
        for pid in pids {
            if let url = NSRunningApplication(processIdentifier: pid)?.bundleURL {
                apps[url.standardizedFileURL, default: []].insert(pid)
            }
        }
        guard !apps.isEmpty else { return [] }
        let app = application(dock.processIdentifier)
        _ = AXUIElementSetMessagingTimeout(app, 0.045)
        let deadline = DispatchTime.now() + .milliseconds(90)
        guard let children = attribute(app, kAXChildrenAttribute, as: [AXUIElement].self),
              let list = children.first(where: { child in
                  guard DispatchTime.now() < deadline else { return false }
                  _ = AXUIElementSetMessagingTimeout(child, 0.045)
                  return attribute(child, kAXRoleAttribute, as: String.self) == kAXListRole
              }),
              DispatchTime.now() < deadline,
              let items = attribute(list, kAXChildrenAttribute, as: [AXUIElement].self) else { return [] }

        var result: Set<pid_t> = []
        for item in items {
            guard DispatchTime.now() < deadline, !apps.isEmpty else { break }
            // The Dock exposes a status label when an app badges its tile. Match by
            // bundle URL so unrelated apps with the same title never share a dot.
            _ = AXUIElementSetMessagingTimeout(item, 0.045)
            var values: CFArray?
            let keys = [kAXSubroleAttribute, kAXURLAttribute, "AXStatusLabel"]
            guard AXUIElementCopyMultipleAttributeValues(item, keys as CFArray, [], &values) == .success,
                  let values = values as? [Any], values.count == keys.count,
                  values[0] as? String == kAXApplicationDockItemSubrole as String,
                  let url = values[1] as? URL, let matching = apps.removeValue(forKey: url.standardizedFileURL),
                  let badge = (values[2] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !badge.isEmpty, Int(badge) != 0 else { continue }
            result.formUnion(matching)
        }
        return result
    }

    func captureMenuTarget(_ token: UUID, pid: pid_t?) {
        queue.async {
            self.menuTarget = (token, self.permissionAvailable() ? self.focusedWindow(pid: pid) : nil)
        }
    }

    func perform(_ command: WindowCommand, pid: pid_t?, menuToken: UUID?,
                 layout: DisplayLayouts, displays: [WindowDisplay],
                 showStack: (@MainActor @Sendable (StackSnapshot) -> Void)? = nil) {
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        let started = DispatchTime.now()
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            self.report(nil)
            guard self.displaysAreCurrent, self.displaysAreReady else { return }
            guard self.permissionAvailable() else {
                self.report("Enable Accessibility in Settings to control windows.")
                return
            }

            // Authorization may arrive after the initial display recovery ran.
            // Seed geometry before the first snap even if no reflow was possible at launch.
            if self.settledLayouts == nil || self.windows.isEmpty {
                self.settledDisplays = displays
                self.settledLayouts = layout
            }

            if case .layout = command {
                self.recoveryGeneration += 1
                self.reflow(layout, displays: displays, all: true)
                self.retryRecovery(layout, displays: displays, revision: revision)
                return
            }

            let focused: Window?
            if let menuToken {
                focused = self.menuTarget?.token == menuToken ? self.menuTarget?.window : nil
                self.menuTarget = nil
            } else {
                focused = self.focusedWindow(pid: pid)
            }

            switch command {
            case .snapSlot(let index):
                self.snap(focused, toSlot: index, layout: layout, displays: displays, motionRevision: motionRevision)
            case .cycle(let direction):
                self.cycle(focused, direction: direction, displays: displays, origin: pid, started: started)
            case .showStack:
                guard let showStack,
                      let snapshot = self.stackSnapshot(focused, layout: layout, displays: displays) else {
                    self.log.info("Stack switcher requested, but no zone has two available members")
                    self.report("Snap two windows into the same zone first. Stacks reset when Multisway quits.")
                    return
                }
                self.log.info("Stack switcher found \(snapshot.choices.count) available members")
                DispatchQueue.main.async { showStack(snapshot) }
            case .layout:
                break
            }
        }
    }

    func selectStackWindow(_ id: WindowID, in zone: ZoneID, origin: pid_t?) {
        let revision = displayState.withLock {
            $0.inputRevision += 1
            return $0.revision
        }
        queue.async {
            self.focusGeneration += 1
            self.commandDisplayRevision = revision
            guard self.displaysAreCurrent, self.displaysAreReady else { return }
            guard self.permissionAvailable() else {
                self.report("Enable Accessibility in Settings to control windows.")
                return
            }
            guard self.stacks.zone(of: id) == zone, self.reconcile(id) != nil,
                  let window = self.windows[id],
                  self.attribute(window.element, kAXMinimizedAttribute, as: Bool.self) != true else {
                self.report("That window is no longer available in this stack.")
                return
            }
            self.focus(window, id: id, in: zone, generation: self.focusGeneration, origin: origin, attempt: 0)
        }
    }

    func beginDrag(_ token: UUID, at point: CGPoint, windowNumber: CGWindowID? = nil,
                   completion: @escaping @MainActor @Sendable (NativeDrag?) -> Void = { _ in }) {
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        // Take the starting frame before the target app moves it. This reads
        // Window Server metadata only. Accessibility stays on the worker.
        let hit = windowServerHit(at: point, hint: windowNumber)
        queue.async {
            var accepted: NativeDrag?
            defer {
                let result = accepted
                DispatchQueue.main.async { completion(result) }
            }
            if let previous = self.dragTarget { self.clearDrag(previous.token) }
            if let previous = self.nativeDrag { self.clearDrag(previous.token) }
            guard self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
                  self.permissionAvailable(),
                  let (number, pid, frame) = hit
            else { return }
            if let display = self.settledDisplays.first(where: { $0.usableBounds.contains(point) }),
               let layout = self.settledLayouts?.layout(for: display.id),
               let edge = layout.sharedEdge(at: point, of: frame, in: display.usableBounds),
               self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
               self.permissionAvailable() {
                if let id = self.edgeWindow(pid: pid, frame: frame),
                   let member = self.stacks.member(id),
                   !member.isResized, !self.pendingRecovery.contains(id), member.frame.matchesWindowFrame(frame),
                   let zone = self.stacks.zone(of: id), zone.display == display.id {
                    self.edgeResize = EdgeResize(token: token, revision: revision, id: id, zone: zone,
                                                 edge: edge, original: member.frame, number: number, layoutID: layout.id)
                    accepted = .sharedEdge
                    return
                }
            }
            guard frame.contains(point) else { return }
            accepted = .titleBar
            self.focusGeneration += 1
            // AppKit can track a drag inside the target's event loop. Observe Quartz
            // here and resolve the exact AX window after that tracking loop ends.
            self.nativeDrag = NativeDragTarget(token: token, revision: revision, motionRevision: motionRevision,
                                               number: number, pid: pid,
                                               gesture: TitleBarDrag(start: point, frame: frame))
        }
    }

    func trackEdgeResize(_ token: UUID, finished: Bool = false, cancelled: Bool = false,
                         completion: @escaping @MainActor @Sendable () -> Void = {}) {
        let work = {
            defer { DispatchQueue.main.async { completion() } }
            self.applyEdgeResize(token, finished: finished, cancelled: cancelled)
        }
        if finished {
            // The app may still be committing its native frame when mouse-up reaches us.
            queue.asyncAfter(deadline: .now() + .milliseconds(70), execute: DispatchWorkItem(block: work))
        } else {
            queue.async(execute: DispatchWorkItem(block: work))
        }
    }

    private func applyEdgeResize(_ token: UUID, finished: Bool, cancelled: Bool) {
        guard var drag = edgeResize, drag.token == token else { return }
        defer {
            if finished {
                edgeResize = nil
                _ = reconcile(drag.id)
                notifyStackChanged()
            }
        }
        commandDisplayRevision = drag.revision
        guard displaysAreCurrent, displaysAreReady, permissionAvailable(),
              let window = windows[drag.id], let layout = settledLayouts,
              layout.layout(for: drag.zone.display).id == drag.layoutID,
              let member = stacks.member(drag.id) else { return }
        let observed = windowServerFrame(drag.number, pid: window.pid)
        if !cancelled, let observed, let fraction = drag.edge.fraction(afterResizeFrom: drag.original, to: observed) {
            if !observed.matchesWindowFrame(drag.original) { drag.hasResized = true }
            if !observed.matchesWindowFrame(member.frame), finished || drag.lastAttempt != observed {
                drag.lastAttempt = observed
                if let (proposed, changed) = layout.resizing(display: drag.zone.display,
                                                             divider: drag.edge.divider.id, fraction: fraction),
                   applyLinkedResize(from: layout, to: proposed, displays: settledDisplays,
                                     revision: drag.revision, nativeSource: drag.id) {
                    let display = drag.zone.display
                    DispatchQueue.main.async { self.linkedLayoutChanged(layout, proposed, display, changed) }
                }
            }
            edgeResize = drag
        }
        if finished, drag.hasResized, displaysAreCurrent,
           let expected = stacks.member(drag.id)?.frame, case .frame(let actual) = frame(of: window),
           !actual.matchesWindowFrame(expected), place(window, from: actual, at: expected) == nil {
            pendingRecovery.insert(member.id)
            retryRecovery(settledLayouts ?? layout, displays: settledDisplays, revision: drag.revision)
        }
    }

    func beginPointerMove(_ token: UUID, at point: CGPoint, windowNumber: CGWindowID?,
                          completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        let deadline = DispatchTime.now() + .milliseconds(165)
        let (revision, motionRevision) = displayState.withLock {
            $0.inputRevision += 1
            return ($0.revision, $0.inputRevision)
        }
        queue.async {
            var accepted = false
            defer {
                let result = accepted
                DispatchQueue.main.async { completion(result) }
            }
            guard DispatchTime.now() < deadline, self.displaysAreReady,
                  self.displayState.withLock({ $0.revision == revision }), self.permissionAvailable(),
                  let (number, pid, frame) = self.windowServerHit(at: point, hint: windowNumber), frame.contains(point),
                  let (window, original) = self.windowForDrag(server: (pid, frame), deadline: deadline),
                  DispatchTime.now() < deadline else { return }
            var movable = DarwinBoolean(false)
            guard AXUIElementIsAttributeSettable(window.element, kAXPositionAttribute as CFString, &movable) == .success,
                  movable.boolValue, DispatchTime.now() < deadline else { return }
            if let previous = self.dragTarget { self.clearDrag(previous.token) }
            if let previous = self.nativeDrag { self.clearDrag(previous.token) }
            guard DispatchTime.now() < deadline,
                  self.displayState.withLock({ $0.revision == revision && $0.ready }) else { return }
            self.focusGeneration += 1
            _ = AXUIElementSetMessagingTimeout(window.element, 0.075)
            let member = self.id(for: window).flatMap(self.stacks.member)
            self.dragTarget = DragTarget(token: token, revision: revision, window: window,
                                         gesture: TitleBarDrag(start: point, frame: original),
                                         member: member, windowNumber: number, motionRevision: motionRevision)
            accepted = true
        }
    }

    func movePointerWindow(_ token: UUID, to point: CGPoint,
                           completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            let moved = self.currentDrag(token).map {
                self.setPosition($0.gesture.movedOrigin(at: point), of: $0.window)
            } ?? false
            DispatchQueue.main.async { completion(moved) }
        }
    }

    func finishPointerMove(_ token: UUID, at point: CGPoint, display: WindowDisplay,
                           layout: DisplayLayouts, snapping: Bool) {
        queue.async {
            guard let drag = self.currentDrag(token) else { self.clearDrag(token); return }
            self.commandDisplayRevision = drag.revision
            if snapping, layout.layout(for: display.id).zone(at: point, in: display.usableBounds) != nil,
               let frame = self.dragFrame(drag) {
                self.applyDrop(drag, from: frame, at: point, display: display, layout: layout, snapping: true)
                return
            }
            let origin = drag.gesture.movedOrigin(at: point)
            _ = self.setPosition(origin, of: drag.window)
            guard self.displaysAreCurrent,
                  let frame = self.settledFrame(of: drag.window, interactive: true, matching: {
                      abs($0.minX - origin.x) <= 2 && abs($0.minY - origin.y) <= 2
                  }) else {
                self.clearDrag(token)
                return
            }
            guard !frame.matchesWindowFrame(drag.gesture.frame) else { self.clearDrag(token); return }
            if !snapping, drag.member == nil, !display.hasReachableTitleBar(frame) {
                let reachable = display.reachableFrame(size: frame.size, near: frame.origin)
                _ = self.place(drag.window, from: frame, at: reachable)
            }
            self.applyDrop(drag, from: frame, at: point, display: display, layout: layout, snapping: snapping)
        }
    }

    func cancelPointerMove(_ token: UUID) {
        queue.async {
            defer { self.clearDrag(token) }
            guard let drag = self.currentDrag(token) else { return }
            self.commandDisplayRevision = drag.revision
            if case .frame(let frame) = self.frame(of: drag.window) {
                _ = self.place(drag.window, from: frame, at: drag.gesture.frame)
            }
        }
    }

    func confirmDrag(_ token: UUID, at point: CGPoint,
                     completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            let moved: Bool
            if let drag = self.nativeDrag, drag.token == token,
               drag.revision == self.displayState.withLock({ $0.revision }),
               let frame = self.windowServerFrame(drag.number, pid: drag.pid) {
                moved = drag.gesture.hasMoved(window: frame, pointer: point)
            } else {
                moved = false
            }
            DispatchQueue.main.async { completion(moved) }
        }
    }

    func finishDrag(_ token: UUID, at point: CGPoint, display: WindowDisplay,
                    layout: DisplayLayouts, snapping: Bool, movementConfirmed: Bool = false) {
        queue.async {
            let generation = self.focusGeneration
            // The session tap sees mouse-up before the target app. Give the
            // native drag one frame to commit before writing our snap frame.
            self.queue.asyncAfter(deadline: .now() + .milliseconds(16)) {
                self.finishNativeDrop(token, at: point, display: display, layout: layout, snapping: snapping,
                                      movementConfirmed: movementConfirmed, generation: generation, retries: 3)
            }
        }
    }

    private func finishNativeDrop(_ token: UUID, at point: CGPoint, display: WindowDisplay,
                                  layout: DisplayLayouts, snapping: Bool, movementConfirmed: Bool,
                                  generation: Int, retries: Int) {
        guard generation == focusGeneration, let native = nativeDrag, native.token == token,
              native.revision == displayState.withLock({ $0.revision }), permissionAvailable()
        else { clearDrag(token); return }
        if let serverFrame = windowServerFrame(native.number, pid: native.pid),
           movementConfirmed || native.gesture.hasMoved(window: serverFrame, pointer: point),
           let (window, actual) = windowForDrag(server: (native.pid, serverFrame)) {
            let member = id(for: window).flatMap(stacks.member)
            nativeDrag = nil
            let drag = DragTarget(token: token, revision: native.revision, window: window,
                                  gesture: native.gesture, member: member, windowNumber: native.number,
                                  motionRevision: native.motionRevision)
            dragTarget = drag
            applyDrop(drag, from: actual, at: point, display: display, layout: layout, snapping: snapping)
        } else if retries > 0 {
            // Quartz and Accessibility may publish the final bounds on different frames.
            queue.asyncAfter(deadline: .now() + .milliseconds(22)) {
                self.finishNativeDrop(token, at: point, display: display, layout: layout, snapping: snapping,
                                      movementConfirmed: movementConfirmed, generation: generation, retries: retries - 1)
            }
        } else {
            clearDrag(token)
        }
    }

    private func applyDrop(_ drag: DragTarget, from frame: CGRect, at point: CGPoint,
                           display: WindowDisplay, layout: DisplayLayouts, snapping: Bool) {
        defer { clearDrag(drag.token) }
        commandDisplayRevision = drag.revision
        focusGeneration += 1
        report(nil)
        let selected = layout.layout(for: display.id)
        if snapping, let target = selected.zone(at: point, in: display.usableBounds) {
            snap(drag.window, from: frame, to: target.id, layout: selected, display: display,
                 restoreSize: drag.gesture.frame.size, motionRevision: drag.motionRevision, interactive: true)
        } else if let member = drag.member, display.bounds.contains(point) {
            let restored = drag.gesture.restoredFrame(size: member.restoreSize, at: point, in: display.usableBounds)
            _ = place(drag.window, from: frame, at: restored)
            remove(member.id)
        }
    }

    func cancelDrag(_ token: UUID) {
        queue.async {
            if self.edgeResize?.token == token {
                self.applyEdgeResize(token, finished: true, cancelled: true)
            }
            self.clearDrag(token)
        }
    }

    private func currentDrag(_ token: UUID) -> DragTarget? {
        guard let dragTarget, dragTarget.token == token,
              dragTarget.revision == displayState.withLock({ $0.revision }), permissionAvailable() else { return nil }
        return dragTarget
    }

    private func dragFrame(_ drag: DragTarget) -> CGRect? {
        readFrame(of: drag.window, timeout: 0.045)
            ?? drag.windowNumber.flatMap { windowServerFrame($0, pid: drag.window.pid) }
    }

    private func windowServerHit(at point: CGPoint, hint: CGWindowID?) -> (CGWindowID, pid_t, CGRect)? {
        // Quartz mouse events do not always have a window number at a session tap.
        // Ask for the on-screen window at the original click, in front-to-back order.
        if let hint, let info = windowServerInfo(hint), info.frame.insetBy(dx: -4, dy: -4).contains(point) {
            guard info.layer == 0, info.pid != ProcessInfo.processInfo.processIdentifier else { return nil }
            return (hint, info.pid, info.frame)
        }
        guard let descriptions = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                             kCGNullWindowID) as? [[String: Any]] else { return nil }
        for info in descriptions {
            guard let window = Self.serverWindow(info), window.layer == 0,
                  window.frame.contains(point),
                  (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue != 0,
                  let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { continue }
            guard window.pid != ProcessInfo.processInfo.processIdentifier else { return nil }
            return (number, window.pid, window.frame)
        }
        return nil
    }

    private static func serverWindow(_ info: [String: Any]) -> (pid: pid_t, frame: CGRect, layer: Int)? {
        guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
              let bounds = info[kCGWindowBounds as String] as? [String: Any],
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
        return (pid, frame, layer)
    }

    private func windowServerInfo(_ number: CGWindowID) -> (pid: pid_t, frame: CGRect, layer: Int)? {
        // Quartz expects the window ID as a raw CFArray entry.
        var rawID = UnsafeRawPointer(bitPattern: UInt(number))
        let ids = CFArrayCreate(nil, &rawID, 1, nil)
        guard let descriptions = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]],
              let info = descriptions.first else { return nil }
        return Self.serverWindow(info)
    }

    private func windowServerFrame(_ number: CGWindowID, pid: pid_t? = nil) -> CGRect? {
        guard let info = windowServerInfo(number), pid == nil || pid == info.pid else { return nil }
        return info.frame
    }

    private func edgeWindow(pid: pid_t, frame: CGRect) -> WindowID? {
        guard windows.contains(where: { id, window in
            window.pid == pid && stacks.member(id)?.frame.matchesWindowFrame(frame) == true
        }) else { return nil }
        // Resolve only the app identified by Quartz. The system-wide AX point
        // lookup can assert when invoked on the window worker.
        return windowForDrag(server: (pid, frame), deadline: .now() + .milliseconds(85))
            .flatMap { id(for: $0.0) }
    }

    private func clearDrag(_ token: UUID) {
        if let native = nativeDrag, native.token == token {
            nativeDrag = nil
            for id in windows.keys.filter({ nativeDragMatches(native, id: $0) }) { _ = reconcile(id) }
        }
        guard let drag = dragTarget, drag.token == token else { return }
        dragTarget = nil
        if let id = id(for: drag.window) { _ = reconcile(id) }
    }

    private func nativeDragMatches(_ drag: NativeDragTarget, id: WindowID) -> Bool {
        windows[id]?.pid == drag.pid && stacks.member(id)?.frame.matchesWindowFrame(drag.gesture.frame, tolerance: 6) == true
    }

    private static let displayCallback: CGDisplayReconfigurationCallBack = { _, flags, context in
        guard let context else { return }
        let controller = Unmanaged<WindowController>.fromOpaque(context).takeUnretainedValue()
        if flags.contains(.beginConfigurationFlag) {
            // Stop destructive AX reconciliation before macOS starts relocating windows.
            _ = controller.beginDisplayTransition()
        } else {
            DispatchQueue.main.async { controller.displayChanged() }
        }
    }

    func startDisplayObservation() {
        _ = CGDisplayRegisterReconfigurationCallback(Self.displayCallback, Unmanaged.passUnretained(self).toOpaque())
    }

    func stopDisplayObservation() {
        _ = CGDisplayRemoveReconfigurationCallback(Self.displayCallback, Unmanaged.passUnretained(self).toOpaque())
    }

    func beginDisplayTransition() -> Int {
        displayState.withLock {
            $0.revision += 1
            $0.ready = false
            return $0.revision
        }
    }

    func recoverDisplays(_ displays: [WindowDisplay], layout: DisplayLayouts, revision: Int,
                         resumedSession: Bool = false) {
        queue.async {
            guard !displays.isEmpty, self.displayState.withLock({ $0.revision == revision }) else { return }
            self.commandDisplayRevision = revision
            self.focusGeneration += 1
            self.recoveryGeneration += 1
            if resumedSession { self.sessionSettlingUntil = ProcessInfo.processInfo.systemUptime + 1.3 }
            if self.permissionAvailable() {
                self.reflow(layout, displays: displays)
            } else if self.windows.isEmpty {
                self.settledDisplays = displays
                self.settledLayouts = layout
            } else {
                self.pendingRecovery.formUnion(self.windows.keys)
            }
            let settled = self.displayState.withLock {
                guard $0.revision == revision else { return false }
                $0.ready = true
                return true
            }
            if settled {
                self.notifyStackChanged()
                self.retryRecovery(layout, displays: displays, revision: revision)
            }
        }
    }

    func recoverSpace(_ displays: [WindowDisplay], layout: DisplayLayouts) {
        let revision = displayState.withLock { $0.revision }
        queue.async {
            guard self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }) else { return }
            self.sessionSettlingUntil = max(self.sessionSettlingUntil, ProcessInfo.processInfo.systemUptime + 0.65)
            let generation = self.recoveryGeneration
            self.queue.asyncAfter(deadline: .now() + .milliseconds(730)) {
                guard self.recoveryGeneration == generation, self.displaysAreReady,
                      self.displayState.withLock({ $0.revision == revision }), self.permissionAvailable() else { return }
                self.commandDisplayRevision = revision
                self.reflow(self.settledLayouts ?? layout, displays: displays, pendingOnly: true)
                self.notifyStackChanged()
            }
        }
    }

    func retryRecovery(for pid: pid_t, layout: DisplayLayouts, displays: [WindowDisplay]) {
        let revision = displayState.withLock { $0.revision }
        queue.async {
            guard self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
                  self.pendingRecovery.contains(where: { self.windows[$0]?.pid == pid }),
                  self.permissionAvailable() else { return }
            self.commandDisplayRevision = revision
            if self.settledDisplays == displays {
                self.reflow(self.settledLayouts ?? layout, displays: displays, pendingOnly: true, pid: pid)
            } else {
                self.reflow(layout, displays: displays)
            }
        }
    }

    private func retryRecovery(_ layout: DisplayLayouts, displays: [WindowDisplay], revision: Int,
                               delay: Int = 450, retries: Int = 1) {
        guard !pendingRecovery.isEmpty else { return }
        let generation = recoveryGeneration
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            guard self.recoveryGeneration == generation, self.displaysAreReady, self.displayState.withLock({ $0.revision == revision }),
                  self.permissionAvailable() else { return }
            self.commandDisplayRevision = revision
            self.reflow(self.settledLayouts ?? layout, displays: displays, pendingOnly: self.settledDisplays == displays)
            if retries > 0, ProcessInfo.processInfo.systemUptime < self.sessionSettlingUntil {
                self.retryRecovery(layout, displays: displays, revision: revision, delay: 1000, retries: retries - 1)
            }
        }
    }

    private var displaysAreReady: Bool {
        displayState.withLock { $0.ready }
    }

    private var displaysAreCurrent: Bool {
        displayState.withLock { $0.revision == commandDisplayRevision }
    }

    func appTerminated(_ pid: pid_t) {
        queue.async {
            for id in self.windows.keys.filter({ self.windows[$0]?.pid == pid }) {
                self.remove(id)
            }
        }
    }

    private func report(_ message: String?) {
        DispatchQueue.main.async { self.status(message) }
    }

    private func permissionAvailable() -> Bool {
        AXIsProcessTrusted()
    }

    private func focusedWindow(pid: pid_t?) -> Window? {
        guard let pid, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        let app = application(pid)
        guard let element = attribute(app, kAXFocusedWindowAttribute, as: AXUIElement.self) else { return nil }
        return standardWindow(element, pid: pid)
    }

    private func standardWindow(_ element: AXUIElement, pid: pid_t) -> Window? {
        guard pid != ProcessInfo.processInfo.processIdentifier,
              attribute(element, kAXRoleAttribute, as: String.self) == kAXWindowRole,
              attribute(element, kAXSubroleAttribute, as: String.self) == kAXStandardWindowSubrole,
              attribute(element, "AXFullScreen", as: Bool.self) != true,
              attribute(element, kAXMinimizedAttribute, as: Bool.self) != true else { return nil }
        return Window(pid: pid, element: element)
    }

    private func readFrame(of window: Window, timeout: Float = 0.075) -> CGRect? {
        guard case .frame(let frame) = frame(of: window, timeout: timeout) else { return nil }
        return frame
    }

    private func windowForDrag(server: (pid: pid_t, frame: CGRect),
                               deadline: DispatchTime = .now() + .milliseconds(150)) -> (Window, CGRect)? {
        let app = application(server.pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.045)
        func match(_ element: AXUIElement) -> (Window, CGRect)? {
            let candidate = Window(pid: server.pid, element: element)
            guard let frame = readFrame(of: candidate, timeout: 0.045),
                  frame.matchesWindowFrame(server.frame, tolerance: 6), DispatchTime.now() < deadline,
                  let window = standardWindow(element, pid: server.pid) else { return nil }
            return (window, frame)
        }
        // Native window attributes avoid descending into a browser's renderer AX tree.
        if let focused = attribute(app, kAXFocusedWindowAttribute, as: AXUIElement.self),
           let candidate = match(focused) { return candidate }
        if DispatchTime.now() < deadline,
           let elements = attribute(app, kAXWindowsAttribute, as: [AXUIElement].self) {
            var found: (Window, CGRect)?
            for element in elements {
                guard DispatchTime.now() < deadline else { return nil }
                guard let candidate = match(element) else { continue }
                if found != nil {
                    found = nil
                    break
                }
                found = candidate
            }
            if let found { return found }
        }
        return nil
    }

    private func display(for frame: CGRect, in displays: [WindowDisplay]) -> WindowDisplay? {
        var best: WindowDisplay?
        var largestArea: CGFloat = 0
        for display in displays {
            let overlap = display.bounds.intersection(frame)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > largestArea {
                best = display
                largestArea = area
            }
        }
        return best
    }

    private func id(for window: Window) -> WindowID? {
        windows.first { $0.value.matches(window) }?.key
    }

    private func snap(_ focused: Window?, toSlot slot: Int, layout: DisplayLayouts,
                      displays: [WindowDisplay], motionRevision: Int) {
        guard let focused, case .frame(let original) = frame(of: focused),
              let display = display(for: original, in: displays) else {
            report("Focus a standard window on the desktop before snapping.")
            return
        }
        let selected = layout.layout(for: display.id)
        let zones = selected.zones
        guard zones.indices.contains(slot) else {
            report("That zone isn’t in this display’s layout.")
            return
        }
        snap(focused, from: original, to: zones[slot].id, layout: selected, display: display,
             restoreSize: original.size, motionRevision: motionRevision)
    }

    private func snap(_ focused: Window, from original: CGRect, to key: String, layout: WindowLayout,
                      display: WindowDisplay, restoreSize: CGSize, motionRevision: Int?, interactive: Bool = false) {
        let zone = ZoneID(display: display.id, key: key)
        guard let target = layout.frame(for: key, in: display.usableBounds), !target.isEmpty else { return }
        let existingID = id(for: focused)
        let slide = display.hasReachableTitleBar(original) ? motionRevision : nil
        let placedFrame = place(focused, from: original, at: target, motionRevision: slide,
                                interactive: interactive)
        guard displaysAreCurrent else { return }
        guard let actual = placedFrame else {
            if let existingID { _ = reconcile(existingID) }
            report("The window couldn’t fit in the selected zone.")
            return
        }

        let id = existingID ?? WindowID()
        if existingID == nil {
            windows[id] = focused
            observe(focused)
        }
        stacks.place(id, in: zone, frame: actual, restoreSize: restoreSize)
        pendingRecovery.remove(id)
        notifyStackChanged()
    }

    func resizeZones(from previous: DisplayLayouts, to layout: DisplayLayouts, displays: [WindowDisplay],
                     completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        let revision = displayState.withLock { $0.revision }
        queue.async {
            let accepted = self.applyLinkedResize(from: previous, to: layout, displays: displays, revision: revision)
            DispatchQueue.main.async { completion(accepted) }
        }
    }

    private func applyLinkedResize(from previous: DisplayLayouts, to layout: DisplayLayouts,
                                   displays: [WindowDisplay], revision: Int, nativeSource: WindowID? = nil) -> Bool {
        commandDisplayRevision = revision
        guard displaysAreCurrent, displaysAreReady, permissionAvailable() else { return false }
        if settledLayouts != previous || settledDisplays != displays {
            reflow(previous, displays: displays)
        }
        guard displaysAreCurrent else { return false }
        focusGeneration += 1
        defer { lastLinkedResize = ProcessInfo.processInfo.systemUptime }
        typealias Change = (zone: ZoneID, id: WindowID, window: Window, original: CGRect, target: CGRect)
        var shrinking: [Change] = []
        var growing: [Change] = []
        var deferred: Set<WindowID> = []
        var nativeFrame: (zone: ZoneID, id: WindowID, frame: CGRect)?
        for display in displays {
            let old = previous.layout(for: display.id)
            let new = layout.layout(for: display.id)
            guard old != new else { continue }
            let oldFrames = Dictionary(uniqueKeysWithValues: old.geometry(in: display.usableBounds).zones.map { ($0.id, $0.frame) })
            for region in new.geometry(in: display.usableBounds).zones where oldFrames[region.id] != region.frame {
                let zone = ZoneID(display: display.id, key: region.id)
                for member in stacks.members(in: zone) {
                    guard displaysAreCurrent else { return false }
                    guard let window = windows[member.id] else { continue }
                    if member.id == nativeSource {
                        nativeFrame = (zone, member.id, region.frame)
                        continue
                    }
                    if member.isResized || pendingRecovery.contains(member.id) {
                        deferred.insert(member.id)
                        continue
                    }
                    let original: CGRect
                    switch frame(of: window, timeout: 0.065, checkingParked: true) {
                    case .frame(let frame): original = frame
                    case .parked:
                        deferred.insert(member.id)
                        continue
                    case .closed, .unavailable:
                        report("A window is unavailable. Try resizing again when it responds.")
                        return false
                    }
                    if !original.matchesWindowFrame(member.frame) {
                        _ = reconcile(member.id)
                        if stacks.member(member.id)?.isResized == true { deferred.insert(member.id) }
                        continue
                    }
                    let change: Change = (zone, member.id, window, original, region.frame)
                    if change.target.width < original.width || change.target.height < original.height {
                        shrinking.append(change)
                    } else {
                        growing.append(change)
                    }
                }
            }
        }

        // Submit each group together, then verify its frames on shared deadlines.
        // A minimum-size rejection on the shrinking side leaves its neighbors in place.
        var attempted: [Change] = []
        var placed: [(zone: ZoneID, id: WindowID, frame: CGRect)] = []
        for group in [shrinking, growing] where !group.isEmpty {
            for change in group {
                guard displaysAreCurrent, AXIsProcessTrusted() else { return false }
                attempted.append(change)
                _ = submitInteractiveFrame(change.target, of: change.window, from: change.original,
                                           canMove: true, canResize: true)
            }
            var waiting = group
            for wait: TimeInterval in [0, 0.008, 0.014, 0.020] {
                if wait > 0 { Thread.sleep(forTimeInterval: wait) }
                guard displaysAreCurrent else { return false }
                waiting = waiting.filter { change in
                    guard let measured = readFrame(of: change.window, timeout: 0.065),
                          measured.matchesWindowFrame(change.target) else { return true }
                    placed.append((change.zone, change.id, measured))
                    return false
                }
                if waiting.isEmpty { break }
            }
            guard waiting.isEmpty else {
                for change in attempted.reversed() {
                    guard displaysAreCurrent else { return false }
                    if let observed = readFrame(of: change.window, timeout: 0.065),
                       place(change.window, from: observed, at: change.original, interactive: true, knownMovable: true) != nil { continue }
                    pendingRecovery.insert(change.id)
                }
                retryRecovery(previous, displays: displays, revision: revision)
                report("A window couldn’t fit. The divider stayed at its last accepted position.")
                return false
            }
        }
        if let nativeFrame { placed.append(nativeFrame) }
        // A display notification may arrive on another thread. Publish the accepted layout
        // and its member frames together before display recovery can observe this sample.
        guard displayState.withLock({ [placed, deferred] state in
            guard state.revision == revision && state.ready else { return false }
            for result in placed {
                stacks.updateFrame(of: result.id, in: result.zone, to: result.frame)
                pendingRecovery.remove(result.id)
            }
            pendingRecovery.formUnion(deferred)
            settledLayouts = layout
            return true
        }) else { return false }
        report(nil)
        notifyStackChanged()
        return true
    }

    private func reflow(_ layout: DisplayLayouts, displays: [WindowDisplay], all: Bool = false,
                        pendingOnly: Bool = false, pid: pid_t? = nil) {
        guard let primary = displays.first, displaysAreCurrent else { return }
        var constrained = false
        var changed = false
        if !pendingOnly {
            for source in stacks.occupiedZones {
                let display = displays.first { $0.id == source.display } ?? primary
                let key = layout.layout(for: display.id).destination(
                    for: source.key, from: settledLayouts?.layout(for: source.display)
                )
                let fallback = ZoneID(display: display.id, key: key)
                if source != fallback {
                    pendingRecovery.formUnion(stacks.members(in: source).map(\.id))
                    stacks.moveStack(from: source, to: fallback, preferIncomingSelection: source.display != display.id)
                    changed = true
                }
            }
        }

        let placements = stacks.occupiedZones.flatMap { zone in
            stacks.members(in: zone).map { (zone, $0) }
        }
        for (source, member) in placements {
            guard displaysAreCurrent else { return }
            guard let window = windows[member.id], pid == nil || window.pid == pid,
                  dragTarget?.window.matches(window) != true,
                  nativeDrag.map({ nativeDragMatches($0, id: member.id) }) != true,
                  !pendingOnly || pendingRecovery.contains(member.id),
                  let destination = displays.first(where: { $0.id == source.display }) else { continue }

            let previous = settledDisplays.first { $0.id == source.display }
            let selected = layout.layout(for: source.display)
            let layoutChanged = settledLayouts?.layout(for: source.display) != selected
            let geometryChanged = previous != destination
            let reading = frame(of: window, checkingParked: true)
            guard displaysAreCurrent else { return }
            let observed: CGRect
            switch reading {
            case .frame(let frame): observed = frame
            case .closed:
                if pendingOnly, ProcessInfo.processInfo.systemUptime >= sessionSettlingUntil,
                   let openWindows = attribute(application(window.pid), kAXWindowsAttribute, as: [AXUIElement].self),
                   !openWindows.contains(where: { CFEqual($0, window.element) }) {
                    remove(member.id)
                } else {
                    pendingRecovery.insert(member.id)
                }
                continue
            case .parked, .unavailable:
                pendingRecovery.insert(member.id)
                continue
            }
            if member.isResized {
                stacks.reconcile(member.id, observedFrame: observed)
                if stacks.member(member.id) == nil { remove(member.id) }
                if stacks.member(member.id)?.isResized != false {
                    if geometryChanged || layoutChanged, stacks.member(member.id) != nil { pendingRecovery.insert(member.id) }
                    continue
                }
                changed = true
            }
            guard all || geometryChanged || layoutChanged || pendingRecovery.contains(member.id)
                    || !observed.matchesWindowFrame(member.frame) else { continue }
            guard let target = selected.frame(for: source.key, in: destination.usableBounds), !target.isEmpty else { continue }
            let placed = place(window, from: observed, at: target)
            guard displaysAreCurrent else { return }
            if let placed {
                stacks.updateFrame(of: member.id, in: source, to: placed)
                pendingRecovery.remove(member.id)
                changed = true
                continue
            }

            // An app may enforce a larger minimum than the zone. Keep its real size and
            // prioritize an accessible title bar if the system left it offscreen.
            guard case .frame(let current) = frame(of: window) else {
                pendingRecovery.insert(member.id)
                continue
            }
            let reachable = destination.reachableFrame(size: current.size, near: target.origin)
            let rescued = place(window, from: current, at: reachable)
                ?? (destination.hasReachableTitleBar(current) ? current : nil)
            guard displaysAreCurrent else { return }
            if let rescued, destination.hasReachableTitleBar(rescued) {
                stacks.updateFrame(of: member.id, in: source, to: rescued)
                pendingRecovery.remove(member.id)
                constrained = true
                changed = true
            } else {
                pendingRecovery.insert(member.id)
            }
        }
        guard displaysAreCurrent else { return }
        if !pendingOnly {
            settledDisplays = displays
            settledLayouts = layout
        }
        if changed { notifyStackChanged() }
        if constrained {
            report("Some windows kept a larger size because they couldn’t fit their zones.")
        }
    }

    private func stackZone(for focused: Window?, displays: [WindowDisplay]) -> (ZoneID, WindowID?)? {
        let focusedID = focused.flatMap(id(for:))
        if let focusedID { _ = reconcile(focusedID) }
        let displayID: String?
        if let focused, case .frame(let frame) = frame(of: focused) {
            displayID = display(for: frame, in: displays)?.id
        } else {
            displayID = nil
        }
        guard let zone = stacks.cycleZone(focused: focusedID, display: displayID),
              displays.contains(where: { $0.id == zone.display }) else { return nil }
        return (zone, focusedID.flatMap { stacks.zone(of: $0) == zone ? $0 : nil })
    }

    private func stackSnapshot(_ focused: Window?, layout: DisplayLayouts,
                               displays: [WindowDisplay]) -> StackSnapshot? {
        let focusedID = focused.flatMap(id(for:))
        let displayID: String?
        if let focused, case .frame(let frame) = frame(of: focused) {
            displayID = display(for: frame, in: displays)?.id
        } else {
            displayID = nil
        }
        for zone in stacks.switcherZones(focused: focusedID, display: displayID) {
            if let snapshot = stackSnapshot(in: zone, focusedID: focusedID, layout: layout, displays: displays) {
                return snapshot
            }
        }
        return nil
    }

    private func stackSnapshot(in zone: ZoneID, focusedID: WindowID?, layout: DisplayLayouts,
                               displays: [WindowDisplay]) -> StackSnapshot? {
        let members = stacks.members(in: zone)
        guard members.count >= 2, let display = displays.first(where: { $0.id == zone.display }),
              let region = layout.layout(for: display.id).geometry(in: display.usableBounds).zones.first(where: { $0.id == zone.key })
        else { return nil }
        let choices = members.enumerated().compactMap { index, member -> StackChoice? in
            guard reconcile(member.id) != nil, let window = windows[member.id] else { return nil }
            let title = attribute(window.element, kAXTitleAttribute, as: String.self)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let app = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? "Application"
            return StackChoice(id: member.id, title: (title?.isEmpty == false ? title : nil) ?? "Window \(index + 1)",
                               appName: app, pid: window.pid)
        }
        guard choices.count >= 2 else { return nil }
        let selected = focusedID.flatMap { id in choices.contains { $0.id == id } ? id : nil }
            ?? stacks.selectedWindow(in: zone)
        let dockEdges = Set(ZoneSide.allCases)
        return StackSnapshot(zone: zone, frame: region.frame, title: region.title, dockEdges: dockEdges,
                             choices: choices, memberIDs: Set(stacks.members(in: zone).map(\.id)),
                             snapRevision: stacks.snapRevision(in: zone), selected: selected)
    }

    private func cycle(_ focused: Window?, direction: StackDirection,
                       displays: [WindowDisplay], origin: pid_t?, started: DispatchTime) {
        guard let (zone, focusedID) = stackZone(for: focused, displays: displays) else {
            report("Snap windows into a zone before switching.")
            return
        }

        var unavailable: Set<WindowID> = []
        for member in stacks.members(in: zone) {
            guard reconcile(member.id) != nil, let window = windows[member.id],
                  attribute(window.element, kAXMinimizedAttribute, as: Bool.self) != true else {
                unavailable.insert(member.id)
                continue
            }
        }
        guard let candidate = stacks.candidate(in: zone, from: focusedID, direction: direction,
                                               skipping: unavailable),
              let window = windows[candidate] else {
            report("There’s no available window in this stack.")
            return
        }
        if candidate == focusedID && NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid {
            stacks.select(candidate, in: zone)
            return
        }
        focus(window, id: candidate, in: zone, generation: focusGeneration, origin: origin, attempt: 0,
              started: started)
    }

    private func focus(_ window: Window, id: WindowID, in zone: ZoneID, generation: Int,
                       origin: pid_t?, attempt: Int, started: DispatchTime? = nil) {
        guard generation == focusGeneration, displaysAreCurrent,
              stacks.zone(of: id) == zone else { return }
        guard permissionAvailable() else {
            report("Enable Accessibility in Settings to control windows.")
            return
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // After the first request, a different foreground app means the user moved on.
        if attempt > 0 && frontPID != window.pid && frontPID != origin { return }

        let app = application(window.pid)
        if frontPID == window.pid,
           let actual = attribute(app, kAXFocusedWindowAttribute, as: AXUIElement.self),
           CFEqual(actual, window.element) {
            stacks.select(id, in: zone)
            if let started {
                let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000
                log.info("Cycle command to confirmed focus: \(milliseconds, privacy: .public) ms")
            }
            notifyStackChanged()
            return
        }
        guard attempt < 3 else {
            report("The app didn’t focus the selected window.")
            return
        }

        if frontPID != window.pid, attempt == 0 {
            // Set the intended main window before activation to avoid briefly raising a sibling.
            _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
            _ = NSRunningApplication(processIdentifier: window.pid)?.activate(options: [])
        }
        _ = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementSetAttributeValue(window.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        queue.asyncAfter(deadline: .now() + .milliseconds(90)) {
            self.focus(window, id: id, in: zone, generation: generation, origin: origin, attempt: attempt + 1,
                       started: started)
        }
    }

    private func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.25)
        return app
    }

    private func attribute<T>(_ element: AXUIElement, _ name: String, as type: T.Type) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        // AXUIElement is a CF type and needs a type-ID check before conversion.
        if type == AXUIElement.self, let value, CFGetTypeID(value) != AXUIElementGetTypeID() { return nil }
        return value as? T
    }

    private func frame(of window: Window, timeout: Float = 0.25, checkingParked: Bool = false) -> FrameRead {
        if checkingParked, NSRunningApplication(processIdentifier: window.pid)?.isHidden == true { return .parked }
        let element = window.element
        _ = AXUIElementSetMessagingTimeout(element, timeout)
        var attributes: CFArray?
        let geometry = [kAXPositionAttribute, kAXSizeAttribute]
        let keys = checkingParked ? geometry + [kAXMinimizedAttribute, "AXFullScreen"] : geometry
        let result = AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &attributes)
        if result == .invalidUIElement { return .closed }
        guard result == .success, let values = attributes as? [AnyObject], values.count == keys.count else { return .unavailable }
        if checkingParked, values.dropFirst(2).contains(where: { ($0 as? Bool) == true }) { return .parked }
        guard CFGetTypeID(values[0]) == AXValueGetTypeID(), CFGetTypeID(values[1]) == AXValueGetTypeID()
        else { return .unavailable }
        let position = values[0]
        let size = values[1]
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return .unavailable }
        return .frame(CGRect(origin: point, size: dimensions))
    }

    private func place(_ window: Window, from original: CGRect, at target: CGRect,
                       motionRevision: Int? = nil, interactive: Bool = false,
                       knownMovable: Bool = false) -> CGRect? {
        guard displaysAreCurrent else { return nil }
        if original.matchesWindowFrame(target) { return original }
        let element = window.element
        if interactive { _ = AXUIElementSetMessagingTimeout(element, 0.065) }
        var canMove = DarwinBoolean(knownMovable)
        var canResize = DarwinBoolean(knownMovable)
        if !knownMovable {
            _ = AXUIElementIsAttributeSettable(element, kAXPositionAttribute as CFString, &canMove)
            _ = AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &canResize)
        }
        guard (original.origin == target.origin || canMove.boolValue),
              (original.size == target.size || canResize.boolValue) else { return nil }

        var current = original
        if let motionRevision, canMove.boolValue {
            current = slide(window, from: original, toward: target.origin, revision: motionRevision,
                            timeout: interactive ? 0.065 : 0.25, interactive: interactive)
        }
        let actual = setFrame(target, of: window, from: current,
                              canMove: canMove.boolValue, canResize: canResize.boolValue, interactive: interactive)
        if displaysAreCurrent, actual.matchesWindowFrame(target) { return actual }
        if displaysAreCurrent, AXIsProcessTrusted() {
            let observed = interactive ? readFrame(of: window, timeout: 0.065) ?? actual : actual
            _ = setFrame(original, of: window, from: observed,
                         canMove: canMove.boolValue, canResize: canResize.boolValue, interactive: interactive)
        }
        return nil
    }

    private func slide(_ window: Window, from original: CGRect, toward target: CGPoint,
                       revision: Int, timeout: Float, interactive: Bool) -> CGRect {
        let dx = target.x - original.minX
        let dy = target.y - original.minY
        guard hypot(dx, dy) >= 32, !MotionPreference.reduce,
              displayState.withLock({ $0.inputRevision == revision }),
              AXUIElementSetMessagingTimeout(window.element, 0.045) == .success else { return original }

        // AX controls other apps' windows. Use a small, time-bounded sequence of position
        // writes on the worker, then let normal placement verify size, position and rollback.
        let started = ProcessInfo.processInfo.systemUptime
        var moved = false
        let steps = interactive ? 3 : 5
        let interval: TimeInterval = interactive ? 0.011 : 0.015
        for step in 1...steps {
            let deadline = started + Double(step - 1) * interval
            let delay = deadline - ProcessInfo.processInfo.systemUptime
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            guard displaysAreCurrent, displayState.withLock({ $0.inputRevision == revision }) else { break }
            if ProcessInfo.processInfo.systemUptime > deadline + 0.012 { continue }
            let t = CGFloat(step) / CGFloat(steps + 1)
            let eased = t * t * (3 - 2 * t)
            let point = CGPoint(x: original.minX + dx * eased, y: original.minY + dy * eased)
            guard setPosition(point, of: window) else { break }
            moved = true
        }

        _ = AXUIElementSetMessagingTimeout(window.element, timeout)
        if moved, displaysAreCurrent, let measured = readFrame(of: window, timeout: timeout) { return measured }
        return original
    }

    private func setPosition(_ point: CGPoint, of window: Window) -> Bool {
        var origin = point
        guard let value = AXValueCreate(.cgPoint, &origin) else { return false }
        return AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, value) == .success
    }

    private func setFrame(_ target: CGRect, of window: Window, from original: CGRect,
                          canMove: Bool, canResize: Bool, interactive: Bool) -> CGRect {
        var actual = original
        // macOS can clamp a position until the window has resized. Correct any
        // remaining difference using the measured frame rather than repeating every write.
        for _ in 0..<2 {
            guard displaysAreCurrent, AXIsProcessTrusted(), !actual.matchesWindowFrame(target) else { break }
            let updated: CGRect?
            if interactive {
                updated = writeInteractiveFrame(target, of: window, from: actual, canMove: canMove, canResize: canResize)
            } else {
                updated = setPositionAndSize(target, of: window, from: actual,
                                             canMove: canMove, canResize: canResize)
            }
            guard let updated, !interactive || updated != actual else { break }
            actual = updated
        }
        return actual
    }

    private func writeInteractiveFrame(_ target: CGRect, of window: Window, from original: CGRect,
                                       canMove: Bool, canResize: Bool) -> CGRect? {
        guard submitInteractiveFrame(target, of: window, from: original, canMove: canMove, canResize: canResize)
        else { return nil }
        return settledFrame(of: window, interactive: true, matching: { $0.matchesWindowFrame(target) })
    }

    private func submitInteractiveFrame(_ target: CGRect, of window: Window, from original: CGRect,
                                        canMove: Bool, canResize: Bool) -> Bool {
        let moved = canMove && (abs(original.minX - target.minX) > 2 || abs(original.minY - target.minY) > 2)
        let resized = canResize && (abs(original.width - target.width) > 2 || abs(original.height - target.height) > 2)
        let reduced = CGSize(width: min(target.width, original.width), height: min(target.height, original.height))
        // Submit an ordered set of writes, then verify the resulting frame once.
        let shrinkFirst = moved && resized && reduced != original.size
        if shrinkFirst { _ = setSize(reduced, of: window) }
        guard displaysAreCurrent else { return false }
        if moved { _ = setPosition(target.origin, of: window) }
        guard displaysAreCurrent else { return false }
        if resized && (!shrinkFirst || reduced != target.size) { _ = setSize(target.size, of: window) }
        return true
    }

    private func setPositionAndSize(_ target: CGRect, of window: Window, from original: CGRect,
                                    canMove: Bool, canResize: Bool) -> CGRect? {
        var actual = original
        // An oversized window can be clamped before it reaches the destination.
        // Shrink only the dimensions that need it before moving across the desktop.
        let reducedSize = CGSize(width: min(target.width, original.width), height: min(target.height, original.height))
        if canResize, target.origin != original.origin, reducedSize != original.size {
            actual = resize(window, to: reducedSize, from: actual)
        }
        guard displaysAreCurrent else { return nil }
        if canMove, abs(actual.minX - target.minX) > 2 || abs(actual.minY - target.minY) > 2 {
            if setPosition(target.origin, of: window) {
                guard let moved = settledFrame(of: window, matching: {
                    abs($0.minX - target.minX) <= 2 && abs($0.minY - target.minY) <= 2
                }) else { return nil }
                actual = moved
            }
        }
        guard displaysAreCurrent else { return nil }
        if canResize, abs(actual.width - target.width) > 2 || abs(actual.height - target.height) > 2 {
            actual = resize(window, to: target.size, from: actual)
        }
        return actual
    }

    private func setSize(_ dimensions: CGSize, of window: Window) -> Bool {
        var size = dimensions
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        return AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, value) == .success
    }

    private func resize(_ window: Window, to target: CGSize, from original: CGRect) -> CGRect {
        guard setSize(target, of: window) else { return original }
        return settledFrame(of: window, matching: {
            abs($0.width - target.width) <= 2 && abs($0.height - target.height) <= 2
        }) ?? original
    }

    private func settledFrame(of window: Window, interactive: Bool = false,
                              matching expected: (CGRect) -> Bool) -> CGRect? {
        let timeout: Float = interactive ? 0.065 : 0.25
        guard var actual = readFrame(of: window, timeout: timeout) else { return nil }
        if expected(actual) { return actual }
        // An acknowledged AX write can take another display frame to become observable.
        let waits: [TimeInterval] = interactive ? [0.008, 0.014, 0.020] : [0.12]
        for wait in waits {
            Thread.sleep(forTimeInterval: wait)
            guard displaysAreCurrent, let measured = readFrame(of: window, timeout: timeout) else { return nil }
            actual = measured
            if expected(actual) { break }
        }
        return actual
    }

    private static let windowNotifications = [kAXUIElementDestroyedNotification, kAXMovedNotification,
                                              kAXResizedNotification, kAXTitleChangedNotification,
                                              kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification]

    private func observe(_ window: Window) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if observers[window.pid] == nil {
            var observer: AXObserver?
            let result = AXObserverCreate(window.pid, { _, element, notification, context in
                guard let context else { return }
                let controller = Unmanaged<WindowController>.fromOpaque(context).takeUnretainedValue()
                controller.receive(element, notification: notification as String)
            }, &observer)
            guard result == .success, let observer else { return }
            observers[window.pid] = observer
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            let app = application(window.pid)
            for notification in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXFocusedWindowChangedNotification] {
                _ = AXObserverAddNotification(observer, app, notification as CFString, context)
            }
        }

        guard let observer = observers[window.pid] else { return }
        for notification in Self.windowNotifications {
            _ = AXObserverAddNotification(observer, window.element, notification as CFString, context)
        }
    }

    private func receive(_ element: AXUIElement, notification: String) {
        queue.async(execute: DispatchWorkItem {
            if notification == kAXFocusedWindowChangedNotification {
                self.notifyStackChanged()
                return
            }
            guard let id = self.windows.first(where: { CFEqual($0.value.element, element) })?.key else { return }
            if notification == kAXUIElementDestroyedNotification {
                self.pendingRecovery.insert(id)
                if self.displaysAreReady, let layout = self.settledLayouts {
                    let revision = self.displayState.withLock { $0.revision }
                    self.retryRecovery(layout, displays: self.settledDisplays, revision: revision)
                }
            }
            if notification == kAXWindowMiniaturizedNotification { self.pendingRecovery.insert(id) }
            self.dirtyWindows.insert(id)
            if !self.reconcileScheduled {
                self.reconcileScheduled = true
                self.queue.asyncAfter(deadline: .now() + .milliseconds(120)) { self.flushDirtyWindows() }
            }
        })
    }

    private func flushDirtyWindows() {
        if ProcessInfo.processInfo.systemUptime - lastLinkedResize < 0.11 {
            queue.asyncAfter(deadline: .now() + .milliseconds(120)) { self.flushDirtyWindows() }
            return
        }
        let pending = dirtyWindows
        dirtyWindows.removeAll()
        reconcileScheduled = false
        guard permissionAvailable() else { return }
        for id in pending { _ = reconcile(id) }
        notifyStackChanged()
    }

    private func reconcile(_ id: WindowID) -> CGRect? {
        guard displaysAreReady, let window = windows[id] else { return nil }
        switch frame(of: window, checkingParked: true) {
        case .frame(let observed):
            guard displaysAreReady else { return nil }
            let wasResized = stacks.member(id)?.isResized == true
            if dragTarget?.window.matches(window) == true || edgeResize?.id == id
                || nativeDrag.map({ nativeDragMatches($0, id: id) }) == true { return wasResized ? nil : observed }
            if pendingRecovery.contains(id) {
                guard ProcessInfo.processInfo.systemUptime >= sessionSettlingUntil,
                      let member = stacks.member(id), let layout = settledLayouts,
                      let zone = stacks.zone(of: id),
                      let display = settledDisplays.first(where: { $0.id == zone.display }) else { return nil }
                let target = layout.layout(for: zone.display).frame(for: zone.key, in: display.usableBounds)
                if let target, observed.matchesWindowFrame(target) {
                    pendingRecovery.remove(id)
                    stacks.updateFrame(of: id, in: zone, to: observed)
                    notifyStackChanged()
                    return observed
                }
                if !wasResized || observed.matchesWindowFrame(member.frame) {
                    retryRecovery(for: window.pid, layout: layout, displays: settledDisplays)
                }
                return nil
            }
            if ProcessInfo.processInfo.systemUptime < sessionSettlingUntil,
               stacks.member(id)?.frame.matchesWindowFrame(observed) != true {
                pendingRecovery.insert(id)
                return nil
            }
            stacks.reconcile(id, observedFrame: observed)
            guard stacks.zone(of: id) != nil else {
                remove(id)
                return nil
            }
            let isResized = stacks.member(id)?.isResized == true
            if wasResized != isResized { notifyStackChanged() }
            return isResized ? nil : observed
        case .closed:
            if !pendingRecovery.contains(id), let layout = settledLayouts {
                pendingRecovery.insert(id)
                let revision = displayState.withLock { $0.revision }
                retryRecovery(layout, displays: settledDisplays, revision: revision)
            }
            return nil
        case .parked:
            pendingRecovery.insert(id)
            return nil
        case .unavailable:
            // An unresponsive app can still own its window. Try again on a future event or action.
            return nil
        }
    }

    private func remove(_ id: WindowID) {
        stacks.remove(id)
        dirtyWindows.remove(id)
        pendingRecovery.remove(id)
        guard let window = windows.removeValue(forKey: id) else { return }
        notifyStackChanged()
        guard let observer = observers[window.pid] else { return }
        if windows.values.contains(where: { $0.pid == window.pid }) {
            for notification in Self.windowNotifications {
                _ = AXObserverRemoveNotification(observer, window.element, notification as CFString)
            }
        } else {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            observers[window.pid] = nil
        }
    }
}
