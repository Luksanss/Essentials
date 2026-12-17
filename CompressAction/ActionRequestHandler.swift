import AppKit
import UniformTypeIdentifiers
import os

/// Finder's Quick Actions › Compress with Essentials. Finder hands over the selection as
/// attachments, one per video or image; this resolves them to file paths and opens one URL,
/// `essentials://compress?p=<path>&p=<path>…`, with the app that contains this extension, which
/// compresses them with the first preset. It shows nothing itself.
///
/// A URL, and not the files themselves, on purpose. Files opened with the app mean *send*: that's
/// the Send action's channel, and a send is a real upload from the user's address. If a
/// compression arrived the same way, with a hint beside it, a lost hint would upload the files.
/// So compression has a channel of its own, and nothing that comes down it can send.
///
/// A URL carries paths, not access. The app isn't sandboxed, so it can read most places anyway; in
/// Desktop, Documents and Downloads macOS asks the user once per folder, the same question the
/// Compressor raises when it writes the result next to the original. Like the Send action, this
/// launches the app if it isn't running.
nonisolated final class ActionRequestHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let request = Request(context: context)
        Task { await request.run() }
    }
}

/// The URL the app takes a compression as: scheme `essentials`, host `compress`, and one query
/// item `p` per file, in the order they were selected, each an absolute path. This is the whole
/// contract with the app (`application(_:open:)`), which reads it back with `URLComponents`.
nonisolated enum CompressLink {
    static let scheme = "essentials"
    static let host = "compress"
    static let pathItem = "p"

    /// Letters, digits, `-._~` and `/` stay as they are; every other byte of a path is
    /// percent-encoded. Stricter than a query needs, so that no parser can take a `+` for a
    /// space, or split a file name at its `&`, `=`, `;` or `#`.
    private static let unescaped = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/")

    /// Nil when there's nothing to compress: no files, or none with a path that can be written
    /// into a URL.
    static func url(for files: [URL]) -> URL? {
        let items = files.compactMap { file in
            file.path(percentEncoded: false)
                .addingPercentEncoding(withAllowedCharacters: unescaped)
                .map { URLQueryItem(name: pathItem, value: $0) }
        }
        guard !items.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.percentEncodedQueryItems = items
        return components.url
    }
}

/// One run of the Quick Action. `NSExtensionContext` isn't `Sendable`; the request owns it alone and
/// only touches it from the task that finishes the request.
private nonisolated final class Request: @unchecked Sendable {
    private static let logger = Logger(subsystem: "com.luksanss.Essentials", category: "quickAction")
    private let context: NSExtensionContext

    init(context: NSExtensionContext) {
        self.context = context
    }

    func run() async {
        let providers = context.inputItems
            .compactMap { $0 as? NSExtensionItem }
            .flatMap { $0.attachments ?? [] }
        var files: [URL] = []
        for provider in providers {
            Self.logger.debug("Attachment types: \(provider.registeredTypeIdentifiers, privacy: .public)")
            if let file = await Self.fileURL(of: provider) {
                files.append(file)
            }
        }
        guard let link = CompressLink.url(for: files), let app = Self.containingApp else {
            Self.logger.error("Nothing to compress: \(files.count) of \(providers.count) item(s) resolved")
            context.cancelRequest(withError: CocoaError(.fileReadUnknown))
            return
        }
        Self.logger.debug("Opening a compress link for \(files.count) item(s) with the app")

        // With the app this extension ships in, by its path: a second copy of Essentials somewhere
        // else on the disk claims the same URL scheme, and must not get the link instead.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        do {
            try await NSWorkspace.shared.open([link], withApplicationAt: app, configuration: configuration)
            Self.logger.info("Handed \(files.count) item(s) to the app to compress")
            context.completeRequest(returningItems: nil)
        } catch {
            let error = error as NSError
            Self.logger.error("Opening the compress link with the app failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            context.cancelRequest(withError: error)
        }
    }

    /// `Essentials.app`, from `Essentials.app/Contents/PlugIns/CompressAction.appex`.
    private static var containingApp: URL? {
        let app = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return app.pathExtension == "app" ? app : nil
    }

    /// The file behind one of Finder's attachments: its URL if the attachment offers one, otherwise
    /// the item itself opened in place. Never a copy, whose path would be gone, deleted by the
    /// system, before the app could read it.
    private static func fileURL(of provider: NSItemProvider) async -> URL? {
        if provider.canLoadObject(ofClass: NSURL.self) {
            let url = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    continuation.resume(returning: url)
                }
            }
            if let url, url.isFileURL {
                return url
            }
        }
        guard let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .item) == true }) else {
            logger.error("An attachment isn't a file: \(provider.registeredTypeIdentifiers, privacy: .public)")
            return nil
        }
        return await withCheckedContinuation { continuation in
            _ = provider.loadInPlaceFileRepresentation(forTypeIdentifier: type) { url, isInPlace, error in
                if let url, isInPlace {
                    continuation.resume(returning: url)
                } else {
                    let error = error as NSError?
                    logger.error("An attachment can't be opened in place: \(type, privacy: .public) \(error?.domain ?? "", privacy: .public) \(error?.code ?? 0, privacy: .public)")
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
