import AppKit
import OSLog

/// Brings another app to the front with its main window only.
///
/// `NSRunningApplication.activate` is a request, and macOS refuses it from a regular app that isn't the active one.
/// Multisway is that while Settings or the welcome window is open (`updateDockPresence`); as a menu bar app it is
/// granted. The Process Manager call isn't refused, and with "front window only" it leaves the window order as
/// `activate` does. (Setting `kAXFrontmostAttribute` works too, but brings all of the app's windows forward, over other
/// stacks.) It is deprecated, so it is only the second choice and looked up at run time.
enum AppActivation {
    private static let log = Logger(subsystem: "com.multisway.app", category: "WindowControl")

    /// `insisting`: the app still isn't in front after a first request, so the Process Manager is asked at once. Returns
    /// whether macOS took the request; the app comes forward a moment later.
    @discardableResult
    static func bringForward(_ pid: pid_t, insisting: Bool = false) -> Bool {
        if !insisting, NSRunningApplication(processIdentifier: pid)?.activate(options: []) == true { return true }
        let status = setFront(pid)
        log.notice("Activation: \(insisting ? "still not in front after the first request" : "macOS refused the request", privacy: .public) (pid \(pid, privacy: .public)); asked the Process Manager (\(status.map { "result \($0)" } ?? "not available", privacy: .public))")
        return status == noErr
    }

    private typealias GetProcess = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontProcess = @convention(c) (UnsafePointer<ProcessSerialNumber>, UInt32) -> OSStatus

    /// `GetProcessForPID` and `SetFrontProcessWithOptions` (ApplicationServices), which Swift doesn't import.
    private static let calls: (get: GetProcess, set: SetFrontProcess)? = {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        guard let get = dlsym(everywhere, "GetProcessForPID"),
              let set = dlsym(everywhere, "SetFrontProcessWithOptions") else { return nil }
        return (unsafeBitCast(get, to: GetProcess.self), unsafeBitCast(set, to: SetFrontProcess.self))
    }()

    private static func setFront(_ pid: pid_t) -> OSStatus? {
        guard let calls else { return nil }
        var process = ProcessSerialNumber()
        let found = calls.get(pid, &process)
        guard found == noErr else { return found }
        let frontWindowOnly: UInt32 = 1  // kSetFrontProcessFrontWindowOnly
        return calls.set(&process, frontWindowOnly)
    }
}
