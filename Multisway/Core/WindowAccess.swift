import Foundation

/// What macOS allows Multisway to do with other apps' windows.
enum WindowAccess: Equatable, Sendable {
    case all
    /// Since macOS 27.3 an app can be allowed to control chosen apps only. macOS then calls it trusted, but gives its
    /// mouse listeners nothing and refuses it in every other app. Windows can't be arranged like that, so this counts
    /// as not allowed, with words of its own that say why.
    case someApps
    case none

    /// `everyApp` is macOS's answer about all apps together, nil before macOS 27.3. `trusted` is its plain answer,
    /// which is yes as soon as one app is allowed.
    init(everyApp: Bool?, trusted: @autoclosure () -> Bool) {
        self = switch everyApp {
        case true?: .all
        case false?: trusted() ? .someApps : .none
        case nil: trusted() ? .all : .none
        }
    }
}

/// The words that lead to the permission in System Settings. macOS 27.0 and 27.3 each renamed the page, and 27.3
/// replaced its switches, so they depend on the system. Names of pages and buttons are macOS's own, letter by letter.
struct PermissionText: Equatable, Sendable {
    /// The page in System Settings → Privacy & Security.
    let page: String
    /// macOS 27.3 and later: no switches. An app is added with +, for chosen apps or for all of them.
    let addsApps: Bool

    init(major: Int, minor: Int) {
        addsApps = (major, minor) >= (27, 3)
        page = addsApps ? "System & App Protection Override" : major >= 27 ? "Device Control and Data Access" : "Accessibility"
    }

    static let current: PermissionText = {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return PermissionText(major: system.majorVersion, minor: system.minorVersion)
    }()

    func title(_ access: WindowAccess) -> String {
        switch access {
        case .all: "Multisway can arrange your windows"
        case .someApps: "Multisway can control only some apps"
        case .none: "Allow Multisway to arrange windows"
        }
    }

    func detail(_ access: WindowAccess) -> String {
        switch access {
        case .all: "Access is granted."
        case .someApps: "It needs to control all apps to arrange your windows."
        case .none: "macOS needs your OK before an app can move other windows."
        }
    }

    /// What the guide beside System Settings says. Markdown: names of buttons are bold.
    static func click(_ step: PermissionGuide.Step) -> String {
        switch step {
        case .turnOn: "Turn on the switch next to **Multisway**"
        case .remove: "Select Multisway and click **−**"
        case .add: "Click **+** below the list"
        case .choose: "Choose **Multisway**"
        case .file: "Drag this icon into the window, then click **Add**"
        case .override: "Click **Override System Protections**"
        case .back: "Close the list of apps first"
        case .confirm: "Click every **OK**, then **Allow…**"
        case .password: "Use Touch ID or your password"
        case .restart: "Finished there? Then restart Multisway."
        case .done: "Done. Multisway can arrange your windows."
        }
    }

    /// Beside Apple's five points about what the app could do.
    static let everyWindowManager = "macOS requires this permission for any app that manages windows."

    /// The welcome screen: what to do now, and a sentence about it.
    func welcome(_ access: WindowAccess) -> (title: String, detail: String) {
        switch access {
        case .all: ("Permission is on", "You can change it any time in System Settings.")
        case .someApps: ("Allow all apps", "Multisway can only arrange the windows of apps it may control.")
        case .none: (addsApps ? "Click every OK, then Allow" : "Turn on the switch next to Multisway", Self.everyWindowManager)
        }
    }

    /// The welcome screen's answer to "Why is this required?".
    static let why = "macOS has a single permission for controlling other apps, and the warning lists everything it allows. Multisway uses it to move, resize and switch windows."

    /// The menu's line while something is missing. A click on it opens Settings → Permissions.
    func menuTitle(_ access: WindowAccess) -> String {
        access == .someApps ? "Multisway Can Control Only Some Apps…" : "Allow Multisway to Arrange Windows…"
    }
}
