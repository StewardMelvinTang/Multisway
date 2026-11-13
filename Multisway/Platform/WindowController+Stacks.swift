import AppKit
@preconcurrency import ApplicationServices
import os

// Stack lookup, pill snapshots, cycling and confirmed focus of the exact window.
extension WindowController {
    func stackZone(for focused: Window?, displays: [WindowDisplay]) -> (ZoneID, WindowID?)? {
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

    func stackSnapshot(in zone: ZoneID, focusedID: WindowID?, layout: DisplayLayouts,
                               displays: [WindowDisplay]) -> StackSnapshot? {
        let members = stacks.members(in: zone)
        guard members.count >= 2, let display = displays.first(where: { $0.id == zone.display }),
              let region = layout.layout(for: display.id).region(zone, in: display.usableBounds)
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

    /// The stack the stack picker should show: the focused window's, or the last one used.
    func pickerSnapshot(pid: pid_t?, menuToken: UUID?, layout: DisplayLayouts, displays: [WindowDisplay],
                        completion: @escaping @MainActor @Sendable (StackSnapshot?) -> Void) {
        queue.async {
            var snapshot: StackSnapshot?
            if self.displaysAreReady, self.permissionAvailable() {
                let focused: Window?
                if let menuToken {
                    focused = self.menuTarget?.token == menuToken ? self.menuTarget?.window : nil
                } else {
                    focused = self.focusedWindow(pid: pid)
                }
                if let (zone, focusedID) = self.stackZone(for: focused, displays: displays) {
                    snapshot = self.stackSnapshot(in: zone, focusedID: focusedID, layout: layout, displays: displays)
                }
            }
            let result = snapshot
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Tells VoiceOver users which window is now in front, e.g. "Notes, 2 of 3".
    func announceSwitch(to window: Window, id: WindowID, in zone: ZoneID) {
        let members = stacks.members(in: zone)
        guard members.count >= 2, let index = members.firstIndex(where: { $0.id == id }) else { return }
        let title = attribute(window.element, kAXTitleAttribute, as: String.self) ?? ""
        let app = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? ""
        let text = "\(title.isEmpty ? app : title), \(index + 1) of \(members.count)"
        DispatchQueue.main.async {
            guard NSWorkspace.shared.isVoiceOverEnabled else { return }
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    func cycle(_ focused: Window?, direction: StackDirection,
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

    func focus(_ window: Window, id: WindowID, in zone: ZoneID, generation: Int,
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
            announceSwitch(to: window, id: id, in: zone)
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
}
