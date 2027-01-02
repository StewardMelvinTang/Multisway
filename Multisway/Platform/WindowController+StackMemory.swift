import AppKit
@preconcurrency import ApplicationServices
import os

// Stacks across a relaunch of Multisway: which windows were in which zone, in which order, and which
// was selected. Saved a moment after stacks change and when Multisway quits; rebuilt once at launch,
// before auto-join, by matching the open windows (`StackMemory.match`).
//
// Windows of apps that aren't open yet stay pending for `pendingLifetime`, and are looked for again
// when such an app launches or activates. Nothing polls. Apps that were quit are not reopened.
extension WindowController {
    /// How long saved windows that weren't found at launch are still looked for.
    static let pendingLifetime: TimeInterval = 180

    // MARK: Saving

    /// Called from `notifyStackChanged`: saves the stacks once things have been quiet for a moment.
    func scheduleStackSave() {
        guard stackMemoryReady, saveStackData != nil, !stackSaveScheduled else { return }
        stackSaveScheduled = true
        queue.asyncAfter(deadline: .now() + 1.5) {
            self.stackSaveScheduled = false
            // It asks every stacked window. While one is resized the apps are busy, and the drag would wait for each of them.
            if ProcessInfo.processInfo.systemUptime - self.lastLinkedResize < 0.5 || self.pointerResize != nil {
                self.scheduleStackSave()
                return
            }
            self.saveStacks()
        }
    }

    /// Saves at once (when Multisway quits). Waits for the window queue, so call it only at the end.
    func saveStacksNow() {
        queue.sync { self.saveStacks() }
    }

    /// No stack is saved from now on.
    func stopSavingStacks() {
        queue.sync { self.saveStackData = nil }
    }

    private func saveStacks() {
        guard stackMemoryReady, let save = saveStackData, permissionAvailable() else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now > pendingSavedUntil { pendingSaved.removeAll() }
        var saved = SavedStacks(stacks: currentSavedStacks())
        // Windows still waiting for their app are kept, so a save shortly after launch doesn't forget them.
        saved.stacks += pendingSaved
        guard let data = try? JSONEncoder().encode(saved) else { return }
        save(data)
    }

