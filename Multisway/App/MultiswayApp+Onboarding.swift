import AppKit
import SwiftUI

// The first-run welcome window. It is created on demand and released when closed.
extension MultiswayApp {
    /// A titled window whose SwiftUI content fills it edge to edge under a transparent title bar.
    ///
    /// The window owns its size. `NSWindow(contentViewController: NSHostingController(…))` instead sizes
    /// the window to the content's ideal height *plus* the 32 pt title bar while the content is also
    /// extended under that title bar, so the bottom 32 pt of the content ends up outside the window.
    static func hostedWindow<Content: View>(size: CGSize, title: String, miniaturizable: Bool = false,
                                            rootView: Content) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
        if miniaturizable { style.insert(.miniaturizable) }
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: style,
                              backing: .buffered, defer: false)
        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []   // the view fills the window; it never resizes it
        window.contentView = host
        window.setContentSize(size)
        window.title = title
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        // Not resizable: the size is also the smallest it can be.
        window.contentMinSize = size
        return window
    }

    /// Puts a window that hasn't been shown yet in the middle of a display, a little above it, as `center()` does. That one always takes
    /// the main display for such a window.
    static func center(_ window: NSWindow, on display: String?) {
        guard let area = NSScreen.screens.first(where: { WindowDisplay.id(for: $0) == display })?.visibleFrame else { return window.center() }
        window.setFrameOrigin(CGPoint(x: area.minX + ((area.width - window.frame.width) / 2).rounded(.down),
                                      y: area.minY + ((area.height - window.frame.height) * 3 / 4).rounded(.down)))
    }

    /// Brings one of Multisway's own windows (Settings, the welcome screen) to the front, focused, on the
    /// Space and display in use, also over an app in full screen.
    ///
    /// Multisway is a menu bar app, so it isn't active when a menu item or a reopen asks for a window. Since
    /// macOS 14, `activate()` is only a request, and macOS may turn it down while the status menu is still
    /// closing: the window was then ordered front among Multisway's own windows only, behind the app in
    /// front, and the next choice of Settings… (with Multisway active by then) showed it. So the window is
    /// put in front regardless of activation, and activation is asked for again once the menu has closed,
    /// at most twice, until the window is key.
    func present(_ window: NSWindow) {
        // A Dock icon and a menu bar while Settings or the welcome window is open. The policy changes before the
        // activation below, so the activation (and its retries) is asked for by a regular app: switching after
        // activating would drop the activation the first-click fix depends on.
        updateDockPresence(showing: true)
        window.collectionBehavior.insert([.moveToActiveSpace, .fullScreenAuxiliary])
        if window.isMiniaturized { window.deminiaturize(nil) }
        func show() {
            NSApplication.shared.activate()
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
        show()
        for delay in [0.0, 0.25] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard window.isVisible, !(NSApplication.shared.isActive && window.isKeyWindow) else { return }
                show()
            }
        }
    }

    func showOnboarding() {
        if let onboardingWindow {
            present(onboardingWindow)
            return
        }
        let presets = layouts.layouts.filter { LayoutLibrary.isPreset($0.id) }
        let view = OnboardingView(layouts: presets, currentLayout: selectedLayout.id, shortcuts: settings,
                                  chooseLayout: { [weak self] id in
            self?.chooseLayout(id, on: self?.onboardingWindow?.screen.flatMap { WindowDisplay.id(for: $0) })
        },
                                  finish: { [weak self] in self?.onboardingWindow?.close() })
        let window = Self.hostedWindow(size: OnboardingView.windowSize, title: "Welcome to Multisway", rootView: view)
        window.delegate = self
        // Light for everyone, like the sheet in it.
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(Sheet.paper)
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.center()
        onboardingWindow = window
        present(window)
    }
}
