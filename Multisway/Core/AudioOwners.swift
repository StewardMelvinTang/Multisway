/// Which apps are playing sound, from the processes Core Audio reports as sending audio out. Browsers and
/// Electron apps play from a helper process, so a playing process counts for an app when it is the app,
/// a descendant of it (parent processes, a few levels up), or a helper named after it (bundle identifier
/// `<app's identifier>.<something>`, such as `com.microsoft.edgemac.helper` for `com.microsoft.edgemac`).
/// Sound can only be told per process, so every window of a playing app counts.
enum AudioOwners {
    struct Process: Equatable, Sendable {
        let pid: Int32
        let bundleID: String?
        let isPlaying: Bool
    }

    /// How many parent processes up a helper is looked for.
    static let ancestorLimit = 6

    /// The apps in `apps` (process → bundle identifier) that have a playing process. `parent` gives a
    /// process's parent, or nil at the top.
    static func playingApps(_ processes: [Process], apps: [Int32: String?], parent: (Int32) -> Int32?) -> Set<Int32> {
        var playing: Set<Int32> = []
        for process in processes where process.isPlaying {
            if let owner = owner(of: process, apps: apps, parent: parent) { playing.insert(owner) }
        }
        return playing
    }

    static func owner(of process: Process, apps: [Int32: String?], parent: (Int32) -> Int32?) -> Int32? {
        if apps[process.pid] != nil { return process.pid }
        var current = process.pid
        for _ in 0..<ancestorLimit {
            guard let next = parent(current), next > 1, next != current else { break }
            if apps[next] != nil { return next }
            current = next
        }
        guard let bundleID = process.bundleID, !bundleID.isEmpty else { return nil }
        // The longest matching app identifier wins (com.example.app over com.example).
        return apps.compactMap { pid, appID -> (Int32, Int)? in
            guard let appID, !appID.isEmpty, bundleID.hasPrefix(appID + ".") else { return nil }
            return (pid, appID.count)
        }.max { $0.1 < $1.1 }?.0
    }
}
