import Foundation

/// The update feed and signing key from the app's Info.plist (`SUFeedURL` and `SUPublicEDKey`, set in
/// Config/Distribution.xcconfig). Only a release has a feed. In every other build the updater stays off: it
/// contacts nothing and shows no error.
struct UpdateConfiguration: Equatable, Sendable {
    let feedURL: URL
    let publicKey: String

    enum Problem: Error, Equatable, Sendable {
        case missingFeed
        case insecureFeed
        case missingKey
        case malformedKey

        var explanation: String {
            switch self {
            case .missingFeed: "Only the downloaded app looks for updates. You built this copy yourself."
            case .insecureFeed, .missingKey, .malformedKey: "This copy can’t check for updates. Download Multisway again."
            }
        }
    }

    /// Checks the raw Info.plist values: an HTTPS address, and a base64 Ed25519 public key (32 bytes).
    static func validate(feedURL rawFeed: String?, publicKey rawKey: String?) -> Result<UpdateConfiguration, Problem> {
        let feed = rawFeed?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // An unset build setting can reach the plist as an empty string or, unexpanded, as "$(NAME)".
        guard !feed.isEmpty, !feed.contains("$(") else { return .failure(.missingFeed) }
        guard let url = URL(string: feed), let host = url.host(), !host.isEmpty else { return .failure(.missingFeed) }
        guard url.scheme?.lowercased() == "https" else { return .failure(.insecureFeed) }

        let key = rawKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty, !key.contains("$(") else { return .failure(.missingKey) }
        guard let data = Data(base64Encoded: key), data.count == 32 else { return .failure(.malformedKey) }
        return .success(UpdateConfiguration(feedURL: url, publicKey: key))
    }
}
