import CoreGraphics
import Foundation

/// The guide beside System Settings: which click comes next, and where the guide stands.
///
/// It goes only by what macOS tells every app without asking: the size of each window that System Settings has on
/// screen, and whether Multisway is allowed. What is in those windows would need a permission of its own.
struct PermissionGuide: Equatable, Sendable {
    /// What System Settings has on screen, in the coordinates of the window list (y downwards).
    struct Scene: Equatable, Sendable {
        /// Its main window. Without it there is nothing to stand beside.
        var window: CGRect?
        /// The menu of the + button, or any other.
        var menu = false
        /// A sheet on the window.
        var sheet: CGRect?
        /// The window in which an app's file is chosen.
        var files: CGRect?
        /// macOS asks for the password or a fingerprint.
        var password = false
        /// A small window on the page: the same question, or a message.
        var alert = false
    }

    enum Step: Equatable, Sendable {
        /// Before macOS 27.3: the page has a switch for each app.
        case turnOn
        /// Since 27.3: + below the list, Multisway in its menu, the grey button, every OK and Allow.
        case add, choose, override, confirm
        /// Allowed for some apps only: that entry has to go first.
        case remove
        /// Not the usual way: the app is chosen as a file, or Choose Apps was clicked.
        case file, back
        case password
        /// Everything is clicked, but this process still hears no. Some apps hear yes only after a restart.
        case restart
        case done
    }

    private(set) var step: Step
    /// macOS 27.3 and later.
    let addsApps: Bool
    private(set) var removesFirst: Bool
    private var access: WindowAccess
    /// The step in which macOS asked for the password.
    private var asked: Step?
    /// When a menu, a sheet, the file window or the password question was last there, in seconds.
    private var busy: Double?

    init(addsApps: Bool, access: WindowAccess) {
        self.addsApps = addsApps
        self.access = access
        removesFirst = access == .someApps
        step = access == .all ? .done : !addsApps ? .turnOn : access == .someApps ? .remove : .add
    }

    /// Between two of these windows there is a moment without any. The step stays that long, and longer after the last
    /// password, while macOS's yes is on its way.
    static let pause = 1.0, lastPause = 5.0

    /// Goes to the step that fits what is on screen `now`.
    mutating func update(_ scene: Scene, access: WindowAccess, now: Double) {
        self.access = access
        if access == .all { step = .done; return }
        if access == .someApps { removesFirst = true }
        if let open = opened(scene) {
            busy = now
            if open == .password {
                if step != .password { asked = step }
            } else if open != .confirm {
                asked = nil
            }
            step = open
            return
        }
        // The sheet with the five points can be there for a moment after the password.
        let last = asked == .confirm && (step == .password || step == .confirm)
        let waits = last || step == .password && asked == .turnOn
        if let busy, now - busy < (waits ? Self.lastPause : Self.pause) { return }
        // Nothing is open any more after the last password: it should have worked.
        if last || step == .restart { step = .restart; return }
        busy = nil
        step = !addsApps ? .turnOn : access == .someApps ? .remove : .add
    }

    /// The step that a window belongs to. Seen on macOS 27.3, in points: the sheet with the two buttons is 540 × 338,
    /// and grows to 712 or more for the five points. The list behind Choose Apps is 460 × 343.
    private func opened(_ scene: Scene) -> Step? {
        // macOS asks for the password only after some clicks. Any other small window is a message.
        if scene.password || scene.alert && [.turnOn, .remove, .confirm, .back, .password].contains(step) { return .password }
        guard addsApps else { return nil }
        if scene.files != nil { return .file }
        if let sheet = scene.sheet {
            if sheet.height > 500 { return .confirm }
            return abs(sheet.width - 460) < 12 ? .back : .override
        }
        return scene.menu && access == .none ? .choose : nil
    }

    /// The clicks the guide lists, in order.
    var clicks: [Step] { addsApps ? (removesFirst ? [.remove] : []) + [.add, .choose, .override, .confirm] : [.turnOn] }

    /// Which of them is next. The clicks before it are done.
    var next: Int {
        func place(_ step: Step) -> Step? {
            switch step {
            case .file: .choose
            case .back: access == .someApps ? .remove : .override
            case .password: asked.flatMap { $0 == .password ? nil : place($0) }
            case .restart, .done: nil
            default: step
            }
        }
        return place(step).flatMap(clicks.firstIndex) ?? (step == .password ? clicks.count - 1 : clicks.count)
    }

    /// Where the guide stands: to the right of the window, near its top. Without room there, to the left, and else in
    /// the screen's lower right corner. All in the same coordinates, y downwards.
    static func place(_ size: CGSize, beside window: CGRect, screens: [CGRect]) -> CGPoint {
        let gap: CGFloat = 12, top: CGFloat = 52
        func shared(_ screen: CGRect) -> CGFloat {
            let part = screen.intersection(window)
            return part.isNull ? 0 : part.width * part.height
        }
        let right = window.maxX + gap, left = window.minX - gap - size.width
        guard let screen = screens.max(by: { shared($0) < shared($1) }) else { return CGPoint(x: right, y: window.minY + top) }
        let lowest = screen.maxY - size.height - gap
        let y = min(max(window.minY + top, screen.minY + gap), lowest)
        if right + size.width <= screen.maxX { return CGPoint(x: right, y: y) }
        if left >= screen.minX { return CGPoint(x: left, y: y) }
        return CGPoint(x: screen.maxX - size.width - gap, y: lowest)
    }
}
