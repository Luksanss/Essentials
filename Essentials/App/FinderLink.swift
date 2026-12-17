import Foundation

/// The one link the app understands.
enum FinderLink {
    static let scheme = "essentials"
    static let compressHost = "compress"

    /// The files `essentials://compress?p=<path>&p=<path>…` names, in its order: every query item
    /// called `p` whose value is an absolute path. Nil for any other URL, which is ignored. The
    /// model still checks each one: only what exists and is a video or an image is compressed.
    static func filesToCompress(from url: URL) -> [URL]? {
        guard url.scheme?.lowercased() == scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host?.lowercased() == compressHost else { return nil }
        return (components.queryItems ?? [])
            .filter { $0.name == "p" }
            .compactMap(\.value)
            .filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0) }
    }
}
