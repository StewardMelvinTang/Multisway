import AppKit
// Disposable test windows for Multisway's Debug runner: FIXTURE_TITLES="X-1,X-2" opens one window each.
// FIXTURE_ASK="X-2": closing that window shows a sheet ("Save changes?") instead, like an unsaved document.
// FIXTURE_TABBED=1: the windows are native tabs of one window; FIXTURE_TABSELECT=s selects the first tab s seconds in.
// Hostile modes, for the windows listed in FIXTURE_HOSTILE (all windows when unset):
//   FIXTURE_LATE=ms      a new size is applied ms later (Chromium, Electron); the move is immediate
//   FIXTURE_LATESTART=s  FIXTURE_LATE only from that many seconds after launch (snap first, then be slow)
//   FIXTURE_LATEORDER=1  with FIXTURE_LATE, every size asked is applied in turn, each that much later (an
//                        Electron window catching up one drag step at a time), not only the newest
//   FIXTURE_REVERT=ms    ms after a frame change from outside, the window goes back to its previous frame (once)
//   FIXTURE_REVERTSIZE=ms ms after the window is made shorter from outside, it takes its old height back,
//                        keeping its top-left corner (once per change)
//   FIXTURE_MINW=pt      minimum width
//   FIXTURE_MINH=pt      minimum height
//   FIXTURE_MAXW=pt      maximum width (a window that can't fill a wide zone)
//   FIXTURE_GRID=pt      heights snap down to multiples of pt (a terminal's rows)
//   FIXTURE_GRIDNEAR=pt  heights round to the nearest FIXTURE_GRIDBASE + n × pt, up or down (Terminal:
//                        13 pt rows, base 12, so 1100 → 1104 and 1043 → 1039); the top edge stays put, and the
//                        window may reach past the visible part of its screen
//   FIXTURE_CHROMIUM=1   a smaller height asked from outside is ignored while the window reaches past the visible
//                        frame (under the Dock), as Edge did (AX result 0, size unchanged); taken once inside
//   FIXTURE_FREE=1       sizes from outside are taken as asked, even past the visible part of the screen
//                        (AppKit's own Accessibility handler holds a window inside it; Terminal and Chromium don't)
//   FIXTURE_SLOWAX=ms    the app's main thread stalls for ms every 400 ms (slow AX replies)
//   FIXTURE_BUSY=ms      each new size takes the main thread ms to apply (Chromium and Electron lay out and draw
//                        the new size before answering), so Accessibility requests queue up behind it; logs
//                        each size it takes ("SIZED")
//   FIXTURE_NUDGE=pt     each time the window becomes key it moves pt to the right
//   FIXTURE_RETITLE=ms   the title changes every ms
//   FIXTURE_ONSCREEN=1   when a window that is mostly off its screen becomes key, it animates itself back on
//                        screen (as Electron apps keep a focused window visible)
//   FIXTURE_LASTKEY=ms   each time the app becomes active for another window, the window it used last takes the
//                        focus and comes forward for ms, then gives it back
//   FIXTURE_SCREEN=n     the windows open on that display (NSScreen.screens order)
//   FIXTURE_QUIET=1      the app doesn't come forward at launch
//   FIXTURE_PANELKEY=1   each time the app becomes active, a small utility panel takes the focus (like
//                        Finder's desktop or an inspector: the app's focused window isn't a standard one)
let env = ProcessInfo.processInfo.environment
func log(_ s: String) {
    FileHandle.standardError.write(String(format: "%.4f ", ProcessInfo.processInfo.systemUptime).appending(s + "\n").data(using: .utf8)!)
}
func num(_ key: String) -> Double? { env[key].flatMap(Double.init) }
let hostileTitles = env["FIXTURE_HOSTILE"].map { Set($0.split(separator: ",").map(String.init)) }

let fixtureStarted = ProcessInfo.processInfo.systemUptime

