import AppKit
@preconcurrency import ApplicationServices
import os

// Reads app badge state from the Dock's accessibility tree for the stack pill.
// Runs on its own utility queue and never touches stack state.
extension WindowController {
    func readDockBadges(for pids: Set<pid_t>,
                        completion: @escaping @MainActor @Sendable (Set<pid_t>) -> Void) {
        dockQueue.async {
            let result = self.dockBadges(for: pids)
            DispatchQueue.main.async { completion(result) }
        }
    }

    func dockBadges(for pids: Set<pid_t>) -> Set<pid_t> {
        guard permissionAvailable(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return [] }
        var apps: [URL: Set<pid_t>] = [:]
        for pid in pids {
            if let url = NSRunningApplication(processIdentifier: pid)?.bundleURL {
                apps[url.standardizedFileURL, default: []].insert(pid)
            }
        }
        guard !apps.isEmpty else { return [] }
        let app = application(dock.processIdentifier)
        _ = AXUIElementSetMessagingTimeout(app, 0.045)
        let deadline = DispatchTime.now() + .milliseconds(90)
        guard let children = attribute(app, kAXChildrenAttribute, as: [AXUIElement].self),
              let list = children.first(where: { child in
                  guard DispatchTime.now() < deadline else { return false }
                  _ = AXUIElementSetMessagingTimeout(child, 0.045)
                  return attribute(child, kAXRoleAttribute, as: String.self) == kAXListRole
              }),
              DispatchTime.now() < deadline,
              let items = attribute(list, kAXChildrenAttribute, as: [AXUIElement].self) else { return [] }

        var result: Set<pid_t> = []
        for item in items {
            guard DispatchTime.now() < deadline, !apps.isEmpty else { break }
            // The Dock exposes a status label when an app badges its tile. Match by
            // bundle URL so unrelated apps with the same title never share a dot.
            _ = AXUIElementSetMessagingTimeout(item, 0.045)
            var values: CFArray?
            let keys = [kAXSubroleAttribute, kAXURLAttribute, "AXStatusLabel"]
            guard AXUIElementCopyMultipleAttributeValues(item, keys as CFArray, [], &values) == .success,
                  let values = values as? [Any], values.count == keys.count,
                  values[0] as? String == kAXApplicationDockItemSubrole as String,
                  let url = values[1] as? URL, let matching = apps.removeValue(forKey: url.standardizedFileURL),
                  let badge = (values[2] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !badge.isEmpty, Int(badge) != 0 else { continue }
            result.formUnion(matching)
        }
        return result
    }
}
