import AppKit
import os
import ServiceManagement

extension DebugSnapshots {
    /// Debug builds print session events for the scripted lock and screen saver tests; Release does nothing.
    @MainActor
    static func event(_ name: String) {
        #if DEBUG
        print(String(format: "EVENT %.2f %@", ProcessInfo.processInfo.systemUptime, name)); fflush(stdout)
        #endif
    }
}

#if !DEBUG
enum DebugSnapshots {}
#endif

#if DEBUG
import SwiftUI

/// Development aid: renders Settings, the welcome screen and the layout editor to PNG files without
/// showing them, then quits. It also logs the memory footprint before and after, to check that
/// closing these windows gives their memory back.
///
///     Multisway.app/Contents/MacOS/Multisway -MultiswaySnapshotDir /tmp/multisway-snapshots
@MainActor
enum DebugSnapshots {
    static var directory: String? { UserDefaults.standard.string(forKey: "MultiswaySnapshotDir") }

    /// Development aid for behaviour that needs a real window: snaps the focused window of one app to
    /// a zone through the same code path as the menu and shortcuts, without needing keyboard input.
    ///
    ///     Multisway -MultiswayDebugSnapZone 1 -MultiswayDebugPID 1234 [-MultiswayDebugDelay 3]
    static func scheduleCommands(app: MultiswayApp) {
        let defaults = UserDefaults.standard
        // A scripted run never saves layouts or display assignments: with its own stack key (relaunch tests)
        // either, so `-MultiswayDebugLayout` can't change the layout the user's display uses.
        persistenceDisabled = defaults.bool(forKey: "MultiswayDebugNoPersist")
            || defaults.string(forKey: "MultiswayDebugStackKey") != nil
        // Apply the test layout before the launch's display recovery (and stack restore) runs.
        if let layout = defaults.string(forKey: "MultiswayDebugLayout") { app.chooseLayout(layout) }
        scheduleSweep(app: app)
        if defaults.bool(forKey: "MultiswayDebugTapProbe") {
            // Creates the trackpad watcher's tap for 5 s without a drag, so its result is logged too.
            let watcher = TouchReleaseWatcher()
            watcher.start {}
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(5))
                watcher.stop()
            }
        }
        if let script = defaults.string(forKey: "MultiswayDebugCommands"), case let target = defaults.integer(forKey: "MultiswayDebugPID"), target > 0 {
            // Runs window commands against one app, e.g. "snap1,right,right,max,max,restore,left", 0.9 s apart.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if let layout = defaults.string(forKey: "MultiswayDebugLayout") { app.chooseLayout(layout) }
                let second = defaults.integer(forKey: "MultiswayDebugPID2")
                // Real presses only land on Multisway's own panels or the test apps' windows. The user may
                // bring their own window over a test zone at any time; then the press is skipped.
                let testPIDs = Set([target] + (2...4).map { defaults.integer(forKey: "MultiswayDebugPID\($0)") }.filter { $0 > 0 })
                    .map { pid_t($0) }
                @MainActor func refusesPress(at point: CGPoint) -> Bool {
                    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                        as? [[String: Any]] ?? []
                    let hit = list.first { info in
                        let layer = info[kCGWindowLayer as String] as? Int ?? 0
                        return (0...8).contains(layer) && (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.01
                            && (info[kCGWindowBounds as String] as? NSDictionary)
                                .flatMap { CGRect(dictionaryRepresentation: $0) }?.contains(point) == true
                    }
                    let owner = hit?[kCGWindowOwnerPID as String] as? pid_t
                    guard let owner, owner == getpid() || testPIDs.contains(owner) else {
                        print("PRESS REFUSED at (\(Int(point.x)),\(Int(point.y))): the window there belongs to \(hit?[kCGWindowOwnerName as String] ?? "nothing")")
                        fflush(stdout)
                        return true
                    }
                    return false
                }
                for raw in script.split(separator: ",").map(String.init) {
                    try? await Task.sleep(for: .seconds(0.9))
                    // "step@2", "step@3", "step@4" send the step to the second, third or fourth app.
                    let suffix = raw.count > 2 && raw.dropLast().hasSuffix("@") ? Int(String(raw.last!)) : nil
                    let step = suffix != nil ? String(raw.dropLast(2)) : raw
                    let other = suffix.map { defaults.integer(forKey: $0 == 2 ? "MultiswayDebugPID2" : "MultiswayDebugPID\($0)") } ?? 0
                    let pid = other > 0 ? pid_t(other) : pid_t(target)
                    _ = second
                    if step.hasPrefix("axenhanced:") {
                        // "axenhanced:read:<pid>;<pid>" prints each app's AXEnhancedUserInterface (read only);
                        // "axenhanced:on" / "axenhanced:off" sets it on the test app.
                        let parts = step.split(separator: ":").map(String.init)
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        if parts.count == 3, parts[1] == "read" {
                            for raw in parts[2].split(separator: ";") {
                                guard let other = pid_t(raw) else { continue }
                                var value: CFTypeRef?
                                let result = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(other),
                                                                           "AXEnhancedUserInterface" as CFString, &value)
                                print("AXENHANCED pid \(other) result=\(result.rawValue) value=\(String(describing: value))"); fflush(stdout)
                                // Read only: each window's frame, whether its size and position can be set, and its state.
                                var windowsValue: CFTypeRef?
                                AXUIElementCopyAttributeValue(AXUIElementCreateApplication(other), kAXWindowsAttribute as CFString, &windowsValue)
                                for element in (windowsValue as? [AXUIElement] ?? []).prefix(6) {
                                    func read(_ name: String) -> String {
                                        var v: CFTypeRef?
                                        let r = AXUIElementCopyAttributeValue(element, name as CFString, &v)
                                        guard r == .success, let v else { return "err\(r.rawValue)" }
                                        if CFGetTypeID(v) == AXValueGetTypeID() {
                                            var size = CGSize.zero, point = CGPoint.zero
                                            if AXValueGetValue(v as! AXValue, .cgSize, &size) { return "\(Int(size.width))x\(Int(size.height))" }
                                            if AXValueGetValue(v as! AXValue, .cgPoint, &point) { return "\(Int(point.x)),\(Int(point.y))" }
                                        }
                                        return String(describing: v).prefix(40).description
                                    }
                                    var sizeSettable = DarwinBoolean(false), positionSettable = DarwinBoolean(false)
                                    AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &sizeSettable)
                                    AXUIElementIsAttributeSettable(element, kAXPositionAttribute as CFString, &positionSettable)
                                    print("AXWINDOW pid \(other) subrole=\(read("AXSubrole")) pos=\(read("AXPosition")) size=\(read("AXSize")) sizeSettable=\(sizeSettable.boolValue) posSettable=\(positionSettable.boolValue) minimized=\(read("AXMinimized")) fullscreen=\(read("AXFullScreen")) zoomed=\(read("AXZoomed")) modal=\(read("AXModal"))")
                                    fflush(stdout)
                                }
                            }
                        } else if parts.count == 2 {
                            let result = AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXEnhancedUserInterface" as CFString,
                                                                      parts[1] == "on" ? kCFBooleanTrue : kCFBooleanFalse)
                            print("AXENHANCED set \(parts[1]) on pid \(pid): \(result.rawValue)"); fflush(stdout)
                        }
                        continue
                    }
                    if step == "picker" {
                        print(String(format: "CMD %.4f picker", ProcessInfo.processInfo.systemUptime)); fflush(stdout)
                        app.showStackPicker(fromMenu: false)
                        try? await Task.sleep(for: .seconds(0.6))
                        print("PICKING \(app.stackBar.isPicking) key=\(NSApp.keyWindow?.title ?? "none")"); fflush(stdout)
                        continue
                    }
                    if step.hasPrefix("hotkey:") {
                        // "hotkey:14": a real ⌃⌥ key press (key code 14 is E) posted to the system, as the
                        // keyboard would send it, for the global shortcuts. Only while a test window is in front.
                        let code = CGKeyCode(step.dropFirst(7)) ?? 14
                        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
                        guard let front, testPIDs.contains(front) else {
                            print("HOTKEY refused: the app in front isn't a test app"); fflush(stdout); continue
                        }
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        let source = CGEventSource(stateID: .hidSystemState)
                        for down in [true, false] {
                            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
                            event?.flags = [.maskControl, .maskAlternate]
                            event?.post(tap: .cghidEventTap)
                        }
                        continue
                    }
                    if step == "loginstatus" {
                        // Read only: what SMAppService reports for this copy's login item. Nothing is registered.
                        let status = SMAppService.mainApp.status
                        print("LOGIN status=\(status.rawValue) (0 notRegistered, 1 enabled, 2 requiresApproval, 3 notFound)"); fflush(stdout)
                        continue
                    }
                    if step == "openpanel" {
                        // Shows the "Leave Alone" app chooser's kind of open panel for 2 s, then cancels it.
                        print(String(format: "CMD %.4f openpanel", ProcessInfo.processInfo.systemUptime)); fflush(stdout)
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.application]
                        panel.directoryURL = URL(fileURLWithPath: "/Applications")
                        panel.begin { response in print("OPENPANEL ended \(response.rawValue)"); fflush(stdout) }
                        try? await Task.sleep(for: .seconds(2))
                        print("OPENPANEL visible=\(panel.isVisible) frame=\(panel.frame)"); fflush(stdout)
                        panel.cancel(nil)
                        continue
                    }
                    if step.hasPrefix("key:") {
                        // Delivered through the app's own event queue, the way a real key press arrives.
                        let name = String(step.dropFirst(4))
                        let codes: [String: (UInt16, String)] = ["right": (124, "\u{F703}"), "left": (123, "\u{F702}"),
                                                                 "return": (36, "\r"), "esc": (53, "\u{1B}")]
                        let (code, chars) = codes[name] ?? (UInt16(18 + (Int(name) ?? 1) - 1), name)
                        if let window = NSApp.keyWindow,
                           let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                        windowNumber: window.windowNumber, context: nil, characters: chars,
                                                        charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
                            NSApp.postEvent(event, atStart: false)
                        }
                        print(String(format: "CMD %.4f %@ (key window: %@)", ProcessInfo.processInfo.systemUptime, step,
                                     NSApp.keyWindow?.title ?? "none")); fflush(stdout)
                        try? await Task.sleep(for: .seconds(0.4))
                        print("PICKING \(app.stackBar.isPicking)"); fflush(stdout)
                        continue
                    }
                    if step == "tab" || step == "pill" {
                        // Switch style without saving it, like the pill's button but leaving settings untouched.
                        let style: StackStyle = step == "tab" ? .tabBar : .pill
                        print(String(format: "CMD %.4f style %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        app.windows.setStackStyle(style)
                        app.stackBar.style = style
                        app.applyPillVisibilityMode()
                        continue
                    }
                    if step.hasPrefix("send:"), let display = app.layoutDisplay {
                        // "send:right+lower-right" sends the window into that zone or span, like Send to Stack.
                        let keys = step.dropFirst(5).split(separator: "+").map(String.init)
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        app.windows.perform(.sendTo(ZoneID(display: display, keys: keys)), pid: pid, menuToken: nil,
                                            layout: app.displayLayouts, displays: WindowDisplay.connected)
                        continue
                    }
                    if step.hasPrefix("dragfile:"), let display = app.layoutDisplay {
                        // "dragfile:right:0/900|1/300|drop": press in the third app's window (a drag source),
                        // drag onto tab 0 of the stack in zone "right", rest 900 ms, move to tab 1, rest
                        // 300 ms, then drop there ("away" releases back over the source instead). Real
                        // mouse events, so the window server runs a real drag session.
                        let parts = step.split(separator: ":").map(String.init)
                        let zone = ZoneID(display: display, key: parts[1])
                        let top = NSScreen.screens.first?.frame.maxY ?? 0
                        let sourcePID = pid_t(defaults.integer(forKey: "MultiswayDebugPID3"))
                        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                        guard let info = windows.first(where: { ($0[kCGWindowOwnerPID as String] as? pid_t) == sourcePID }),
                              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                              let sourceFrame = CGRect(dictionaryRepresentation: bounds) else {
                            print("DRAG no source window"); fflush(stdout); continue
                        }
                        let start = CGPoint(x: sourceFrame.midX, y: sourceFrame.midY)
                        // Bring the source forward, and press only if its window is the one under the point,
                        // so a click never lands in another app.
                        _ = NSRunningApplication(processIdentifier: sourcePID)?.activate(options: [])
                        try? await Task.sleep(for: .milliseconds(500))
                        let front = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                            as? [[String: Any]] ?? []).first { info in
                                (info[kCGWindowLayer as String] as? Int) == 0
                                    && (info[kCGWindowBounds as String] as? NSDictionary)
                                        .flatMap { CGRect(dictionaryRepresentation: $0) }?.contains(start) == true
                            }
                        guard (front?[kCGWindowOwnerPID as String] as? pid_t) == sourcePID else {
                            print("DRAG aborted: the source window isn't in front at its centre"); fflush(stdout); continue
                        }
                        let source = CGEventSource(stateID: .hidSystemState)
                        func post(_ type: CGEventType, _ point: CGPoint) {
                            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                                .post(tap: .cghidEventTap)
                        }
                        var point = start
                        func glide(to target: CGPoint) async {
                            let from = point
                            for i in 1...20 {
                                let t = CGFloat(i) / 20
                                point = CGPoint(x: from.x + (target.x - from.x) * t, y: from.y + (target.y - from.y) * t)
                                post(.leftMouseDragged, point)
                                try? await Task.sleep(for: .milliseconds(15))
                            }
                        }
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        post(.mouseMoved, start)
                        try? await Task.sleep(for: .milliseconds(150))
                        post(.leftMouseDown, start)
                        try? await Task.sleep(for: .milliseconds(120))
                        for token in parts[2].split(separator: "|").map(String.init) {
                            if token == "drop" || token == "away" {
                                if token == "away" { await glide(to: start) }
                                post(.leftMouseUp, point)
                                print(String(format: "DRAG %@ at (%.0f,%.0f)", token, point.x, point.y)); fflush(stdout)
                                break
                            }
                            // "u" is the first tab that isn't selected.
                            let pieces = token.split(separator: "/").compactMap { $0 == "u" ? app.stackBar.debugUnselectedTab(zone) : Int($0) }
                            guard pieces.count == 2, let center = app.stackBar.debugTabCenter(zone, index: pieces[0]) else {
                                print("DRAG no tab \(token)"); fflush(stdout); continue
                            }
                            await glide(to: CGPoint(x: center.x, y: top - center.y))
                            // A pill grows as the drag arrives; aim again at the tab's new place.
                            for _ in 0..<8 {
                                post(.leftMouseDragged, point)
                                try? await Task.sleep(for: .milliseconds(50))
                            }
                            if let moved = app.stackBar.debugTabCenter(zone, index: pieces[0]),
                               abs(moved.x - center.x) > 2 || abs(moved.y - center.y) > 2 {
                                await glide(to: CGPoint(x: moved.x, y: top - moved.y))
                            }
                            print(String(format: "DRAG over tab %d at (%.0f,%.0f)", pieces[0], point.x, point.y)); fflush(stdout)
                            // Keep the session updating while resting, as a hand on the mouse does.
                            for _ in 0..<(pieces[1] / 50) {
                                post(.leftMouseDragged, point)
                                try? await Task.sleep(for: .milliseconds(50))
                            }
                        }
                        try? await Task.sleep(for: .milliseconds(400))
                        continue
                    }
                    if step.hasPrefix("combine:"), let display = app.layoutDisplay {
                        // "combine:main": what Combine Zones on that divider's grip does.
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        app.combineZones(display: display, divider: String(step.dropFirst(8)))
                        try? await Task.sleep(for: .seconds(0.6))
                        continue
                    }
                    if step.hasPrefix("tile:") {
                        // "tile:0;39;900;1072[;steps]": another tool tiles the app's focused window there, with direct
                        // Accessibility writes from outside the window controller (so Multisway doesn't count them as its
                        // own), in `steps` frames 130 ms apart (an animated tile), position before size each time.
                        let n = step.dropFirst(5).split(separator: ";").compactMap { Double($0) }
                        guard n.count == 4 || n.count == 5 else { continue }
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        var focused: CFTypeRef?
                        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute as CFString,
                                                            &focused) == .success, let focused else {
                            print("TILE no focused window"); fflush(stdout); continue
                        }
                        let window = focused as! AXUIElement
                        var position: CFTypeRef?, size: CFTypeRef?
                        var point = CGPoint.zero, dimensions = CGSize.zero
                        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
                              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
                              AXValueGetValue(position as! AXValue, .cgPoint, &point),
                              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { continue }
                        let start = CGRect(origin: point, size: dimensions)
                        let end = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
                        let steps = max(1, Int(n.count == 5 ? n[4] : 1))
                        for index in 1...steps {
                            let t = CGFloat(index) / CGFloat(steps)
                            var origin = CGPoint(x: start.minX + (end.minX - start.minX) * t, y: start.minY + (end.minY - start.minY) * t)
                            var extent = CGSize(width: start.width + (end.width - start.width) * t,
                                                height: start.height + (end.height - start.height) * t)
                            if let value = AXValueCreate(.cgPoint, &origin) {
                                _ = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
                            }
                            if let value = AXValueCreate(.cgSize, &extent) {
                                _ = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
                            }
                            print(String(format: "TILE %.4f %.0f,%.0f %.0fx%.0f", ProcessInfo.processInfo.systemUptime,
                                         origin.x, origin.y, extent.width, extent.height)); fflush(stdout)
                            if index < steps { try? await Task.sleep(for: .milliseconds(130)) }
                        }
                        continue
                    }
                    if step.hasPrefix("setframe:") {
                        // "setframe:0;30;994;382[;fromX;fromY;fromW;fromH]": moves the app's focused window there, or
                        // the app's window currently at the second frame.
                        let n = step.dropFirst(9).split(separator: ";").compactMap { Double($0) }
                        guard n.count == 4 || n.count == 8 else { continue }
                        let from = n.count == 8 ? CGRect(x: n[4], y: n[5], width: n[6], height: n[7]) : nil
                        let placed: CGRect? = await withCheckedContinuation { done in
                            app.windows.debugSetFrame(pid: pid, frame: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), from: from) {
                                done.resume(returning: $0)
                            }
                        }
                        print("SETFRAME \(placed.map { "\($0)" } ?? "failed")"); fflush(stdout)
                        continue
                    }
                    if step == "dividers", let display = app.layoutDisplay {
                        let ids = app.selectedLayout.geometry(in: WindowDisplay.connected.first { $0.id == display }?.usableBounds ?? .zero)
                            .dividers.map { "\($0.id.prefix(8))" }
                        print("DIVIDERS \(ids.joined(separator: " "))"); fflush(stdout)
                        continue
                    }
                    if step.hasPrefix("split:") || step == "merge" || step == "splitcheck" {
                        // Right-click menu actions on the app's focused window: "split:right", "split:below",
                        // "merge" (with the zone beside it), "splitcheck" (what the menu would offer).
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        let target: (ZoneID, WindowID)? = await withCheckedContinuation { done in
                            app.windows.debugStackTarget(pid: pid) { done.resume(returning: $0) }
                        }
                        guard let (zone, id) = target else { print("SPLIT no stacked window"); fflush(stdout); continue }
                        if step == "splitcheck" {
                            let availability: SplitAvailability = await withCheckedContinuation { done in
                                app.windows.splitAvailability(id, in: zone, layout: app.displayLayouts,
                                                              displays: WindowDisplay.connected) { done.resume(returning: $0) }
                            }
                            for side in ZoneSplitSide.allCases {
                                print("MENU \(side.title): \(availability.problems[side] ?? "available")\(availability.notes[side].map { " (note: \($0))" } ?? "")")
                            }
                            print("MENU merge: \(availability.merge.map { "Merge with \($0) Zone" } ?? "none")"); fflush(stdout)
                        } else if step == "merge" {
                            app.mergeZone(zone)
                        } else if let side = ZoneSplitSide(rawValue: String(step.dropFirst(6))) {
                            app.splitStackWindow(id, in: zone, side: side)
                        }
                        try? await Task.sleep(for: .seconds(0.6))
                        continue
                    }
                    if step.hasPrefix("watch:"), let seconds = Double(step.dropFirst(6)) {
                        // Every half second: session state, each stack's members (p = waiting for recovery,
                        // r = resized), which stacks count as uncovered, and how many panels are on screen.
                        let center = DistributedNotificationCenter.default()
                        var observers: [NSObjectProtocol] = []
                        for name in ["com.apple.screensaver.didstart", "com.apple.screensaver.didstop",
                                     "com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
                            observers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in
                                MainActor.assumeIsolated { event(name) }
                            })
                        }
                        let end = ProcessInfo.processInfo.systemUptime + seconds
                        while ProcessInfo.processInfo.systemUptime < end {
                            let lines: [String] = await withCheckedContinuation { done in
                                app.windows.debugMembership { done.resume(returning: $0) }
                            }
                            let panels = app.stackBar.debugPanels.count
                            print(String(format: "WATCH %.2f awake=%@ session=%@ panels=%d shown=%d %@",
                                         ProcessInfo.processInfo.systemUptime, app.screensAwake ? "y" : "n",
                                         app.sessionActive ? "y" : "n", panels, app.shownStackZones.count,
                                         lines.joined(separator: " ")))
                            fflush(stdout)
                            try? await Task.sleep(for: .milliseconds(500))
                        }
                        for observer in observers { center.removeObserver(observer) }
                        continue
                    }
                    if step.hasPrefix("griptest:") {
                        // "griptest:1013;400;60": hover the seam at that point, report whether the grip panel is
                        // up, then drag it 60 pt along its axis (x for a vertical seam) and release.
                        // "griptest:x;y;dx[;dy]": dy drags vertically (a horizontal divider).
                        let n = step.dropFirst(9).split(separator: ";").compactMap { Double($0) }
                        guard n.count >= 3 else { continue }
                        let point = CGPoint(x: n[0], y: n[1])
                        let dy = n.count > 3 ? n[3] : 0
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        let own = ProcessInfo.processInfo.processIdentifier
                        func gripPanels() -> [String] {
                            (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { info in
                                guard (info[kCGWindowOwnerPID as String] as? pid_t) == own,
                                      let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                                      let frame = CGRect(dictionaryRepresentation: bounds),
                                      min(frame.width, frame.height) <= 24 else { return nil }
                                return "\(frame)"
                            }
                        }
                        let source = CGEventSource(stateID: .hidSystemState)
                        func mouse(_ type: CGEventType, _ at: CGPoint) {
                            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: .left)?
                                .post(tap: .cghidEventTap)
                        }
                        for offset in stride(from: -30.0, through: 0, by: 5) {
                            mouse(.mouseMoved, dy != 0 ? CGPoint(x: point.x, y: point.y + offset) : CGPoint(x: point.x + offset, y: point.y))
                            try? await Task.sleep(for: .milliseconds(40))
                        }
                        try? await Task.sleep(for: .milliseconds(900))
                        print("GRIP panels after hover: \(gripPanels())"); fflush(stdout)
                        if refusesPress(at: point) { continue }
                        mouse(.leftMouseDown, point)
                        var at = point
                        for _ in 0..<12 {
                            at.x += n[2] / 12
                            at.y += dy / 12
                            mouse(.leftMouseDragged, at)
                            try? await Task.sleep(for: .milliseconds(40))
                        }
                        mouse(.leftMouseUp, at)
                        try? await Task.sleep(for: .milliseconds(800))
                        continue
                    }
                    if step.hasPrefix("rightclick:") {
                        // "rightclick:1504;832[;esc|outside|choose]": hover there, right-click, move the pointer
                        // 60 pt right and 40 down (towards the menu), report whether Multisway's menu is still on
                        // screen, then close it: Escape, a click outside, or Return on its first item. Runs off the
                        // main thread, which the open menu holds.
                        // "rightclick:tab;right;0;wiggle": on tab 0 of the stack in zone "right" instead of a point;
                        // "wiggle" sweeps the pointer over the menu's items for 4 s (every 8 ms), then Escape;
                        // "typem" chooses the first item starting with M ("Merge with … Zone") by typing it.
                        var fields = step.dropFirst(11).split(separator: ";").map(String.init)
                        var aimed: CGPoint?
                        if fields.first == "tab", fields.count >= 3, let display = app.layoutDisplay, let index = Int(fields[2]) {
                            let zone = ZoneID(display: display, key: fields[1])
                            let top = NSScreen.screens.first?.frame.maxY ?? 0
                            if let first = app.stackBar.debugTabCenter(zone, index: index) {
                                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: first.x, y: top - first.y),
                                        mouseButton: .left)?.post(tap: .cghidEventTap)
                                try? await Task.sleep(for: .milliseconds(600))
                            }
                            aimed = app.stackBar.debugTabCenter(zone, index: index).map { CGPoint(x: $0.x, y: top - $0.y) }
                            fields = Array(fields.dropFirst(3))
                            if aimed == nil { print("RIGHTCLICK no tab"); fflush(stdout); continue }
                        }
                        let n = aimed.map { [Double($0.x), Double($0.y)] } ?? fields.prefix(2).compactMap { Double($0) }
                        let closing = aimed != nil ? (fields.first ?? "esc") : fields.count > 2 ? fields[2] : "esc"
                        guard n.count == 2 else { continue }
                        let point = CGPoint(x: n[0], y: n[1])
                        let onTab = aimed != nil
                        MenuProbe.enabled = true
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        if refusesPress(at: point) { continue }
                        let own = ProcessInfo.processInfo.processIdentifier
                        DispatchQueue.global().async {
                            let source = CGEventSource(stateID: .hidSystemState)
                            func mouse(_ type: CGEventType, _ at: CGPoint, _ button: CGMouseButton = .left) {
                                CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: button)?
                                    .post(tap: .cghidEventTap)
                            }
                            func menuOnScreen() -> Bool {
                                (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains {
                                    ($0[kCGWindowOwnerPID as String] as? pid_t) == own && (($0[kCGWindowLayer as String] as? Int) ?? 0) >= 100
                                }
                            }
                            for dx in stride(from: onTab ? 0 : -20.0, through: 0, by: 4) {
                                mouse(.mouseMoved, CGPoint(x: point.x + dx, y: point.y)); usleep(40_000)
                            }
                            usleep(700_000)
                            mouse(.rightMouseDown, point, .right); usleep(60_000); mouse(.rightMouseUp, point, .right)
                            usleep(600_000)
                            print("RIGHTCLICK menu open: \(menuOnScreen())"); fflush(stdout)
                            for step in 1...10 {
                                mouse(.mouseMoved, CGPoint(x: point.x + Double(step) * 6, y: point.y + Double(step) * 4)); usleep(50_000)
                            }
                            usleep(500_000)
                            print("RIGHTCLICK menu open after moving towards it: \(menuOnScreen())"); fflush(stdout)
                            func key(_ code: CGKeyCode) {
                                CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)?.post(tap: .cghidEventTap)
                                CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)?.post(tap: .cghidEventTap)
                                usleep(80_000)
                            }
                            if closing == "wiggle" {
                                // Back and forth between the first two items every 150 ms (a few small moves each
                                // time, as a hand makes); each arrival is printed, and the menu's highlight callback
                                // (`MenuProbe`) prints when the item lights up.
                                let menuFrame = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
                                    .first { ($0[kCGWindowOwnerPID as String] as? pid_t) == own && (($0[kCGWindowLayer as String] as? Int) ?? 0) >= 100 }
                                    .flatMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
                                    ?? CGRect(x: point.x, y: point.y, width: 160, height: 120)
                                print("WIGGLE menu frame \(menuFrame)"); fflush(stdout)
                                print(String(format: "WIGGLE start %.3f", ProcessInfo.processInfo.systemUptime)); fflush(stdout)
                                // Main-queue probes every 50 ms while the menu is open: how late each one runs.
                                let probes = DispatchQueue(label: "menu-probe")
                                let lateness = OSAllocatedUnfairLock(initialState: [Double]())
                                let probing = OSAllocatedUnfairLock(initialState: true)
                                probes.async {
                                    while probing.withLock({ $0 }) {
                                        let posted = ProcessInfo.processInfo.systemUptime
                                        DispatchQueue.main.async {
                                            let late = (ProcessInfo.processInfo.systemUptime - posted) * 1000
                                            lateness.withLock { $0.append(late) }
                                        }
                                        usleep(50_000)
                                    }
                                }
                                // A hand's glide: 2 pt every 16 ms from 30 to 130 pt below the click and back, three times.
                                for _ in 0..<3 {
                                    for dy in Array(stride(from: 30.0, through: 130, by: 2)) + Array(stride(from: 130.0, through: 30, by: -2)) {
                                        mouse(.mouseMoved, CGPoint(x: point.x + 60, y: point.y + dy))
                                        print(String(format: "GLIDE %.4f %.0f", ProcessInfo.processInfo.systemUptime, dy)); fflush(stdout)
                                        usleep(16_000)
                                    }
                                }
                                print(String(format: "WIGGLE end %.3f", ProcessInfo.processInfo.systemUptime)); fflush(stdout)
                                probing.withLock { $0 = false }
                                let ran = lateness.withLock { $0 }
                                print(String(format: "MAINQUEUE while the menu was open: %d probes ran, max %.0f ms late",
                                             ran.count, ran.max() ?? -1)); fflush(stdout)
                            }
                            switch closing {
                            case "outside":
                                let away = CGPoint(x: point.x - 300, y: point.y + 200)
                                mouse(.mouseMoved, away); usleep(80_000)
                                mouse(.leftMouseDown, away); usleep(60_000); mouse(.leftMouseUp, away)
                            case let wanted where wanted.hasPrefix("click"):
                                // "clickMerge": the pointer goes down the menu until an item starting with that word lights
                                // up, then a real left click there, as a hand chooses it.
                                let word = String(wanted.dropFirst(5))
                                // Down from where the menu opened (it opens below and to the right of the click).
                                var target: CGPoint?
                                var lit: [(y: Double, title: String)] = []
                                for y in stride(from: point.y + 4, through: point.y + 200, by: 5) {
                                    let at = CGPoint(x: point.x + 60, y: y)
                                    mouse(.mouseMoved, at); usleep(200_000)
                                    let title = MenuProbe.lit.withLock { $0 }
                                    if lit.last?.title != title { lit.append((y, title)) }
                                    if title.hasPrefix(word) { target = at; break }
                                }
                                print("SWEEP " + lit.map { "\(Int($0.y - point.y)):\($0.title)" }.joined(separator: " | ")); fflush(stdout)
                                if let target {
                                    print("CLICKITEM \(MenuProbe.lit.withLock { $0 }) at \(target)"); fflush(stdout)
                                    usleep(150_000)
                                    mouse(.leftMouseDown, target); usleep(70_000); mouse(.leftMouseUp, target)
                                } else {
                                    print("CLICKITEM no item starting with \(word)"); fflush(stdout)
                                    key(53)
                                }
                            case let typed where typed.hasPrefix("type"):
                                // "typem": type that letter (the menu selects the first item starting with it), then Return.
                                let letters: [Character: CGKeyCode] = ["m": 46, "s": 1, "c": 8, "e": 14]
                                for letter in typed.dropFirst(4) { if let code = letters[letter] { key(code) } }
                                usleep(200_000)
                                key(36)             // Return
                            case "choose":
                                // Click the first item, just below and right of where the menu opened.
                                let item = CGPoint(x: point.x + 50, y: point.y + 16)
                                mouse(.mouseMoved, item); usleep(150_000)
                                mouse(.leftMouseDown, item); usleep(60_000); mouse(.leftMouseUp, item)
                            default:
                                key(53)             // Escape
                            }
                            usleep(500_000)
                            print("RIGHTCLICK closed by \(closing): menu open \(menuOnScreen())"); fflush(stdout)
                        }
                        try? await Task.sleep(for: .seconds(closing == "wiggle" ? 9 : closing.hasPrefix("click") ? 12 : 4))
                        continue
                    }
                    if step == "fakesaver" {
                        // A screen saver start whose stop never arrives (the stuck state the user hit).
                        print(String(format: "CMD %.4f fakesaver", ProcessInfo.processInfo.systemUptime)); fflush(stdout)
                        if let locked = app.screenLock.apply("com.apple.screensaver.didstart") { app.windows.setScreenLocked(locked) }
                        print("LOCKSTATE believed locked: \(app.screenLock.isLocked)"); fflush(stdout)
                        continue
                    }
                    if step == "activate" {
                        // Brings the app forward, as clicking it in the Dock would.
                        print(String(format: "CMD %.4f activate %d", ProcessInfo.processInfo.systemUptime, pid)); fflush(stdout)
                        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
                        try? await Task.sleep(for: .milliseconds(500))
                        continue
                    }
                    if step == "activateb", second > 0 {
                        // Brings the second test app forward.
                        print(String(format: "CMD %.4f activateb %d", ProcessInfo.processInfo.systemUptime, second)); fflush(stdout)
                        NSRunningApplication(processIdentifier: pid_t(second))?.activate(options: [])
                        try? await Task.sleep(for: .milliseconds(500))
                        continue
                    }
                    if step.hasPrefix("menustub:"), let seconds = Double(step.dropFirst(9)) {
                        // Tab menus print and close after that long instead of showing (`StackBar.debugMenuStub`).
                        StackBar.debugMenuStub = seconds
                        continue
                    }
                    if step.hasPrefix("sleep:"), let ms = Int(step.dropFirst(6)) {
                        try? await Task.sleep(for: .milliseconds(ms))
                        continue
                    }
                    if step.hasPrefix("click:") {
                        // "click:x;y": a real left click at that point (global, top-left origin); the pointer goes back.
                        let parts = step.dropFirst(6).split(separator: ";").compactMap { Double($0) }
                        guard parts.count == 2 else { continue }
                        let point = CGPoint(x: parts[0], y: parts[1])
                        let back = CGEvent(source: nil)?.location
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        if refusesPress(at: point) { continue }
                        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
                            try? await Task.sleep(for: .milliseconds(60))
                        }
                        if let back { CGWarpMouseCursorPosition(back) }
                        try? await Task.sleep(for: .milliseconds(300))
                        continue
                    }
                    if step.hasPrefix("pressactivate:") {
                        // "pressactivate:x;y": holds the mouse down at that point (a title bar), activates the app
                        // with all its windows meanwhile, and lets go 300 ms later.
                        // A third number is how long the button stays down after the activation (300 ms without one).
                        let parts = step.dropFirst(14).split(separator: ";").compactMap { Double($0) }
                        guard parts.count >= 2 else { continue }
                        let point = CGPoint(x: parts[0], y: parts[1])
                        let back = CGEvent(source: nil)?.location
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        if refusesPress(at: point) { continue }
                        CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
                        try? await Task.sleep(for: .milliseconds(40))
                        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
                        try? await Task.sleep(for: .milliseconds(parts.count >= 3 ? Int(parts[2]) : 300))
                        CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
                        if let back { CGWarpMouseCursorPosition(back) }
                        try? await Task.sleep(for: .milliseconds(300))
                        continue
                    }
                    if step == "activateall" {
                        // Brings the app forward with all its windows, as the Dock and ⌘-Tab do.
                        print(String(format: "CMD %.4f activateall %d", ProcessInfo.processInfo.systemUptime, pid)); fflush(stdout)
                        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
                        try? await Task.sleep(for: .milliseconds(500))
                        continue
                    }
                    if step == "lockstate" {
                        print("LOCKSTATE believed locked: \(app.screenLock.isLocked)"); fflush(stdout)
                        continue
                    }
                    if step.hasPrefix("snaptitle:"), var display = app.layoutDisplay {
                        // "snaptitle:2:X-2": snaps the app's window with that title into zone 2.
                        // "snaptitle:1:X-2:1": into zone 1 of the second connected display (its own layout).
                        let parts = step.split(separator: ":").map(String.init)
                        guard parts.count >= 3, let slot = Int(parts[1]) else { continue }
                        if parts.count == 4, let index = Int(parts[3]), WindowDisplay.connected.indices.contains(index) {
                            display = WindowDisplay.connected[index].id
                        }
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        app.windows.debugSnap(pid: pid, title: parts[2], slot: slot - 1, layout: app.displayLayouts,
                                              display: display)
                        try? await Task.sleep(for: .milliseconds(600))
                        continue
                    }
                    if step == "zones" {
                        // Every connected display's layout and zone frames, from the same per-display source the
                        // previews, grips and drags use.
                        for display in WindowDisplay.connected {
                            let layout = app.displayLayouts.layout(for: display.id)
                            let zones = layout.zones.compactMap { zone in
                                layout.region(ZoneID(display: display.id, key: zone.id), in: display.usableBounds)
                            }.map { String(format: "%@=(%.0f,%.0f,%.0f,%.0f)", $0.title, $0.frame.minX, $0.frame.minY, $0.frame.width, $0.frame.height) }
                            print("ZONES \(display.id.prefix(4)) \(layout.id) \(zones.joined(separator: " "))"); fflush(stdout)
                        }
                        continue
                    }
                    if step.hasPrefix("closetab:"), let display = app.layoutDisplay {
                        // "closetab:right:1": hovers tab 1 of the stack in zone "right" until its × shows, then
                        // clicks the × with real mouse events (only if the window on top there is Multisway's).
                        // "closetab:right:1:fast" then hovers the next tab until that × has faded out, and clicks
                        // tab 1's × 30 ms after the pointer reaches it, while it is still fading in.
                        let parts = step.split(separator: ":").map(String.init)
                        guard parts.count == 3 || parts.count == 4, let index = Int(parts[2]) else { continue }
                        let zone = ZoneID(display: display, keys: parts[1].split(separator: "+").map(String.init))
                        let top = NSScreen.screens.first?.frame.maxY ?? 0
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        let back = CGEvent(source: nil)?.location
                        func move(_ p: CGPoint) {
                            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
                        }
                        guard let tab = app.stackBar.debugTabCenter(zone, index: index) else { print("CLOSETAB no tab"); fflush(stdout); continue }
                        move(CGPoint(x: tab.x, y: top - tab.y))
                        try? await Task.sleep(for: .milliseconds(500))
                        if let grown = app.stackBar.debugTabCenter(zone, index: index) { move(CGPoint(x: grown.x, y: top - grown.y)) }
                        try? await Task.sleep(for: .milliseconds(300))
                        guard let x = app.stackBar.debugCloseCenter(zone, index: index) else { print("CLOSETAB no ×"); fflush(stdout); continue }
                        let point = CGPoint(x: x.x, y: top - x.y)
                        for i in 1...6 {
                            move(CGPoint(x: grown(i), y: point.y))
                            try? await Task.sleep(for: .milliseconds(30))
                        }
                        func grown(_ i: Int) -> CGFloat { point.x - CGFloat(6 - i) * 3 }
                        try? await Task.sleep(for: .milliseconds(200))
                        if parts.count == 4, let other = app.stackBar.debugTabCenter(zone, index: index == 0 ? 1 : index - 1) {
                            move(CGPoint(x: other.x, y: top - other.y))
                            try? await Task.sleep(for: .milliseconds(400))
                            print("CLOSETAB away " + app.stackBar.debugHoveringClose(zone)); fflush(stdout)
                            move(point)
                            try? await Task.sleep(for: .milliseconds(30))
                        }
                        if refusesPress(at: point) { continue }
                        print(String(format: "CLOSETAB click at (%.0f,%.0f) ", point.x, point.y) + app.stackBar.debugHoveringClose(zone)); fflush(stdout)
                        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
                            try? await Task.sleep(for: .milliseconds(60))
                        }
                        if let back { CGWarpMouseCursorPosition(back) }
                        try? await Task.sleep(for: .milliseconds(1200))
                        continue
                    }
                    if step.hasPrefix("owatch:") {
                        // "owatch:6": for that long, in the background, prints each change in the front-to-back order of
                        // Multisway's stack panels (P<zone>, with "hidden" when one is kept out of sight) and the test
                        // apps' windows (#number), every 5 ms. Later steps run alongside.
                        let seconds = Double(step.dropFirst(7)) ?? 5
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        // Each test window's number, app and place, to name the numbers in the lines that follow.
                        for info in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] {
                            guard (info[kCGWindowLayer as String] as? Int) == 0, let number = info[kCGWindowNumber as String] as? Int,
                                  let owner = info[kCGWindowOwnerPID as String] as? pid_t, testPIDs.contains(owner),
                                  let frame = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
                            else { continue }
                            print("WINLIST \(number) pid \(owner) x \(Int(frame.minX)) w \(Int(frame.width))")
                        }
                        fflush(stdout)
                        Task { @MainActor in
                            let end = ProcessInfo.processInfo.systemUptime + seconds
                            var last = ""
                            while ProcessInfo.processInfo.systemUptime < end {
                                let panels = app.stackBar.debugWindows
                                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                                let order = list.compactMap { info -> String? in
                                    guard (info[kCGWindowLayer as String] as? Int ?? 0) <= 3,
                                          let number = info[kCGWindowNumber as String] as? Int,
                                          let owner = info[kCGWindowOwnerPID as String] as? pid_t else { return nil }
                                    if let (zone, panel) = panels.first(where: { $0.value.number == number }) {
                                        let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1
                                        return "P\(zone.keys.joined(separator: "+"))\(alpha < 0.05 ? "(hidden)" : "")\(panel.above.map { "^\($0)" } ?? "")"
                                    }
                                    return testPIDs.contains(owner) ? "#\(number)" : nil
                                }.joined(separator: " ")
                                if order != last {
                                    print(String(format: "OWATCH %.3f %@", ProcessInfo.processInfo.systemUptime, order)); fflush(stdout)
                                    last = order
                                }
                                try? await Task.sleep(for: .milliseconds(5))
                            }
                            print("OWATCH end"); fflush(stdout)
                        }
                        continue
                    }
                    if step.hasPrefix("pwatch:") {
                        // "pwatch:4": for that long, in the background, prints each stack panel's drawn frame
                        // whenever it changes, next to the frame of the window it sits above (Accessibility
                        // coordinates), sampled every 4 ms. Later steps run alongside.
                        let seconds = Double(step.dropFirst(7)) ?? 4
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        Task { @MainActor in
                            let end = ProcessInfo.processInfo.systemUptime + seconds
                            let top = NSScreen.screens.first?.frame.maxY ?? 0
                            var last: [String: String] = [:]
                            func text(_ r: CGRect?) -> String {
                                r.map { String(format: "(%.0f,%.0f,%.0f,%.0f)", $0.minX, $0.minY, $0.width, $0.height) } ?? "nil"
                            }
                            while ProcessInfo.processInfo.systemUptime < end {
                                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                                for (zone, panel) in app.stackBar.debugWindows {
                                    let key = zone.keys.joined(separator: "+")
                                    let drawn = CGRect(x: panel.frame.minX, y: top - panel.frame.maxY, width: panel.frame.width, height: panel.frame.height)
                                    let window = panel.above.flatMap { number in
                                        list.first { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == number }
                                    }.flatMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
                                    let line = "panel=\(text(drawn)) window=\(text(window))"
                                    if last[key] != line {
                                        print(String(format: "PWATCH %.3f %@ %@", ProcessInfo.processInfo.systemUptime, key, line)); fflush(stdout)
                                        last[key] = line
                                    }
                                }
                                try? await Task.sleep(for: .milliseconds(4))
                            }
                            print("PWATCH end"); fflush(stdout)
                        }
                        continue
                    }
                    if step == "parking:on" || step == "parking:off" {
                        // Turns parking on or off for this run, as the setting does (the setting itself is unchanged).
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        app.windows.setParkingEnabled(step == "parking:on")
                        continue
                    }
                    if step == "dockhold:off" {
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        WindowDisplay.debugNoHold = true
                        continue
                    }
                    if step.hasPrefix("dock:") || step.hasPrefix("pointer:") {
                        // "dock:hide@10;show@900": the Dock hides (no inset) or shows (57 pt at the bottom of the main
                        // display) at those times (ms from the step), as the notification macOS sends then: the
                        // usable area changes and `screenParametersChanged` runs. "pointer:900x1140@10;900x600@1500"
                        // puts the pointer there (accessibility coordinates); "pointer:real" gives it back. Nothing
                        // in the system changes. The pointer is off the Dock (mid-screen) unless a step says
                        // otherwise. The step itself returns at once.
                        let started = ProcessInfo.processInfo.systemUptime
                        print(String(format: "CMD %.4f %@", started, step)); fflush(stdout)
                        let isDock = step.hasPrefix("dock:")
                        if WindowDisplay.debugPointer == nil, let main = WindowDisplay.live.first {
                            WindowDisplay.debugPointer = CGPoint(x: main.bounds.midX, y: main.bounds.midY)
                        }
                        for event in step.drop(while: { $0 != ":" }).dropFirst().split(separator: ";") {
                            let parts = event.split(separator: "@")
                            guard parts.count == 2, let delay = Int(parts[1]) else { continue }
                            let value = String(parts[0])
                            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) {
                                let now = ProcessInfo.processInfo.systemUptime
                                if isDock, value.hasSuffix("late") {
                                    // "showlate" / "hidelate": the notification comes 100 ms before the usable area changes.
                                    print(String(format: "DOCK %.4f %@ (notification first)", now, value)); fflush(stdout)
                                    app.screenParametersChanged()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
                                        WindowDisplay.debugDockInset = value == "showlate" ? 57 : 0
                                        print(String(format: "DOCK %.4f %@ usable changed", ProcessInfo.processInfo.systemUptime, value))
                                        fflush(stdout)
                                    }
                                } else if isDock {
                                    WindowDisplay.debugDockInset = value == "show" ? 57 : value == "hide" ? 0 : nil
                                    let usable = WindowDisplay.live.first?.usableBounds ?? .zero
                                    print(String(format: "DOCK %.4f %@ usable=%.0f..%.0f", now, value, usable.minY, usable.maxY))
                                    fflush(stdout)
                                    app.screenParametersChanged()
                                    let used = WindowDisplay.connected.first?.usableBounds ?? .zero
                                    print(String(format: "DOCKUSE %.4f held=%@ used=%.0f..%.0f", now,
                                                 WindowDisplay.dockHold == nil ? "no" : "yes", used.minY, used.maxY))
                                    fflush(stdout)
                                } else {
                                    let xy = value.split(separator: "x").compactMap { Double($0) }
                                    WindowDisplay.debugPointer = xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
                                    print(String(format: "POINTER %.4f %@", now, value)); fflush(stdout)
                                }
                            }
                        }
                        continue
                    }
                    if step == "fakesleep" || step == "fakewake" {
                        // The handlers of the system's sleep and wake notifications, called directly.
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        if step == "fakesleep" { app.screensSlept() } else { app.screensWoke() }
                        continue
                    }
                    if step == "crash" {
                        // Ends the process at once, as a crash or a forced quit does: nothing is put back.
                        print(String(format: "CMD %.4f crash", ProcessInfo.processInfo.systemUptime)); fflush(stdout)
                        kill(getpid(), SIGKILL)
                    }
                    if step.hasPrefix("fwatch:") {
                        // "fwatch:3": for that long, on a background thread, samples the test apps' windows every
                        // 4 ms and prints each change of a window's frame or its place front to back (FW, ms since
                        // the step, window number), and of the app in front (FW front). A slide in from off-screen
                        // shows as intermediate frames; a flash or a bounce as frames that come and go.
                        let seconds = Double(step.dropFirst(7)) ?? 3
                        let pids = Set(testPIDs)
                        let started = ProcessInfo.processInfo.systemUptime
                        print(String(format: "CMD %.4f %@", started, step)); fflush(stdout)
                        Thread.detachNewThread {
                            var last: [UInt32: String] = [:]
                            var lastFront: pid_t = 0
                            while ProcessInfo.processInfo.systemUptime - started < seconds {
                                let now = ProcessInfo.processInfo.systemUptime
                                let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                                    as? [[String: Any]] ?? []).filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
                                for (rank, info) in list.enumerated() {
                                    guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                                          let number = info[kCGWindowNumber as String] as? UInt32,
                                          let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
                                    else { continue }
                                    let text = String(format: "%.0f,%.0f %.0fx%.0f rank %d", bounds.minX, bounds.minY, bounds.width, bounds.height, rank)
                                    if last[number] != text {
                                        print(String(format: "FW +%.0f #%u %@", (now - started) * 1000, number, text)); fflush(stdout)
                                        last[number] = text
                                    }
                                }
                                let front = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
                                if front != lastFront {
                                    print(String(format: "FW +%.0f front=%d", (now - started) * 1000, front)); fflush(stdout)
                                    lastFront = front
                                }
                                Thread.sleep(forTimeInterval: 0.004)
                            }
                            print("FW end"); fflush(stdout)
                        }
                        continue
                    }
                    if step.hasPrefix("zwatch:") {
                        // "zwatch:6": for that long, in the background, samples the window list every 4 ms and
                        // prints each change in whether every stack panel is on screen and uncovered (any
                        // other window in front of it that overlaps where it draws), with each panel order,
                        // hide and fade made meanwhile (PANELTRACE). Later steps run alongside.
                        let seconds = Double(step.dropFirst(7)) ?? 5
                        StackPanelTrace.enabled = true
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        Task { @MainActor in
                            let end = ProcessInfo.processInfo.systemUptime + seconds
                            let top = NSScreen.screens.first?.frame.maxY ?? 0
                            var last: [String: String] = [:]
                            var samples = 0
                            while ProcessInfo.processInfo.systemUptime < end {
                                samples += 1
                                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                                for (zone, panel) in app.stackBar.debugWindows {
                                    let key = zone.keys.joined(separator: "+")
                                    let drawn = CGRect(x: panel.frame.minX, y: top - panel.frame.maxY,
                                                       width: panel.frame.width, height: panel.frame.height)
                                    let state: String
                                    if let index = list.firstIndex(where: { ($0[kCGWindowNumber as String] as? Int) == panel.number }) {
                                        let cover = list[..<index].first { info in
                                            (info[kCGWindowLayer as String] as? Int ?? 0) <= 0
                                                && (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05
                                                && (info[kCGWindowBounds as String] as? NSDictionary)
                                                    .flatMap { CGRect(dictionaryRepresentation: $0) }
                                                    .map { $0.intersection(drawn).width * $0.intersection(drawn).height
                                                           > drawn.width * drawn.height * 0.2 } == true
                                        }
                                        state = cover.map { "COVERED by \($0[kCGWindowOwnerName as String] ?? "?") #\($0[kCGWindowNumber as String] ?? "?")" } ?? "visible"
                                    } else {
                                        state = "MISSING from the window list"
                                    }
                                    if last[key] != state {
                                        print(String(format: "ZWATCH %.3f %@ %@", ProcessInfo.processInfo.systemUptime, key, state)); fflush(stdout)
                                        last[key] = state
                                    }
                                }
                                try? await Task.sleep(for: .milliseconds(4))
                            }
                            StackPanelTrace.enabled = false
                            print("ZWATCH end samples=\(samples)"); fflush(stdout)
                        }
                        continue
                    }
                    if step.hasPrefix("tabdrag:"), let display = app.layoutDisplay,
                       let screen = WindowDisplay.connected.first(where: { $0.id == display }) {
                        // "tabdrag:right:1:left": presses tab 1 of the stack in zone "right" ("u" is the first
                        // unselected tab) and drags it with real mouse events to the middle of zone "left",
                        // then lets go. Instead of a zone: "same" (the middle of its own zone), "nowhere"
                        // (the menu bar), "esc" (to the middle of the display's other half, Escape, then let go), "back"
                        // and "backout" (out to the other half and back onto the tab; and out again),
                        // "twitch" (10 pt, a click) and "inside" (200 pt down within the zone: a pill move). Tab
                        // "bg" presses the pill's leading padding, "edge" 6 pt in from its end without buttons (the
                        // end grip, over the first cell), "close" and "style" its buttons, instead of a
                        // tab. Target "click" lets go where it pressed. Target "line" lets go 6 pt inside the
                        // zone's first edge that is a line between zones (a free drop), "line40" 40 pt inside
                        // (past the band: its own zone, nothing happens).
                        let parts = step.split(separator: ":").map(String.init)
                        guard parts.count == 4 else { continue }
                        let zone = ZoneID(display: display, key: parts[1])
                        let top = NSScreen.screens.first?.frame.maxY ?? 0
                        let layout = app.displayLayouts.layout(for: display)
                        func middle(_ key: String) -> CGPoint? {
                            layout.region(ZoneID(display: display, key: key), in: screen.usableBounds)
                                .map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
                        }
                        let index = parts[2] == "u" ? app.stackBar.debugUnselectedTab(zone)
                            : ["bg": -1, "close": -2, "style": -3, "edge": -4][parts[2]] ?? Int(parts[2])
                        @MainActor func aim(_ index: Int) -> CGPoint? {
                            switch index {
                            case -1: app.stackBar.debugPillBackground(zone)
                            case -4: app.stackBar.debugPillEdge(zone)
                            case -2, -3: app.stackBar.debugPillButton(zone, close: index == -2)
                            default: app.stackBar.debugTabCenter(zone, index: index)
                            }
                        }
                        if let index, index <= -2, let pill = app.stackBar.debugPillBackground(zone) {
                            // The buttons show only on the expanded pill: hover it first.
                            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: pill.x + 6, y: top - pill.y),
                                    mouseButton: .left)?.post(tap: .cghidEventTap)
                            try? await Task.sleep(for: .milliseconds(500))
                        }
                        guard let index, let tab = aim(index),
                              let own = middle(parts[1]) else {
                            print("TABDRAG no tab \(parts[2]) in \(parts[1])"); fflush(stdout); continue
                        }
                        let source = CGEventSource(stateID: .hidSystemState)
                        func post(_ type: CGEventType, _ point: CGPoint) {
                            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                                .post(tap: .cghidEventTap)
                        }
                        let back = CGEvent(source: nil)?.location
                        // Hover first: a pill grows under the pointer, so aim again once it has.
                        var start = CGPoint(x: tab.x, y: top - tab.y)
                        post(.mouseMoved, start)
                        try? await Task.sleep(for: .milliseconds(500))
                        if let grown = aim(index) {
                            start = CGPoint(x: grown.x, y: top - grown.y)
                            post(.mouseMoved, start)
                            try? await Task.sleep(for: .milliseconds(150))
                        }
                        let otherHalf = CGPoint(x: own.x < screen.usableBounds.midX ? screen.usableBounds.maxX - 200
                                                    : screen.usableBounds.minX + 200, y: screen.usableBounds.midY)
                        let end: CGPoint
                        // "back" drags out to the display's other half and back onto the tab, then lets go;
                        // "backout" goes out, back, and out again before letting go.
                        var waypoints: [CGPoint] = []
                        switch parts[3] {
                        case "back": waypoints = [otherHalf]; end = start
                        case "backout": waypoints = [otherHalf, start]; end = otherHalf
                        case "same": end = own
                        case "nowhere": end = CGPoint(x: screen.bounds.midX, y: screen.bounds.minY + 4)
                        case "esc": end = otherHalf
                        case "twitch": end = CGPoint(x: start.x + 10, y: start.y)
                        case "click": end = start
                        case "inside": end = CGPoint(x: start.x - 80, y: start.y + 200)
                        case let target where target.hasPrefix("line"):
                            guard let point = Self.debugLinePoint(layout, key: parts[1], display: display, usable: screen.usableBounds,
                                                                  inset: CGFloat(Double(target.dropFirst(4)) ?? 6)) else {
                                print("TABDRAG no line beside \(parts[1])"); fflush(stdout); continue
                            }
                            end = point
                        default:
                            guard let target = middle(parts[3]) else { print("TABDRAG no zone \(parts[3])"); fflush(stdout); continue }
                            end = target
                        }
                        print(String(format: "CMD %.4f %@ from (%.0f,%.0f) to (%.0f,%.0f)", ProcessInfo.processInfo.systemUptime,
                                     step, start.x, start.y, end.x, end.y)); fflush(stdout)
                        if refusesPress(at: start) { if let back { CGWarpMouseCursorPosition(back) }; continue }
                        print("TABDRAG before press: " + app.stackBar.debugHoveringClose(zone)); fflush(stdout)
                        post(.leftMouseDown, start)
                        try? await Task.sleep(for: .milliseconds(120))
                        let steps = parts[3] == "twitch" ? 4 : parts[3] == "click" ? 0 : 40
                        var from = start
                        for (leg, to) in (waypoints + [end]).enumerated() {
                            for i in stride(from: 1, through: steps, by: 1) {
                                let t = CGFloat(i) / CGFloat(steps)
                                post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
                                try? await Task.sleep(for: .milliseconds(16))
                                if i == steps / 2 || i == steps {
                                    print("TABDRAG leg \(leg) at \(i)/\(steps) ghost=\(app.stackBar.lift.isActive) preview=\(app.showingDragPreview) outcome=\(app.stackBar.lift.debugOutcome)")
                                    fflush(stdout)
                                }
                            }
                            from = to
                            if !waypoints.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
                        }
                        try? await Task.sleep(for: .milliseconds(250))
                        if parts[3] == "esc" {
                            CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: true)?.post(tap: .cghidEventTap)
                            CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: false)?.post(tap: .cghidEventTap)
                            try? await Task.sleep(for: .milliseconds(150))
                            print("TABDRAG after Escape ghost=\(app.stackBar.lift.isActive) preview=\(app.showingDragPreview)")
                            fflush(stdout)
                        }
                        post(.leftMouseUp, end)
                        try? await Task.sleep(for: .milliseconds(150))
                        print("TABDRAG released ghost=\(app.stackBar.lift.isActive) preview=\(app.showingDragPreview)"); fflush(stdout)
                        if let back { CGWarpMouseCursorPosition(back) }
                        try? await Task.sleep(for: .milliseconds(900))
                        // Which window has the focus now (the test app's), and whether its app is in front.
                        var focused: AnyObject?
                        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute as CFString, &focused)
                        var title: AnyObject?
                        if let focused { AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXTitleAttribute as CFString, &title) }
                        print("TABDRAG focus front=\(NSWorkspace.shared.frontmostApplication?.processIdentifier == pid) window=\(title as? String ?? "none")")
                        fflush(stdout)
                        continue
                    }
                    if step.hasPrefix("touch:"), let display = app.layoutDisplay,
                       let screen = WindowDisplay.connected.first(where: { $0.id == display }) {
                        // What a finger does, through the entry points the touch gestures and buttons call:
                        // "touch:<zone>:tap" (on the pill or the tab bar), "touch:<zone>:app:<index>" (an app's
                        // button), "touch:<zone>:drag:<index|edge>:<dx>;<dy>" or ":drag:<index|edge>:zone:<key>"
                        // (a finger drag in 20 samples, positions in the panel as a gesture reports them),
                        // "touch:<zone>:mousemove" (a real mouse move 60 pt away), "touch:<zone>:state",
                        // "touch:<zone>:menu:<index>" (the long press), "touch:<zone>:rightclick:<index>" (a right-click
                        // as the panel passes it on), "touch:<zone>:hold:<index>" (both, 80 ms apart, as one finger
                        // held still can send). Run `menustub:<seconds>` first: menus then print instead of showing.
                        let parts = step.split(separator: ":").map(String.init)
                        guard parts.count >= 3 else { continue }
                        let zone = ZoneID(display: display, key: parts[1])
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        switch parts[2] {
                        case "drag" where parts.count >= 5:
                            let from = parts[3] == "edge" ? app.stackBar.debugPillEdge(zone)
                                : Int(parts[3]).flatMap { app.stackBar.debugTabCenter(zone, index: $0) }
                            var to: CGPoint?
                            if parts[4].hasPrefix("line"),
                               let point = Self.debugLinePoint(app.displayLayouts.layout(for: display), key: parts[1], display: display,
                                                               usable: screen.usableBounds, inset: CGFloat(Double(parts[4].dropFirst(4)) ?? 6)) {
                                // "touch:<zone>:drag:<index>:line[<inset>]": to the zone's first line between zones.
                                to = CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
                            } else if parts[4] == "zone", parts.count >= 6,
                               let region = app.displayLayouts.layout(for: display)
                                .region(ZoneID(display: display, key: parts[5]), in: screen.usableBounds) {
                                let frame = WindowDisplay.appKitFrame(region.frame)
                                to = CGPoint(x: frame.midX, y: frame.midY)
                            } else if let from {
                                let d = parts[4].split(separator: ";").compactMap { Double($0) }
                                if d.count == 2 { to = CGPoint(x: from.x + d[0], y: from.y - d[1]) }
                            }
                            guard let from, let to, let start = app.stackBar.debugPanelPoint(zone, from) else {
                                print("TOUCH no drag \(parts[3])"); fflush(stdout); continue
                            }
                            for i in 1...20 {
                                let t = CGFloat(i) / 20
                                let at = CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
                                app.stackBar.debugTouchDrag(zone, .changed, start: start, screen: at)
                                try? await Task.sleep(for: .milliseconds(20))
                                if i % 4 == 0, i < 20, app.stackBar.lift.isActive {
                                    let top = NSScreen.screens.first?.frame.maxY ?? 0
                                    print("TOUCH drag step \(i)/20 at \(Int(at.x)),\(Int(top - at.y)) outcome=\(app.stackBar.lift.debugOutcome)"); fflush(stdout)
                                }
                            }
                            try? await Task.sleep(for: .milliseconds(200))
                            print("TOUCH drag before lift-off outcome=\(app.stackBar.lift.debugOutcome) preview=\(app.showingDragPreview)"); fflush(stdout)
                            app.stackBar.debugTouchDrag(zone, .ended, start: start, screen: to)
                            try? await Task.sleep(for: .milliseconds(500))
                        case "mousemove":
                            let at = CGEvent(source: nil)?.location ?? .zero
                            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: at.x + 60, y: at.y),
                                    mouseButton: .left)?.post(tap: .cghidEventTap)
                            try? await Task.sleep(for: .milliseconds(400))
                        case "tap", "app", "state", "menu", "rightclick":
                            _ = app.stackBar.debugTouch(zone, parts.count >= 4 ? "\(parts[2]):\(parts[3])" : parts[2])
                            try? await Task.sleep(for: .milliseconds(450))
                        case "hold" where parts.count >= 4:
                            _ = app.stackBar.debugTouch(zone, "menu:\(parts[3])")
                            try? await Task.sleep(for: .milliseconds(80))
                            _ = app.stackBar.debugTouch(zone, "rightclick:\(parts[3])")
                            try? await Task.sleep(for: .milliseconds(450))
                        case "apps" where parts.count >= 4:
                            // "touch:<zone>:apps:3/0/3": taps on those apps 0.5 s apart, as chained finger taps land.
                            for index in parts[3].split(separator: "/") {
                                print(app.stackBar.debugTouch(zone, "app:\(index)") ?? ""); fflush(stdout)
                                try? await Task.sleep(for: .milliseconds(500))
                            }
                        default:
                            break
                        }
                        print(app.stackBar.debugTouch(zone, "state") ?? "TOUCH no stack in \(parts[1])"); fflush(stdout)
                        continue
                    }
                    if step.hasPrefix("clickbeside:"), let display = app.layoutDisplay {
                        // "clickbeside:right": a real click 10 pt left of the collapsed pill in zone "right" (inside
                        // its panel, outside the pill), with no move onto it first, as a finger's tap lands. It must
                        // reach the window behind: prints the app in front afterwards.
                        let zone = ZoneID(display: display, key: String(step.dropFirst(12)))
                        let top = NSScreen.screens.first?.frame.maxY ?? 0
                        let back = CGEvent(source: nil)?.location
                        // The pointer goes elsewhere first, so the pill is collapsed and lets clicks through.
                        let away = app.displayLayouts.layout(for: display).zones.first { $0.id != zone.keys.first }
                            .flatMap { other in WindowDisplay.connected.first(where: { $0.id == display }).flatMap {
                                app.displayLayouts.layout(for: display).region(ZoneID(display: display, key: other.id), in: $0.usableBounds)?.frame } }
                        if let away {
                            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: away.midX, y: away.midY),
                                    mouseButton: .left)?.post(tap: .cghidEventTap)
                            try? await Task.sleep(for: .milliseconds(800))
                        }
                        guard let pill = app.stackBar.debugPillBackground(zone) else {
                            print("CLICKBESIDE no collapsed pill in \(zone.keys.joined())"); fflush(stdout); continue
                        }
                        let point = CGPoint(x: pill.x - 12, y: top - pill.y)
                        print(String(format: "CMD %.4f %@ at (%.0f,%.0f)", ProcessInfo.processInfo.systemUptime, step, point.x, point.y)); fflush(stdout)
                        if refusesPress(at: point) { continue }
                        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
                            try? await Task.sleep(for: .milliseconds(60))
                        }
                        try? await Task.sleep(for: .milliseconds(400))
                        print("CLICKBESIDE front=\(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0) (test apps \(testPIDs.map(String.init).joined(separator: ",")))"); fflush(stdout)
                        if let back { CGWarpMouseCursorPosition(back) }
                        continue
                    }
                    if step.hasPrefix("titledrag:"), let display = app.layoutDisplay,
                       let screen = WindowDisplay.connected.first(where: { $0.id == display }) {
                        // "titledrag:B-4:left": drags the test app's window with that title by its title bar to the
                        // middle of zone "left" with real mouse events that carry Shift (no key is pressed), and
                        // lets go there: title-bar snapping.
                        let parts = step.split(separator: ":").map(String.init)
                        guard parts.count == 3,
                              let target = app.displayLayouts.layout(for: display)
                                .region(ZoneID(display: display, key: parts[2]), in: screen.usableBounds)?.frame else { continue }
                        var value: CFTypeRef?
                        let element = AXUIElementCreateApplication(pid)
                        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
                              let list = value as? [AXUIElement],
                              let window = list.first(where: { window in
                                  var title: CFTypeRef?
                                  return AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title) == .success
                                      && title as? String == parts[1]
                              }) else { print("TITLEDRAG no window \(parts[1])"); fflush(stdout); continue }
                        var position: CFTypeRef?, size: CFTypeRef?
                        var origin = CGPoint.zero, dimensions = CGSize.zero
                        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
                              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
                              AXValueGetValue(position as! AXValue, .cgPoint, &origin),
                              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { continue }
                        let from = CGPoint(x: origin.x + min(160, dimensions.width / 2), y: origin.y + 12)
                        let to = CGPoint(x: target.midX, y: target.midY)
                        let back = CGEvent(source: nil)?.location
                        print(String(format: "CMD %.4f %@ from (%.0f,%.0f) to (%.0f,%.0f)", ProcessInfo.processInfo.systemUptime, step,
                                     from.x, from.y, to.x, to.y)); fflush(stdout)
                        if refusesPress(at: from) { continue }
                        let source = CGEventSource(stateID: .hidSystemState)
                        func post(_ type: CGEventType, _ point: CGPoint, shift: Bool) {
                            let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
                            if shift { event?.flags = .maskShift }
                            event?.post(tap: .cghidEventTap)
                        }
                        post(.mouseMoved, from, shift: false)
                        try? await Task.sleep(for: .milliseconds(150))
                        post(.leftMouseDown, from, shift: true)
                        try? await Task.sleep(for: .milliseconds(250))
                        for i in 1...30 {
                            let t = CGFloat(i) / 30
                            post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t), shift: true)
                            try? await Task.sleep(for: .milliseconds(25))
                        }
                        try? await Task.sleep(for: .milliseconds(400))
                        post(.leftMouseUp, to, shift: true)
                        try? await Task.sleep(for: .milliseconds(150))
                        if let back { CGWarpMouseCursorPosition(back) }
                        try? await Task.sleep(for: .milliseconds(800))
                        continue
                    }
                    if step.hasPrefix("drag:") || step.hasPrefix("chorddrag:") {
                        // "drag:x1;y1;x2;y2": a real mouse drag (files in Finder, say); the pointer goes back.
                        // "chorddrag:…" holds ⌥⌘ on every event, the default move-from-anywhere chord.
                        let chord = step.hasPrefix("chorddrag:")
                        let n = step.dropFirst(chord ? 10 : 5).split(separator: ";").compactMap { Double($0) }
                        guard n.count == 4 else { continue }
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        let from = CGPoint(x: n[0], y: n[1]), to = CGPoint(x: n[2], y: n[3])
                        let back = CGEvent(source: nil)?.location
                        let source = CGEventSource(stateID: .hidSystemState)
                        func post(_ type: CGEventType, _ point: CGPoint) {
                            let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
                            if chord { event?.flags = [.maskAlternate, .maskCommand] }
                            event?.post(tap: .cghidEventTap)
                        }
                        if refusesPress(at: from) { continue }
                        post(.mouseMoved, from)
                        try? await Task.sleep(for: .milliseconds(100))
                        post(.leftMouseDown, from)
                        try? await Task.sleep(for: .milliseconds(200))
                        for i in 1...30 {
                            let t = CGFloat(i) / 30
                            post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
                            try? await Task.sleep(for: .milliseconds(20))
                        }
                        try? await Task.sleep(for: .milliseconds(300))
                        post(.leftMouseUp, to)
                        try? await Task.sleep(for: .milliseconds(100))
                        if let back { CGWarpMouseCursorPosition(back) }
                        try? await Task.sleep(for: .milliseconds(400))
                        continue
                    }
                    if step.hasPrefix("appmove:") {
                        // "appmove:x;y": the app moves its own parked window there (as Finder or an Electron app
                        // might), without Multisway.
                        let n = step.dropFirst(8).split(separator: ";").compactMap { Double($0) }
                        guard n.count == 2 else { continue }
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        let bounds = WindowDisplay.connected.map(\.bounds)
                        var value: CFTypeRef?
                        let element = AXUIElementCreateApplication(pid)
                        if AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
                           let list = value as? [AXUIElement] {
                            for window in list {
                                var position: CFTypeRef?, size: CFTypeRef?
                                var point = CGPoint.zero, dimensions = CGSize.zero
                                guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
                                      AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
                                      AXValueGetValue(position as! AXValue, .cgPoint, &point),
                                      AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
                                      StackParking.isParked(CGRect(origin: point, size: dimensions), displays: bounds) else { continue }
                                var target = CGPoint(x: n[0], y: n[1])
                                if let moved = AXValueCreate(.cgPoint, &target) {
                                    _ = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, moved)
                                }
                                break
                            }
                        }
                        try? await Task.sleep(for: .milliseconds(500))
                        continue
                    }
                    if step.hasPrefix("minimize:") || step.hasPrefix("unminimize:") || step.hasPrefix("closewin:") {
                        // "minimize:X-1" / "unminimize:X-1": the window with that title is minimized to the Dock or
                        // brought back, from outside Multisway (as its yellow button or the Dock would).
                        // "closewin:X-1" presses its close button.
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        let minimize = step.hasPrefix("minimize:"), close = step.hasPrefix("closewin:")
                        let title = String(step.drop(while: { $0 != ":" }).dropFirst())
                        var value: CFTypeRef?
                        if AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
                           let window = (value as? [AXUIElement])?.first(where: { item in
                               var name: CFTypeRef?
                               return AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &name) == .success
                                   && (name as? String) == title
                           }) {
                            if close {
                                var button: CFTypeRef?
                                if AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &button) == .success, let button {
                                    _ = AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
                                }
                            } else {
                                _ = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString,
                                                                 (minimize ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef)
                            }
                        }
                        try? await Task.sleep(for: .milliseconds(400))
                        continue
                    }
                    if step == "hideapp" || step == "unhideapp" {
                        // The app is hidden (⌘H) or shown again, from outside Multisway.
                        print(String(format: "CMD %.4f %@ %d", ProcessInfo.processInfo.systemUptime, step, pid)); fflush(stdout)
                        if step == "hideapp" { NSRunningApplication(processIdentifier: pid)?.hide() }
                        else { NSRunningApplication(processIdentifier: pid)?.unhide() }
                        try? await Task.sleep(for: .milliseconds(400))
                        continue
                    }
                    if step.hasPrefix("axfocus:") {
                        // "axfocus:X-2": focuses that window from outside Multisway (as App Exposé or the app's
                        // Window menu would): makes it main and focused, raises it and activates its app.
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        let title = String(step.dropFirst(8))
                        let element = AXUIElementCreateApplication(pid)
                        var value: CFTypeRef?
                        if AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
                           let list = value as? [AXUIElement],
                           let window = list.first(where: { item in
                               var name: CFTypeRef?
                               guard AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &name) == .success,
                                     let actual = name as? String else { return false }
                               // "E-2*": a title that starts with E-2.
                               return title.hasSuffix("*") ? actual.hasPrefix(String(title.dropLast())) : actual == title
                           }) {
                            _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                            _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                            NSRunningApplication(processIdentifier: pid)?.activate(options: [])
                            _ = AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                        }
                        try? await Task.sleep(for: .milliseconds(400))
                        continue
                    }
                    if step.hasPrefix("display:"), let index = Int(step.dropFirst(8)), WindowDisplay.connected.indices.contains(index) {
                        // "display:2": the zone steps that follow (snaptitle, tabdrag and the others) work on that
                        // connected display, so a test can run on a display the user isn't working on.
                        app.layoutDisplayID = WindowDisplay.connected[index].id
                        print("DISPLAY \(index) \(WindowDisplay.name(of: WindowDisplay.connected[index].id)) usable \(WindowDisplay.connected[index].usableBounds)"); fflush(stdout)
                        continue
                    }
                    if step == "catcher" || step.hasPrefix("catcher:") {
                        // "catcher": the state of the layer for taps elsewhere. "catcher:tap:x;y": a finger's tap on
                        // it at that point (global, top-left origin), down and up 120 ms apart, through the entries
                        // the layer's gesture calls; "catcher:tap:pill;<zone>" where that zone's collapsed pill is.
                        // "catcher:down:x;y" and "catcher:up" are the two halves, to look at the state in between.
                        let top = NSScreen.screens.first?.frame.maxY ?? 0
                        let verb = step.split(separator: ":").dropFirst().first.map(String.init) ?? ""
                        let target = step.split(separator: ":").dropFirst(2).joined(separator: ":")
                        var point: CGPoint?
                        if target.hasPrefix("pill;"), let display = app.layoutDisplay {
                            point = app.stackBar.debugPillBackground(ZoneID(display: display, key: String(target.dropFirst(5))))
                        } else if case let parts = target.split(separator: ";").compactMap({ Double($0) }), parts.count == 2 {
                            point = CGPoint(x: parts[0], y: top - parts[1])
                        }
                        if !verb.isEmpty { print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)) }
                        if verb == "tap" || verb == "down", let point {
                            app.stackBar.debugCatcherDown(at: point)
                            try? await Task.sleep(for: .milliseconds(120))
                            if verb == "down" { print(app.stackBar.debugCatcher) }
                        }
                        if verb == "tap" || verb == "up" {
                            app.stackBar.debugCatcherUp()
                            try? await Task.sleep(for: .milliseconds(150))
                        }
                        print(app.stackBar.debugCatcher); fflush(stdout)
                        continue
                    }
                    if step.hasPrefix("choosethen:") {
                        // "choosethen:X-1:X-2:40[:80]": a tab click on X-1; 40 ms later the app's focus goes to its
                        // window X-2 from outside Multisway, as an app passing over the window it used last would
                        // do; with a fourth part, back to X-1 that many ms after that.
                        let parts = step.split(separator: ":").map(String.init)
                        guard parts.count >= 4, let wait = Int(parts[3]) else { continue }
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        @MainActor func focusFromOutside(_ title: String) {
                            var value: CFTypeRef?
                            guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
                                  let window = (value as? [AXUIElement])?.first(where: { item in
                                      var name: CFTypeRef?
                                      return AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &name) == .success
                                          && (name as? String) == title
                                  }) else { return }
                            _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                            _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                            _ = AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                        }
                        // "choosethen:500;600:X-2:200": a real click at that point instead of the tab click.
                        let point = parts[1].split(separator: ";").compactMap { Double($0) }
                        if point.count == 2 {
                            let at = CGPoint(x: point[0], y: point[1])
                            let pointer = CGEvent(source: nil)?.location
                            if refusesPress(at: at) { continue }
                            // The same press as the "click:" step (60 ms down), so the two can be compared.
                            for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: .left)?.post(tap: .cghidEventTap)
                                try? await Task.sleep(for: .milliseconds(60))
                            }
                            if let pointer { CGWarpMouseCursorPosition(pointer) }
                            print("CHOOSETHEN clicked; in front: \(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)"); fflush(stdout)
                        } else {
                            app.windows.debugChooseTab(pid: pid, title: parts[1], origin: NSWorkspace.shared.frontmostApplication?.processIdentifier)
                        }
                        try? await Task.sleep(for: .milliseconds(wait))
                        focusFromOutside(parts[2])
                        if parts.count >= 5, let back = Int(parts[4]), point.count != 2 {
                            try? await Task.sleep(for: .milliseconds(back))
                            focusFromOutside(parts[1])
                        }
                        try? await Task.sleep(for: .milliseconds(700))
                        continue
                    }
                    if step.hasPrefix("axswitch:") {
                        // "axswitch:rmfa:X-1": brings that window forward from outside Multisway with the calls in that
                        // order (r raise, m main, f focused, a activate its app, w wait 30 ms), to compare what its app
                        // focuses on the way.
                        let parts = step.split(separator: ":").map(String.init)
                        guard parts.count == 3 else { continue }
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        let element = AXUIElementCreateApplication(pid)
                        var value: CFTypeRef?
                        if AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
                           let list = value as? [AXUIElement],
                           let window = list.first(where: { item in
                               var name: CFTypeRef?
                               return AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &name) == .success
                                   && (name as? String) == parts[2]
                           }) {
                            for call in parts[1] {
                                switch call {
                                case "r": _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                                case "m": _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                                case "f": _ = AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                                case "a": NSRunningApplication(processIdentifier: pid)?.activate(options: [])
                                case "w": try? await Task.sleep(for: .milliseconds(30))
                                default: break
                                }
                            }
                        }
                        try? await Task.sleep(for: .milliseconds(400))
                        continue
                    }
                    if step.hasPrefix("choosetab:") {
                        // "choosetab:X-1": clicks the tab of the app's window with that title (the tab click path).
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                        app.windows.debugChooseTab(pid: pid, title: String(step.dropFirst(10)), origin: NSWorkspace.shared.frontmostApplication?.processIdentifier)
                        try? await Task.sleep(for: .milliseconds(400))
                        continue
                    }
                    if step.hasPrefix("playing:") {
                        // "playing:6": for that long, every change in which apps' tabs show the sound badge.
                        let end = ProcessInfo.processInfo.systemUptime + (Double(step.dropFirst(8)) ?? 1)
                        var last: [pid_t]?
                        while ProcessInfo.processInfo.systemUptime < end {
                            let now = app.stackBar.debugPlaying
                            if now != last {
                                print(String(format: "PLAYING %.2f %@", ProcessInfo.processInfo.systemUptime,
                                             now.map(String.init).joined(separator: ","))); fflush(stdout)
                                last = now
                            }
                            try? await Task.sleep(for: .milliseconds(50))
                        }
                        continue
                    }
                    if step.hasPrefix("order:") {
                        // "order:5": every half second for that long, the front-to-back order of the test apps' windows
                        // (pid@x), the front app, and each stack's selection.
                        let seconds = Double(step.dropFirst(6)) ?? 1
                        let pids = Set([pid, ProcessInfo.processInfo.processIdentifier]
                                       + ["MultiswayDebugPID2", "MultiswayDebugPID3"].map { pid_t(defaults.integer(forKey: $0)) })
                        let end = ProcessInfo.processInfo.systemUptime + seconds
                        var last = ""
                        while ProcessInfo.processInfo.systemUptime < end {
                            let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                                as? [[String: Any]] ?? []).compactMap { info -> String? in
                                    guard (info[kCGWindowLayer as String] as? Int) == 0,
                                          let owner = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(owner),
                                          let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                                          let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
                                    if owner == ProcessInfo.processInfo.processIdentifier { return "TABS@\(Int(frame.minX))" }
                                    return "\(owner)@\(Int(frame.minX))w\(Int(frame.width))"
                                }
                            let selections: [String] = await withCheckedContinuation { done in
                                app.windows.debugSelections { done.resume(returning: $0) }
                            }
                            let line = "front-to-back \(list.joined(separator: " ")) | active \(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0) | \(selections.joined(separator: " "))"
                            if line != last {
                                print(String(format: "ORDER %.2f %@", ProcessInfo.processInfo.systemUptime, line)); fflush(stdout)
                                last = line
                            }
                            try? await Task.sleep(for: .milliseconds(100))
                        }
                        continue
                    }
                    if step == "seams" {
                        app.windows.debugSeams { lines in
                            for line in lines { print(line) }
                            fflush(stdout)
                        }
                        continue
                    }
                    if step.hasPrefix("divider:"), let display = app.layoutDisplay,
                       let bounds = WindowDisplay.connected.first(where: { $0.id == display })?.usableBounds {
                        // "divider:main:0.55" drags that divider to the fraction in small steps, as the grip does.
                        // "divider:main:0.55:0.004:100:1500": steps of 0.004, 100 ms apart, and a 1.5 s rest
                        // (the button still down) before the release.
                        let parts = step.split(separator: ":").map(String.init)
                        guard parts.count >= 3, let target = Double(parts[2]),
                              let divider = app.selectedLayout.geometry(in: bounds).dividers.first(where: { parts[1] == "~" ? $0.id.count > 20 : $0.id.hasPrefix(parts[1]) }),
                              var fraction = Optional(divider.fraction)
                        else { continue }
                        print(String(format: "CMD %.4f %@ from %.4f", ProcessInfo.processInfo.systemUptime, step, fraction)); fflush(stdout)
                        var accepted: Double?
                        var times: [Double] = [], short = 0
                        let stepSize = parts.count > 3 ? (Double(parts[3]) ?? 0.004) : 0.004
                        let pause = parts.count > 4 ? (Int(parts[4]) ?? 12) : 12
                        let rest = parts.count > 5 ? (Int(parts[5]) ?? 0) : 0
                        while abs(target - fraction) > 0.0005 {
                            fraction += max(-stepSize, min(stepSize, target - fraction))
                            let requested = fraction
                            let began = ProcessInfo.processInfo.systemUptime
                            accepted = await withCheckedContinuation { (done: CheckedContinuation<Double?, Never>) in
                                app.resizeLayout(display: display, divider: divider.id, to: requested) { done.resume(returning: $0) }
                            }
                            times.append((ProcessInfo.processInfo.systemUptime - began) * 1000)
                            if let accepted, abs(accepted - requested) > 0.001 { short += 1; fraction = accepted }
                            if short > 40 { break }
                            try? await Task.sleep(for: .milliseconds(pause))
                        }
                        if rest > 0 { try? await Task.sleep(for: .milliseconds(rest)) }
                        // As when the grip is released: windows the drag left behind are fitted.
                        app.finishLayoutDrag()
                        let sorted = times.sorted()
                        print(String(format: "DIVIDER ended at %.4f (uptime %.4f); %d steps, %d short; step ms median %.0f, p90 %.0f, max %.0f",
                                     accepted ?? -1, ProcessInfo.processInfo.systemUptime, times.count, short, sorted.isEmpty ? 0 : sorted[sorted.count / 2],
                                     sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, sorted.count * 9 / 10)], sorted.last ?? 0)); fflush(stdout)
                        continue
                    }
                    if step == "quit" {
                        // A normal quit, so the stacks are saved the way they are when the user quits.
                        print(String(format: "CMD %.4f quit", ProcessInfo.processInfo.systemUptime)); fflush(stdout)
                        NSApp.terminate(nil)
                        continue
                    }
                    if step == "frames" {
                        app.windows.debugFrames { lines in
                            for line in lines + app.stackBar.debugPanels { print(line) }
                            fflush(stdout)
                        }
                        continue
                    }
                    let command: WindowCommand?
                    switch step {
                    case "next": command = .cycle(.next)
                    case "prev": command = .cycle(.previous)
                    case "left", "right", "up", "down": command = .move(MoveDirection(rawValue: step)!)
                    case "max": command = .maximize
                    case "restore": command = .restore
                    default: command = step.hasPrefix("snap") ? Int(step.dropFirst(4)).map { .snapSlot($0 - 1) } : nil
                    }
                    print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
                    if let command {
                        app.windows.perform(command, pid: pid, menuToken: nil,
                                            layout: app.displayLayouts, displays: WindowDisplay.connected)
                    }
                }
                try? await Task.sleep(for: .seconds(1.2))
                print("SCRIPT end"); fflush(stdout)
            }
            return
        }
        let zone = defaults.integer(forKey: "MultiswayDebugSnapZone")
        let pid = pid_t(defaults.integer(forKey: "MultiswayDebugPID"))
        guard zone > 0, pid > 0 else { return }
        let delay = defaults.object(forKey: "MultiswayDebugDelay") as? Double ?? 3
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            app.windows.perform(.snapSlot(zone - 1), pid: pid, menuToken: nil,
                                layout: app.displayLayouts, displays: WindowDisplay.connected)
        }
    }
    private static var memoryCheck: Bool { UserDefaults.standard.bool(forKey: "MultiswayMemoryCheck") }

    static func run(app: MultiswayApp, directory: String) {
        Task { @MainActor in
            let folder = URL(fileURLWithPath: directory, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var report = ["launch: \(footprint())"]
            if memoryCheck {
                // Open and close each window several times. A leak grows every cycle; framework caches
                // (fonts, SwiftUI, Core Animation) are paid once and then plateau.
                await cycle("Settings", into: &report) {
                    let model = SettingsModel()
                    model.layouts = app.layouts.layouts
                    model.currentLayoutID = app.selectedLayout.id
                    return AnyView(SettingsView(model: model, shortcuts: app.settings, actions: SettingsActions()))
                }
                await cycle("Welcome", into: &report) {
                    AnyView(OnboardingView(layouts: WindowLayout.presets, currentLayout: app.selectedLayout.id,
                                           shortcuts: app.settings, chooseLayout: { _ in }, finish: {}))
                }
                await cycle("Layout editor", into: &report) {
                    AnyView(LayoutEditor(layouts: app.layouts.layouts, initial: .threeZones,
                                         canvasFrame: CGRect(x: 0, y: 0, width: 1200, height: 720),
                                         shortcuts: app.settings, display: "a", save: { _ in }, cancel: {}))
                }
                try? report.joined(separator: "\n").write(to: folder.appendingPathComponent("memory-cycles.txt"),
                                                           atomically: true, encoding: .utf8)
                exit(0)
            }
            let model = SettingsModel()
            model.layouts = app.layouts.layouts
            model.currentLayoutID = app.selectedLayout.id
            model.displays = [DisplayChoice(id: "a", name: "1. Built-in Display"), DisplayChoice(id: "b", name: "2. Studio Display")]
            model.displayID = "a"
            model.screenLayouts = WindowDisplay.connected.map { app.displayLayouts.layout(for: $0.id) }
                .map { ScreenLayout(name: $0.name, zoneCount: $0.zones.count) }
            if UserDefaults.standard.bool(forKey: "MultiswaySnapshotZoneMarks") {
                // The Zones shortcuts with the stored shortcuts and set layouts on screen: the displays now
                // connected, one 2-zone display, a 2-zone and a 4-zone display, and two different small layouts.
                let wideLeft = ScreenLayout(name: "Wide Left / Narrow Right", zoneCount: 2)
                let cases: [(String, [ScreenLayout])] = [
                    ("connected", model.screenLayouts),
                    ("one-2-zone", [wideLeft]),
                    ("2-and-4-zone", [wideLeft, ScreenLayout(name: "Narrow Left / Wide Right", zoneCount: 4)]),
                    ("2-and-3-zone", [wideLeft, ScreenLayout(name: "Three Columns", zoneCount: 3)]),
                ]
                model.pane = .shortcuts
                for (name, layouts) in cases {
                    model.screenLayouts = layouts
                    report.append("\(name): zone counts \(layouts.map(\.zoneCount)), shortcuts \(app.settings.zones.keys.sorted())")
                    await snapshot(SettingsView(model: model, shortcuts: app.settings, actions: SettingsActions()),
                                   size: CGSize(width: SettingsView.windowSize.width, height: 1100), titled: false,
                                   report: &report, to: folder.appendingPathComponent("zone-marks-\(name).png"))
                }
                try? report.joined(separator: "\n").write(to: folder.appendingPathComponent("zone-marks.txt"),
                                                           atomically: true, encoding: .utf8)
                exit(0)
            }
            for pane in SettingsPane.allCases {
                model.pane = pane
                await snapshot(SettingsView(model: model, shortcuts: app.settings, actions: SettingsActions()),
                               size: SettingsView.windowSize, titled: true, report: &report,
                               to: folder.appendingPathComponent("settings-\(pane.rawValue).png"))
            }
            // The long panes in full, to check sections below the fold (not a real window size).
            for pane in [SettingsPane.movement, .shortcuts, .stacks, .general, .appearance, .permissions] {
                model.pane = pane
                await snapshot(SettingsView(model: model, shortcuts: app.settings, actions: SettingsActions()),
                               size: CGSize(width: SettingsView.windowSize.width, height: 2000), titled: false,
                               report: &report, to: folder.appendingPathComponent("settings-\(pane.rawValue)-full.png"))
            }
            report.append("after Settings (8 panes) closed: \(footprint())")
            let presets = app.layouts.layouts.filter { LayoutLibrary.isPreset($0.id) }
            for page in OnboardingView.Page.allCases {
                let view = OnboardingView(layouts: presets, currentLayout: app.selectedLayout.id, shortcuts: app.settings,
                                          startingAt: page, chooseLayout: { _ in }, finish: {})
                await snapshot(view, size: OnboardingView.windowSize, titled: true, report: &report,
                               to: folder.appendingPathComponent("welcome-\(page.rawValue + 1)-\(page).png"))
                if page == .tour {
                    // The tour at several moments of its script: dragging, snapped, stacking, switching,
                    // resizing with the divider, the switch button, the tab bar, a tab clicked.
                    for moment in [1.5, 3.4, 6.1, 8.2, 10.9, 11.7, 12.6, 13.4, 14.3] {
                        await snapshot(view, size: OnboardingView.windowSize, delay: moment, titled: true, report: &report,
                                       to: folder.appendingPathComponent("welcome-2-tour-at-\(moment)s.png"))
                    }
                }
            }
            report.append("after welcome screen closed: \(footprint())")
            let canvas = CGRect(x: 0, y: 0, width: 1200, height: 720)
            for layout in [WindowLayout.threeZones, .fullScreen] {
                let editor = LayoutEditor(layouts: app.layouts.layouts, initial: layout, canvasFrame: canvas,
                                          shortcuts: app.settings,
                                          displays: [DisplayChoice(id: "a", name: "1. Built-in Display"),
                                                     DisplayChoice(id: "b", name: "2. Studio Display")],
                                          display: "a", save: { _ in }, cancel: {})
                await snapshot(editor, size: canvas.size, titled: false, report: &report,
                               to: folder.appendingPathComponent("editor-\(layout.id).png"))
            }
            report.append("after layout editor closed: \(footprint())")
            for kind in StackBarPreview.Kind.allCases {
                let preview = StackBarPreview.view(kind)
                await snapshot(preview.view, size: preview.size, titled: false, report: &report,
                               to: folder.appendingPathComponent("stack-\(kind.rawValue).png"))
            }
            for position in StackPillPlacement.Position.allCases {
                let bar = StackBarPreview.tabBar(aligned: position)
                await snapshot(bar.view, size: bar.size, titled: false, report: &report,
                               to: folder.appendingPathComponent("stack-tab-bar-labels-\(position.rawValue).png"))
                let pill = StackBarPreview.pill(at: position)
                await snapshot(pill.view, size: pill.size, titled: false, report: &report,
                               to: folder.appendingPathComponent("stack-pill-position-\(position.rawValue).png"))
            }
            try? await Task.sleep(for: .seconds(1))
            report.append("idle again: \(footprint())")
            let problems = report.filter { $0.hasPrefix("CONTENT OVERFLOW") || $0.hasPrefix("SIZE MISMATCH") }
            report.append(problems.isEmpty ? "layout: every window matches its content" : "layout: \(problems.count) PROBLEM(S)")
            try? report.joined(separator: "\n").write(to: folder.appendingPathComponent("memory.txt"), atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    private static func cycle(_ name: String, into report: inout [String], _ make: () -> AnyView) async {
        for round in 1...4 {
            let window = MultiswayApp.hostedWindow(size: SettingsView.windowSize, title: name, rootView: make())
            window.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
            window.orderFrontRegardless()
            try? await Task.sleep(for: .seconds(1.5))
            let open = footprint()
            window.close()
            window.contentView = nil
            try? await Task.sleep(for: .seconds(2))
            report.append("\(name) #\(round): open \(open) → closed \(footprint())")
        }
    }

    /// Renders `view` in a window placed far outside every display, so it is never visible.
    /// `titled` builds the window exactly as the app does (transparent title bar, content filling the
    /// window) and reports its size, which catches content that is taller than its window.
    private static func snapshot<Content: View>(_ view: Content, size: CGSize, delay: Double = 0.7, titled: Bool,
                                                report: inout [String], to url: URL) async {
        // What the content asks for when offered exactly the window's size. Anything larger is laid
        // out past the window's edges (this is how the welcome screen once lost its footer).
        let wanted = NSHostingController(rootView: view).sizeThatFits(in: size)
        if wanted.width > size.width + 0.5 || wanted.height > size.height + 0.5 {
            report.append("CONTENT OVERFLOW \(url.lastPathComponent): content wants \(wanted) in a \(size) window")
        }
        let window: NSWindow
        if titled {
            window = MultiswayApp.hostedWindow(size: size, title: url.lastPathComponent, rootView: view)
        } else {
            window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: size)
            window.contentView = host
        }
        // Follow the app's Appearance setting (pass -appAppearance light for readable captures: in dark
        // mode cacheDisplay drops the grouped form's background but keeps its white text).
        window.appearance = AppAppearance.current.native
        window.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(delay))
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        if titled, window.frame.size != size || content.frame.size != size {
            report.append("SIZE MISMATCH \(url.lastPathComponent): window \(window.frame.size), content \(content.frame.size), expected \(size)")
        }
        if let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
        window.contentView = nil
        window.close()
    }

    /// True while a scripted test runs, so it can change layouts without touching saved settings.
    static var persistenceDisabled = false

    /// Scripted divider drag on real windows, for measuring linked resizing:
    ///
    ///     -MultiswayDebugNoPersist YES -MultiswayDebugLayout equal-halves \
    ///     -MultiswayDebugSnapPIDs 111,222 -MultiswayDebugSweep 0.70,0.30,0.50
    ///
    /// Snaps each app's focused window to zones 1, 2, …, then moves the layout's first divider towards
    /// each fraction in small steps through `resizeLayout`, the path a real drag takes. Prints
    /// `REQ`/`ACK` lines with timestamps.
    private static func scheduleSweep(app: MultiswayApp) {
        let defaults = UserDefaults.standard
        let pids = (defaults.string(forKey: "MultiswayDebugSnapPIDs") ?? "").split(separator: ",").compactMap { pid_t($0) }
        let targets = (defaults.string(forKey: "MultiswayDebugSweep") ?? "").split(separator: ",").compactMap { Double($0) }
        if let stack = defaults.string(forKey: "MultiswayDebugStackPIDs") {
            // Snap several apps' windows into zone 1 as one stack, then report twice a second whether
            // that stack counts as on top (what decides if a background stack shows its tabs).
            let members = stack.split(separator: ",").compactMap { pid_t($0) }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if let layout = defaults.string(forKey: "MultiswayDebugLayout") { app.chooseLayout(layout) }
                for pid in members {
                    try? await Task.sleep(for: .seconds(0.9))
                    app.windows.perform(.snapSlot(0), pid: pid, menuToken: nil,
                                        layout: app.displayLayouts, displays: WindowDisplay.connected)
                }
                for _ in 0..<14 {
                    try? await Task.sleep(for: .seconds(0.5))
                    app.windows.stacksOnScreen { zones in
                        print(String(format: "EXPOSED %.2f %d", ProcessInfo.processInfo.systemUptime, zones.count))
                        fflush(stdout)
                    }
                }
            }
            return
        }
        guard !pids.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            if let layout = defaults.string(forKey: "MultiswayDebugLayout") { app.chooseLayout(layout) }
            for (index, pid) in pids.enumerated() {
                try? await Task.sleep(for: .seconds(0.9))
                app.windows.perform(.snapSlot(index), pid: pid, menuToken: nil,
                                    layout: app.displayLayouts, displays: WindowDisplay.connected)
            }
            try? await Task.sleep(for: .seconds(1.5))
            guard let display = app.layoutDisplay, let bounds = WindowDisplay.connected.first(where: { $0.id == display })?.usableBounds,
                  let divider = app.selectedLayout.geometry(in: bounds).dividers.first else { return }
            var fraction = divider.fraction
            print(String(format: "SWEEP start %.4f divider %@ from %.4f", ProcessInfo.processInfo.systemUptime, divider.id, fraction))
            for target in targets {
                while abs(target - fraction) > 0.0005 {
                    fraction += max(-0.004, min(0.004, target - fraction))
                    let requested = fraction
                    print(String(format: "REQ %.4f %.4f", ProcessInfo.processInfo.systemUptime, requested))
                    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                        app.resizeLayout(display: display, divider: divider.id, to: requested) { _ in done.resume() }
                    }
                    print(String(format: "ACK %.4f %.4f", ProcessInfo.processInfo.systemUptime, requested))
                    try? await Task.sleep(for: .milliseconds(12))
                }
                try? await Task.sleep(for: .seconds(0.4))
            }
            print(String(format: "SWEEP end %.4f", ProcessInfo.processInfo.systemUptime))
            let id = app.selectedLayout.id
            let stored = app.layouts.layouts.first { $0.id == id }?.geometry(in: bounds).dividers.first?.fraction ?? -1
            print(String(format: "LAYOUT %@ customized=%@ library-fraction=%.4f per-display-adjustments=%d", id,
                         app.layouts.isCustomized(id) ? "yes" : "no", stored, app.adjustedPresets.count))
            fflush(stdout)
        }
    }

    /// A point `inset` inside zone `key`'s first edge that is a line between zones (right, left, bottom, top),
    /// halfway along it; Quartz coordinates.
    static func debugLinePoint(_ layout: WindowLayout, key: String, display: String, usable: CGRect, inset: CGFloat) -> CGPoint? {
        guard let zone = layout.region(ZoneID(display: display, key: key), in: usable)?.frame else { return nil }
        if zone.maxX < usable.maxX - 1 { return CGPoint(x: zone.maxX - inset, y: zone.midY) }
        if zone.minX > usable.minX + 1 { return CGPoint(x: zone.minX + inset, y: zone.midY) }
        if zone.maxY < usable.maxY - 1 { return CGPoint(x: zone.midX, y: zone.maxY - inset) }
        if zone.minY > usable.minY + 1 { return CGPoint(x: zone.midX, y: zone.minY + inset) }
        return nil
    }

    static func footprint() -> String {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return "unknown" }
        return String(format: "%.1f MB", Double(info.phys_footprint) / 1_048_576)
    }
}
#endif