final class HostileWindow: NSWindow {
    var hostile = false
    var applying = false
    var pendingSize: NSSize?
    /// Terminal and Chromium windows take a size reaching past the visible part of the screen (under the
    /// Dock); a plain AppKit window is held inside it. FIXTURE_GRIDNEAR or FIXTURE_FREE=1 lifts that hold.
    var unclamped: Bool { num("FIXTURE_GRIDNEAR") != nil || env["FIXTURE_FREE"] == "1" }
    // Like Terminal, a row-sized window is never pulled back onto the visible part of its screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        hostile && unclamped ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
    // AppKit's own Accessibility size handler keeps a window inside the visible part of its screen; Terminal
    // doesn't. A row-sized window takes the size as asked, its top edge fixed.
    override func accessibilitySetValue(_ value: Any?, forAttribute attribute: NSAccessibility.Attribute) {
        if hostile, env["FIXTURE_CHROMIUM"] == "1", attribute == .size, let size = (value as? NSValue)?.sizeValue,
           let visible = NSScreen.screens.first?.visibleFrame, frame.minY < visible.minY - 2, size.height < frame.height - 2 {
            log("CHROMIUM \(title) kept \(Int(frame.width))x\(Int(frame.height)) when asked for \(Int(size.width))x\(Int(size.height)) (reaches past the visible frame)")
            return
        }
        if hostile, unclamped, attribute == .size, let size = (value as? NSValue)?.sizeValue {
            if env["FIXTURE_TRACE"] == "1" { log("AXSIZE \(title) \(size)") }
            setFrame(NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height), display: true)
            return
        }
        super.accessibilitySetValue(value, forAttribute: attribute)
    }
    override func setFrame(_ rect: NSRect, display flag: Bool) {
        guard hostile, !applying else { super.setFrame(rect, display: flag); return }
        if env["FIXTURE_TRACE"] == "1" { log("SETFRAME \(title) asked \(rect)") }
        var target = rect
        if let grid = num("FIXTURE_GRID"), grid > 1 {
            let snapped = (target.height / grid).rounded(.down) * grid
            target.origin.y += target.height - snapped
            target.size.height = snapped
        }
        if let grid = num("FIXTURE_GRIDNEAR"), grid > 1 {
            let base = num("FIXTURE_GRIDBASE") ?? 0
            let snapped = base + ((target.height - base) / grid).rounded() * grid
            target.origin.y += target.height - snapped
            target.size.height = snapped
        }
        if let minW = num("FIXTURE_MINW"), target.width < minW { target.size.width = minW }
        if let maxW = num("FIXTURE_MAXW"), target.width > maxW { target.size.width = maxW }
        let previous = frame
        if let late = num("FIXTURE_LATE"), target.size != frame.size,
           ProcessInfo.processInfo.systemUptime - fixtureStarted >= num("FIXTURE_LATESTART") ?? 0 {
            // Move now (keeping the top edge where AX put it), size later.
            let top = target.maxY
            let now = NSRect(x: target.minX, y: top - frame.height, width: frame.width, height: frame.height)
            super.setFrame(now, display: flag)
            pendingSize = target.size
            let asked = target.size, inOrder = env["FIXTURE_LATEORDER"] == "1"
            log("LATE \(title) asked \(Int(target.width))x\(Int(target.height)), applying in \(Int(late)) ms")
            DispatchQueue.main.asyncAfter(deadline: .now() + late / 1000) { [weak self] in
                guard let self, let size = inOrder ? asked : self.pendingSize else { return }
                self.pendingSize = nil
                let top = self.frame.maxY
                self.applying = true
                self.setFrame(NSRect(x: self.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
                self.applying = false
                log("LATE \(self.title) applied \(Int(size.width))x\(Int(size.height))")
            }
        } else {
            super.setFrame(target, display: flag)
        }
        if let busy = num("FIXTURE_BUSY"), frame.size != previous.size {
            Thread.sleep(forTimeInterval: busy / 1000)
            log("SIZED \(title) \(Int(frame.width))x\(Int(frame.height))")
        }
        if let revert = num("FIXTURE_REVERTSIZE"), frame.height < previous.height - 2 {
            let oldHeight = previous.height
            DispatchQueue.main.asyncAfter(deadline: .now() + revert / 1000) { [weak self] in
                guard let self else { return }
                let top = self.frame.maxY
                self.applying = true
                self.setFrame(NSRect(x: self.frame.minX, y: top - oldHeight, width: self.frame.width, height: oldHeight), display: true)
                self.applying = false
                log("REVERTSIZE \(self.title) back to height \(Int(oldHeight))")
            }
        }
        if let revert = num("FIXTURE_REVERT"), previous != frame {
            DispatchQueue.main.asyncAfter(deadline: .now() + revert / 1000) { [weak self] in
                guard let self else { return }
                self.applying = true
                self.setFrame(previous, display: true)
                self.applying = false
                log("REVERT \(self.title) back to \(Int(previous.minX)),\(Int(previous.minY)) \(Int(previous.width))x\(Int(previous.height))")
            }
        }
    }
}

final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate {
    var windows: [NSWindow] = []
    let ask = Set((env["FIXTURE_ASK"] ?? "").split(separator: ",").map(String.init))
    func applicationDidFinishLaunching(_ notification: Notification) {
        let titles = (env["FIXTURE_TITLES"] ?? "X-1").split(separator: ",").map(String.init)
        for (i, title) in titles.enumerated() {
            // FIXTURE_SCREEN=n: on that display (NSScreen.screens order), so a test can stay off the main one.
            let screens = NSScreen.screens
            let base = num("FIXTURE_SCREEN").map { Int($0) }.flatMap { screens.indices.contains($0) ? screens[$0].visibleFrame.origin : nil } ?? .zero
            let w = HostileWindow(contentRect: NSRect(x: base.x + 200 + 30 * CGFloat(i), y: base.y + 200 + 20 * CGFloat(i), width: 640, height: 420),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = title
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.hostile = hostileTitles?.contains(title) ?? true
            if w.hostile, num("FIXTURE_MINW") != nil || num("FIXTURE_MINH") != nil {
                w.minSize = NSSize(width: num("FIXTURE_MINW") ?? 120, height: num("FIXTURE_MINH") ?? 120)
            }
            if w.hostile, let maxW = num("FIXTURE_MAXW") { w.maxSize = NSSize(width: maxW, height: 100_000) }
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 40, weight: .bold)
            label.frame = NSRect(x: 40, y: 160, width: 400, height: 60)
            w.contentView?.addSubview(label)
            // Typing lands here; each change is logged with the window's title.
            let text = NSTextView(frame: NSRect(x: 40, y: 40, width: 400, height: 80))
            text.delegate = self
            text.identifier = NSUserInterfaceItemIdentifier(title)
            w.contentView?.addSubview(text)
            w.initialFirstResponder = text
            w.makeFirstResponder(text)
            // FIXTURE_QUIET=1: the windows open without the app coming forward (it takes no focus at launch).
            if env["FIXTURE_QUIET"] == "1" { w.orderFrontRegardless() } else { w.makeKeyAndOrderFront(nil) }
            windows.append(w)
            FileHandle.standardError.write("WIN \(w.windowNumber) \(title)\n".data(using: .utf8)!)
        }
        // FIXTURE_TABBED=1: every window after the first becomes a native tab of the first (as Finder's and
        // Safari's tabs are: one frame, each tab its own window, only the front one on screen).
        if env["FIXTURE_TABBED"] == "1", let first = windows.first {
            for w in windows.dropFirst() { first.addTabbedWindow(w, ordered: .above) }
            windows.last?.makeKeyAndOrderFront(nil)
        }
        // FIXTURE_TABSELECT=s: that many seconds after launch, the first tab is selected (as clicking it would).
        if let seconds = num("FIXTURE_TABSELECT"), let first = windows.first {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                first.makeKeyAndOrderFront(nil)
                FileHandle.standardError.write("TABSELECT \(first.title)\n".data(using: .utf8)!)
            }
        }
        if let stall = num("FIXTURE_SLOWAX") {
            Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in Thread.sleep(forTimeInterval: stall / 1000) }
        }
        if let every = num("FIXTURE_RETITLE") {
            var n = 0
            Timer.scheduledTimer(withTimeInterval: every / 1000, repeats: true) { [weak self] _ in
                n += 1
                for w in self?.windows ?? [] where (w as? HostileWindow)?.hostile == true {
                    let base = w.title.split(separator: "~").first.map(String.init) ?? w.title
                    w.title = "\(base)~\(n)"
                }
            }
        }
        if env["FIXTURE_QUIET"] != "1" { NSApp.activate() }
    }
    func textDidChange(_ notification: Notification) {
        guard let text = notification.object as? NSTextView else { return }
        log("TYPED \(text.identifier?.rawValue ?? "?") \(text.string)")
    }
    func windowDidBecomeKey(_ n: Notification) {
        guard let w = n.object as? HostileWindow else { return }
        log("KEY \(w.title)")
        if w.hostile, env["FIXTURE_ONSCREEN"] == "1", let screen = NSScreen.screens.first?.visibleFrame {
            let shown = w.frame.intersection(screen)
            if shown.isNull || shown.width * shown.height < 0.5 * w.frame.width * w.frame.height {
                var target = w.frame
                target.origin.x = min(max(target.minX, screen.minX), screen.maxX - target.width)
                target.origin.y = min(max(target.minY, screen.minY), screen.maxY - target.height)
                w.applying = true
                w.setFrame(target, display: true, animate: true)
                w.applying = false
                log("ONSCREEN \(w.title) moved itself on screen")
            }
        }
        if w.hostile, let nudge = num("FIXTURE_NUDGE") {
            DispatchQueue.main.async {
                w.applying = true
                w.setFrameOrigin(NSPoint(x: w.frame.minX + nudge, y: w.frame.minY))
                w.applying = false
                log("NUDGE \(w.title) by \(Int(nudge))")
            }
        }
    }
    func windowDidResignKey(_ n: Notification) { log("RESIGNKEY \((n.object as? NSWindow)?.title ?? "?")") }
    var panel: NSPanel?
    /// The window that was key when the app last stopped being active (FIXTURE_LASTKEY).
    var keyAtResign: NSWindow?
    func applicationDidBecomeActive(_ n: Notification) {
        log("ACTIVE")
        // FIXTURE_LASTKEY=ms: as the app comes forward for another window, the window it used last takes the
        // focus (and comes forward) for ms, then gives it back: what Finder and Electron apps can do.
        if let ms = num("FIXTURE_LASTKEY"), let last = keyAtResign, let now = NSApp.keyWindow, last !== now {
            log("LASTKEY \(last.title) for \(Int(ms)) ms, then \(now.title)")
            last.makeKeyAndOrderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000) { now.makeKeyAndOrderFront(nil) }
        }
        guard env["FIXTURE_PANELKEY"] == "1" else { return }
        let p = panel ?? NSPanel(contentRect: NSRect(x: 60, y: 60, width: 220, height: 90),
                                 styleMask: [.titled, .utilityWindow, .closable], backing: .buffered, defer: false)
        p.title = "Panel"
        panel = p
        DispatchQueue.main.async { p.makeKeyAndOrderFront(nil); log("PANEL key") }
    }
    func applicationWillResignActive(_ n: Notification) { keyAtResign = NSApp.keyWindow }
    func applicationDidResignActive(_ n: Notification) { log("INACTIVE") }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard ask.contains(sender.title), sender.attachedSheet == nil else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to \(sender.title)?"
        alert.addButton(withTitle: "Don’t Save")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: sender) { response in
            if response == .alertFirstButtonReturn { sender.close() }
        }
        FileHandle.standardError.write("ASKED \(sender.title)\n".data(using: .utf8)!)
        return false
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = Delegate()
app.delegate = delegate
app.run()
