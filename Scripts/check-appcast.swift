// Check a finished appcast the way the app does, with nothing but the public key.
//
//   xcrun swift Scripts/check-appcast.swift appcast.xml <public key> Multisway.dmg <version> <build> <download address> [old appcast.xml]
//   xcrun swift Scripts/check-appcast.swift appcast.xml <public key>                    only the appcast's own signature
//
// Stops at the first thing that is wrong. With the old appcast it also checks that older versions kept their address.
import CryptoKit
import Foundation

func stop(_ message: String) -> Never {
    FileHandle.standardError.write(Data("The appcast is wrong: \(message)\n".utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 3 || arguments.count >= 7 else { stop("see the first lines of check-appcast.swift for what it needs") }
let feedPath = arguments[1]
guard let rawKey = Data(base64Encoded: arguments[2]), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey) else {
    stop("\(arguments[2]) is no public key")
}
guard let feed = FileManager.default.contents(atPath: feedPath) else { stop("\(feedPath) can't be read") }

/// Every version in a feed, newest first, with its download.
func items(_ data: Data, _ path: String) -> [(build: String, version: String, link: String, length: String, signature: String)] {
    guard let document = try? XMLDocument(data: data), let nodes = try? document.nodes(forXPath: "/rss/channel/item") else { stop("\(path) is no feed") }
    return nodes.compactMap { $0 as? XMLElement }.map { item in
        func text(_ name: String) -> String { item.elements(forName: name).first?.stringValue ?? "" }
        let file = item.elements(forName: "enclosure").first
        func attribute(_ name: String) -> String { file?.attribute(forName: name)?.stringValue ?? "" }
        return (text("sparkle:version"), text("sparkle:shortVersionString"), attribute("url"), attribute("length"), attribute("sparkle:edSignature"))
    }
}

// The signature of the feed itself stands in a comment at its end, and covers everything before it.
guard let mark = feed.range(of: Data("<!-- sparkle-signatures:".utf8), options: .backwards) else { stop("the feed isn't signed") }
let block = String(decoding: feed[mark.lowerBound...], as: UTF8.self)
guard let line = block.split(separator: "\n").first(where: { $0.hasPrefix("edSignature: ") }),
      let signature = Data(base64Encoded: String(line.dropFirst("edSignature: ".count))),
      key.isValidSignature(signature, for: feed[..<mark.lowerBound]) else { stop("the feed is signed with another key, or was changed afterwards") }

if arguments.count == 3 { exit(0) }

let (imagePath, version, build, address) = (arguments[3], arguments[4], arguments[5], arguments[6])
guard let image = FileManager.default.contents(atPath: imagePath) else { stop("\(imagePath) can't be read") }
let all = items(feed, feedPath)
guard let new = all.first(where: { $0.build == build }) else { stop("build \(build) is missing") }
guard !all.contains(where: { (Int($0.build) ?? 0) > (Int(build) ?? 0) }) else { stop("it has a build higher than \(build)") }
guard new.version == version else { stop("build \(build) is called \(new.version), not \(version)") }
guard new.link == address else { stop("the download is \(new.link), not \(address)") }
guard new.length == String(image.count) else { stop("the image has \(image.count) bytes, the feed says \(new.length)") }
guard let own = Data(base64Encoded: new.signature), key.isValidSignature(own, for: image) else { stop("the image's signature doesn't fit the app's key") }

if arguments.count > 7, let old = FileManager.default.contents(atPath: arguments[7]) {
    for before in items(old, arguments[7]) {
        guard let now = all.first(where: { $0.build == before.build }) else { continue }   // the oldest ones drop out
        guard now.link == before.link, now.signature == before.signature else { stop("\(before.version) was changed: \(now.link)") }
    }
}
print("The appcast is right: \(all.map { "\($0.version) (\($0.build))" }.joined(separator: ", "))")
