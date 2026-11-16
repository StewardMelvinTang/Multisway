import AppKit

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
        persistenceDisabled = defaults.bool(forKey: "MultiswayDebugNoPersist")
        // Apply the test layout before the launch's display recovery (and stack restore) runs.
        if let layout = defaults.string(forKey: "MultiswayDebugLayout") { app.chooseLayout(layout) }
        scheduleSweep(app: app)
        if let script = defaults.string(forKey: "MultiswayDebugCommands"), case let target = defaults.integer(forKey: "MultiswayDebugPID"), target > 0 {
            // Runs window commands against one app, e.g. "snap1,right,right,max,max,restore,left", 0.9 s apart.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if let layout = defaults.string(forKey: "MultiswayDebugLayout") { app.chooseLayout(layout) }
                let second = defaults.integer(forKey: "MultiswayDebugPID2")
                for raw in script.split(separator: ",").map(String.init) {
                    try? await Task.sleep(for: .seconds(0.9))
                    // "step@2", "step@3", "step@4" send the step to the second, third or fourth app.
                    let suffix = raw.count > 2 && raw.dropLast().hasSuffix("@") ? Int(String(raw.last!)) : nil
                    let step = suffix != nil ? String(raw.dropLast(2)) : raw
                    let other = suffix.map { defaults.integer(forKey: $0 == 2 ? "MultiswayDebugPID2" : "MultiswayDebugPID\($0)") } ?? 0
                    let pid = other > 0 ? pid_t(other) : pid_t(target)
                    _ = second
                    if step == "picker" {
                        print(String(format: "CMD %.4f picker", ProcessInfo.processInfo.systemUptime)); fflush(stdout)
                        app.showStackPicker(fromMenu: false)
                        try? await Task.sleep(for: .seconds(0.6))
                        print("PICKING \(app.stackBar.isPicking) key=\(NSApp.keyWindow?.title ?? "none")"); fflush(stdout)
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
                                print("MENU \(side.title): \(availability.problems[side] ?? "available")")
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
                        let fields = step.dropFirst(11).split(separator: ";").map(String.init)
                        let n = fields.prefix(2).compactMap { Double($0) }
                        let closing = fields.count > 2 ? fields[2] : "esc"
                        guard n.count == 2 else { continue }
                        let point = CGPoint(x: n[0], y: n[1])
                        print(String(format: "CMD %.4f %@", ProcessInfo.processInfo.systemUptime, step)); fflush(stdout)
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
                            for dx in stride(from: -20.0, through: 0, by: 4) {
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
                            switch closing {
                            case "outside":
                                let away = CGPoint(x: point.x - 300, y: point.y + 200)
                                mouse(.mouseMoved, away); usleep(80_000)
                                mouse(.leftMouseDown, away); usleep(60_000); mouse(.leftMouseUp, away)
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
                        try? await Task.sleep(for: .seconds(4))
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
                    if step == "lockstate" {
                        print("LOCKSTATE believed locked: \(app.screenLock.isLocked)"); fflush(stdout)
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
                        let parts = step.split(separator: ":").map(String.init)
                        guard parts.count == 3, let target = Double(parts[2]),
                              let divider = app.selectedLayout.geometry(in: bounds).dividers.first(where: { parts[1] == "~" ? $0.id.count > 20 : $0.id.hasPrefix(parts[1]) }),
                              var fraction = Optional(divider.fraction)
                        else { continue }
                        print(String(format: "CMD %.4f %@ from %.4f", ProcessInfo.processInfo.systemUptime, step, fraction)); fflush(stdout)
                        var accepted: Double?
                        while abs(target - fraction) > 0.0005 {
                            fraction += max(-0.004, min(0.004, target - fraction))
                            let requested = fraction
                            accepted = await withCheckedContinuation { (done: CheckedContinuation<Double?, Never>) in
                                app.resizeLayout(display: display, divider: divider.id, to: requested) { done.resume(returning: $0) }
                            }
                            try? await Task.sleep(for: .milliseconds(12))
                        }
                        print(String(format: "DIVIDER ended at %.4f", accepted ?? -1)); fflush(stdout)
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
            for pane in SettingsPane.allCases {
                model.pane = pane
                await snapshot(SettingsView(model: model, shortcuts: app.settings, actions: SettingsActions()),
                               size: SettingsView.windowSize, titled: true, report: &report,
                               to: folder.appendingPathComponent("settings-\(pane.rawValue).png"))
            }
            // The long panes in full, to check sections below the fold (not a real window size).
            for pane in [SettingsPane.movement, .shortcuts] {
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
                    app.windows.exposedStacks { zones in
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
