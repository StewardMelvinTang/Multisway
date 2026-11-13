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
        return window
    }

    func showOnboarding() {
        if let onboardingWindow {
            onboardingWindow.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate()
            return
        }
        let presets = layouts.layouts.filter { LayoutLibrary.isPreset($0.id) }
        let view = OnboardingView(layouts: presets, currentLayout: selectedLayout.id, shortcuts: settings,
                                  chooseLayout: { [weak self] id in self?.chooseLayout(id) },
                                  finish: { [weak self] in self?.onboardingWindow?.close() })
        let window = Self.hostedWindow(size: OnboardingView.windowSize, title: "Welcome to Multisway", rootView: view)
        window.delegate = self
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0x0A / 255, green: 0x11 / 255, blue: 0x1E / 255, alpha: 1)
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.center()
        onboardingWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }
}
