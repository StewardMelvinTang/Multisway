import Foundation

/// One app that Multisway leaves alone in some way, by bundle identifier. Settings shows one row per app
/// with a checkbox for each of the three.
struct AppException: Codable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    /// Never snapped, moved into zones or stacked, by any command or drag.
    var noSnapping = false
    /// Can be snapped by hand, but never added to a stack automatically.
    var noAutoJoin = false
    /// Its windows are never moved or resized from anywhere (the hold keys plus a drag inside the window).
    var noPointer = false

    var id: String { bundleID }

    /// What an exception can leave out.
    enum Kind: Sendable {
        case snapping, autoJoin, pointer
    }

    /// Whether this app is left out of `kind`. An app that is never snapped is never added to a stack
    /// automatically either.
    func excludes(_ kind: Kind) -> Bool {
        switch kind {
        case .snapping: noSnapping
        case .autoJoin: noAutoJoin || noSnapping
        case .pointer: noPointer
        }
    }
}

/// The exceptions list, stored as JSON under `key`. Until December 2026 there were two lists:
/// `appExclusions` (a rule per app: "snapping" or "autoJoin"; the oldest format also held
/// "pointerGestures") and `pointerExclusions` (apps skipped when moving or resizing from anywhere). They are
/// merged into this one list once; the old keys are left as they were.
enum AppExceptionStore {
    static let key = "appExceptions"
    static let legacyAppKey = "appExclusions"
    static let legacyPointerKey = "pointerExclusions"

    private struct LegacyAppEntry: Decodable {
        var bundleID: String
        var name: String
        var rule: String
    }

    private struct LegacyPointerEntry: Decodable {
        var bundleID: String
        var name: String
    }

    /// The merged list from the two old lists, in their order: the first list's apps first, then the apps
    /// only the second one held. Unreadable data counts as an empty list.
    static func merged(appExclusions: Data?, pointerExclusions: Data?) -> [AppException] {
        let apps = appExclusions.flatMap { try? JSONDecoder().decode([LegacyAppEntry].self, from: $0) } ?? []
        let pointer = pointerExclusions.flatMap { try? JSONDecoder().decode([LegacyPointerEntry].self, from: $0) } ?? []
        var result: [AppException] = []
        func update(_ bundleID: String, _ name: String, _ change: (inout AppException) -> Void) {
            if let index = result.firstIndex(where: { $0.bundleID == bundleID }) {
                change(&result[index])
            } else {
                var entry = AppException(bundleID: bundleID, name: name)
                change(&entry)
                result.append(entry)
            }
        }
        for entry in apps {
            switch entry.rule {
            case "snapping": update(entry.bundleID, entry.name) { $0.noSnapping = true; $0.noAutoJoin = true }
            case "autoJoin": update(entry.bundleID, entry.name) { $0.noAutoJoin = true }
            case "pointerGestures": update(entry.bundleID, entry.name) { $0.noPointer = true }
            default: continue
            }
        }
        for entry in pointer {
            update(entry.bundleID, entry.name) { $0.noPointer = true }
        }
        return result
    }

    /// The list in `defaults`, merged from the old lists and saved the first time.
    static func load(from defaults: UserDefaults) -> [AppException] {
        if let data = defaults.data(forKey: key) {
            return (try? JSONDecoder().decode([AppException].self, from: data)) ?? []
        }
        let migrated = merged(appExclusions: defaults.data(forKey: legacyAppKey),
                              pointerExclusions: defaults.data(forKey: legacyPointerKey))
        save(migrated, to: defaults)
        return migrated
    }

    /// Saves the list; apps with no box ticked are dropped.
    static func save(_ entries: [AppException], to defaults: UserDefaults) {
        let kept = entries.filter { $0.noSnapping || $0.noAutoJoin || $0.noPointer }
        if let data = try? JSONEncoder().encode(kept) { defaults.set(data, forKey: key) }
    }
}