    private func currentSavedStacks() -> [SavedStack] {
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap { info -> (pid: pid_t, frame: CGRect, number: UInt32)? in
                guard let window = Self.serverWindow(info), window.layer == 0,
                      let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return nil }
                return (window.pid, window.frame, number)
            }
        var result: [SavedStack] = []
        var candidates: [[UInt32]] = []
        var slots: [(stack: Int, window: Int)] = []
        for zone in stacks.occupiedZones {
            let members = stacks.members(in: zone)
            let selected = stacks.selectedWindow(in: zone)
            var saved: [SavedStackWindow] = []
            var selectedIndex: Int?
            for member in members {
                guard let window = self.windows[member.id] else { continue }
                _ = AXUIElementSetMessagingTimeout(window.element, 0.05)
                let frame = appWork.has(key(window)) ? member.frame : readFrame(of: window, timeout: 0.05) ?? member.frame
                candidates.append(onScreen.filter { $0.pid == window.pid && $0.frame.matchesWindowFrame(frame) }.map(\.number))
                slots.append((result.count, saved.count))
                if member.id == selected { selectedIndex = saved.count }
                saved.append(SavedStackWindow(
                    bundleID: NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier,
                    pid: window.pid,
                    windowNumber: nil,
                    title: attribute(window.element, kAXTitleAttribute, as: String.self),
                    frame: member.frame,
                    restoreSize: member.restoreSize))
            }
            guard !saved.isEmpty else { continue }
            result.append(SavedStack(display: zone.display, keys: zone.keys, windows: saved, selected: selectedIndex))
        }
        // A number only for a member it can't belong to anyone else: stacked windows share a frame, and a
        // hidden one (a native tab, a window behind another) would take the visible one's.
        let numbers = StackMemory.uniqueNumbers(candidates)
        for (slot, number) in zip(slots, numbers) where result.indices.contains(slot.stack) {
            result[slot.stack].windows[slot.window].windowNumber = number
        }
        let shared = zip(candidates, numbers).filter { $0.0.count == 1 && $0.1 == nil }.count
        if shared > 0 {
            log.notice("Saving stacks: \(shared, privacy: .public) window(s) shared a window number with another member; saved without it")
        }
        return result
    }

    // MARK: Restoring

    /// Once, at launch: rebuilds the saved stacks from the windows that are open. Saving starts after
    /// this, so an empty start never overwrites what was saved.
    func restoreSavedStacks(_ saved: SavedStacks?, layout: DisplayLayouts, displays: [WindowDisplay]) {
        queue.async {
            defer { self.stackMemoryReady = true }
            if !self.stackMemoryReady, self.settledDisplays.isEmpty { self.settledDisplays = displays }
            guard !self.stackMemoryReady, var saved, !saved.stacks.isEmpty, RestoreStacksPreference.enabled else { return }
            let usable = Dictionary(displays.map { ($0.id, $0.usableBounds) }, uniquingKeysWith: { first, _ in first })
            let (repaired, repair) = StackMemory.repair(saved, usable: usable)
            if repair != StackMemory.Repair() {
                self.log.notice("Restoring stacks: \(repair.ambiguousNumbers, privacy: .public) saved window(s) shared a window number (cleared), \(repair.clampedFrames, privacy: .public) frame(s) reached past the usable area (clamped)")
            }
            saved = repaired
            // A whole-screen stack comes back only while Stack maximized windows is on.
            self.pendingSaved = saved.stacks.filter { $0.zone?.isScreen != true || self.stacksMaximized }
            self.pendingSavedUntil = ProcessInfo.processInfo.systemUptime + Self.pendingLifetime
            if self.settledLayouts == nil {
                self.settledLayouts = layout
                self.settledDisplays = displays
            }
            self.restorePending(pids: nil, layout: layout, displays: displays)
        }
    }

    /// Looks for saved windows that weren't found yet, in the apps with these processes (an app that
    /// launched or became active), or in every app when nil.
    func restorePendingStacks(pids: [pid_t], layout: DisplayLayouts, displays: [WindowDisplay], after delay: Int = 0) {
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            self.restorePending(pids: pids, layout: layout, displays: displays)
        }
    }

    private func restorePending(pids: [pid_t]?, layout: DisplayLayouts, displays: [WindowDisplay]) {
        guard !pendingSaved.isEmpty else { return }
        guard ProcessInfo.processInfo.systemUptime < pendingSavedUntil else {
            pendingSaved.removeAll()
            return
        }
        guard displaysAreReady, permissionAvailable(), dragTarget == nil, nativeDrag == nil,
              edgeResize == nil, pointerResize == nil else { return }

        // Only apps that have saved windows (by bundle, or the same process for an app without one),
        // and only those not left alone.
        let wanted = Set(pendingSaved.flatMap { $0.windows.compactMap(\.bundleID) })
        let wantedPIDs = Set(pendingSaved.flatMap { $0.windows.map(\.pid) })
        let own = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && app.processIdentifier != own
                && (pids?.contains(app.processIdentifier) ?? true)
                && (app.bundleIdentifier.map(wanted.contains) == true || wantedPIDs.contains(app.processIdentifier))
                && !AppExceptions.excludes(pid: app.processIdentifier, .snapping)
        }
        guard !apps.isEmpty else { return }

        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []).compactMap { info -> (pid: pid_t, frame: CGRect, number: UInt32)? in
                guard let window = Self.serverWindow(info), window.layer == 0,
                      let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return nil }
                return (window.pid, window.frame, number)
            }
        var candidates: [(window: Window, open: OpenWindow)] = []
        let deadline = DispatchTime.now() + .milliseconds(pids == nil ? 700 : 250)
        for app in apps {
            guard DispatchTime.now() < deadline else { break }
            let pid = app.processIdentifier
            let element = application(pid)
            _ = AXUIElementSetMessagingTimeout(element, 0.1)
            guard let elements = attribute(element, kAXWindowsAttribute, as: [AXUIElement].self) else { continue }
            for element in elements.prefix(24) {
                guard DispatchTime.now() < deadline else { break }
                guard let window = standardWindow(element, pid: pid), let frame = readFrame(of: window) else { continue }
                let numbers = onScreen.filter { $0.pid == pid && $0.frame.matchesWindowFrame(frame) }
                candidates.append((window, OpenWindow(bundleID: app.bundleIdentifier, pid: pid,
                                                      windowNumber: numbers.count == 1 ? numbers[0].number : nil,
                                                      title: attribute(window.element, kAXTitleAttribute, as: String.self),
                                                      frame: frame)))
            }
        }
        guard !candidates.isEmpty else { return }

        // Match every pending window at once, so two stacks never claim the same open window.
        var flat: [(stack: Int, index: Int)] = []
        for (s, stack) in pendingSaved.enumerated() {
            for index in stack.windows.indices { flat.append((s, index)) }
        }
        let matches = StackMemory.match(flat.map { pendingSaved[$0.stack].windows[$0.index] },
                                        to: candidates.map(\.open))
        guard !matches.isEmpty else { return }

        var restored: Set<Int> = []   // indexes into `flat`
        var changed = false
        var depths: [ZoneID: Int] = [:]   // how far in front each stack was, before any window moved
        for (s, stack) in pendingSaved.enumerated() {
            guard let zone = stack.zone, let display = displays.first(where: { $0.id == zone.display }),
                  let region = layout.layout(for: display.id).region(zone, in: display.usableBounds),
                  !region.frame.isEmpty else { continue }
            let found = flat.indices.filter { flat[$0].stack == s && matches[$0] != nil }
            guard !found.isEmpty else { continue }
            let others = stacks.members(in: zone).filter { member in
                !found.contains { windows[member.id]?.matches(candidates[matches[$0]!].window) == true }
            }.count
            let target = StackFrames.windowFrame(zone: region.frame, style: stackStyle, members: others + found.count)
            var order: [WindowID] = []
            var selected: WindowID?
            for f in found {
                guard displaysAreCurrent else { return }
                let savedWindow = stack.windows[flat[f].index]
                let (window, open) = candidates[matches[f]!]
                let id = self.id(for: window) ?? WindowID()
                // A window that is already where Multisway puts windows in this zone stays put (filling it,
                // below its tab bar, or at its corner at the app's own size); anything else is moved in
                // once, and left out if it can't be.
                // Placed in another zone now (it moved to another stack after the save, or it shares its
                // frame with a window there, as a native tab does): left where it is.
                let others = layout.layout(for: display.id).geometry(in: display.usableBounds).zones
                    .map(\.frame).filter { $0 != region.frame && !$0.intersects(region.frame.insetBy(dx: 2, dy: 2)) }
                if StackMemory.belongsElsewhere(open.frame, savedZone: region.frame, others: others) {
                    log.notice("Restoring stacks: a window of pid \(window.pid, privacy: .public) saved in \(zone.keys.joined(separator: "+"), privacy: .public) is in another zone now; left there")
                    restored.insert(f)
                    continue
                }
                var frame = open.frame, isSlow = false
                if !StackFrames.isPlaced(open.frame, zone: region.frame) {
                    // Placed once. An app that sizes in steps lands at the zone's corner at its own size, and one that is slow
                    // (many are, right after login) gets there later.
                    if let placed = place(window, from: open.frame, at: target) ?? readFrame(of: window),
                       StackFrames.isPlaced(placed, zone: region.frame) {
                        frame = placed
                    } else {
                        guard displaysAreCurrent, canMove(window) else { continue }
                        isSlow = true
                    }
                }
                if windows[id] == nil {
                    windows[id] = window
                    observe(window)
                }
                stacks.place(id, in: zone, frame: frame, restoreSize: savedWindow.restoreSize)
                pendingRecovery.remove(id)
                if isSlow {
                    follow(id, to: target, room: target, from: open.frame.size, in: zone, zoneFrame: region.frame, on: display, minimumOnly: true)
                }
                order.append(id)
                if let depth = onScreen.firstIndex(where: { $0.pid == open.pid && $0.frame.matchesWindowFrame(open.frame) }) {
                    depths[zone] = min(depth, depths[zone] ?? depth)
                }
                if stack.selected == flat[f].index { selected = id }
                restored.insert(f)
            }
            guard !order.isEmpty else { continue }
            stacks.arrange(zone, order: order, selected: selected ?? order.last)
            changed = true
            log.info("Restored \(order.count, privacy: .public) window(s) into \(zone.keys.joined(separator: "+"), privacy: .public)")
        }

        // Keep only what is still missing.
        var remaining = pendingSaved
        for (s, _) in remaining.enumerated() {
            let gone = Set(flat.indices.filter { flat[$0].stack == s && restored.contains($0) }.map { flat[$0].index })
            let kept = remaining[s].windows.indices.filter { !gone.contains($0) }
            remaining[s].selected = remaining[s].selected.flatMap { kept.firstIndex(of: $0) }
            remaining[s].windows = kept.map { remaining[s].windows[$0] }
        }
        pendingSaved = remaining.filter { !$0.windows.isEmpty }
        if pids == nil {
            // They were built one after the other just now. The one used last is the one that was in front.
            for (zone, _) in depths.sorted(by: { $0.value > $1.value }) {
                if let selected = stacks.selectedWindow(in: zone) { stacks.select(selected, in: zone) }
            }
        }
        if changed { notifyStackChanged() }
    }
}
