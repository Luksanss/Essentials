import Foundation
import os

/// Brings quickUschovna's settings over from the standalone app, once and without a word (spec
/// sheet § First launch): the sender's address from its preferences, and the links that are still
/// valid from its `history.json`. Only ever reads the old app's files; they stay as they are, so
/// the old app keeps working if it's opened again.
enum Migration {
    /// Where the old app's settings are.
    struct Source {
        /// The old app's saved sender address, if it has one.
        var senderEmail: () -> String?
        /// The old app's `history.json`.
        var historyURL: URL

        /// The standalone quickUschovna app's own: its preferences domain and its Application
        /// Support folder. Essentials isn't sandboxed, so it can read both.
        static let quickUschovna = Source(
            senderEmail: {
                CFPreferencesCopyAppValue("senderEmail" as CFString, "com.luksanss.quickUschovna" as CFString) as? String
            },
            historyURL: URL.applicationSupportDirectory
                .appending(path: "quickUschovna", directoryHint: .isDirectory)
                .appending(path: "history.json"))
    }

    private static let logger = Logger(subsystem: "com.luksanss.Essentials", category: "migration")

    /// Runs the migration unless it has run before. The address comes over only if Essentials has
    /// none yet; links that are already in Recent aren't added twice.
    static func runIfNeeded(into store: SettingsStore, from source: Source = .quickUschovna, now: Date = .now) {
        guard !store.hasMigrated else { return }
        store.hasMigrated = true

        var broughtEmail = false
        if (store.senderEmail ?? "").isEmpty,
           let email = source.senderEmail()?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
            store.senderEmail = email
            broughtEmail = true
        }

        var history = store.loadHistory()
        let known = Set(history.compactMap { record -> URL? in
            if case .link(let url, _) = record.content { return url }
            return nil
        })
        let links = oldLinks(at: source.historyURL)
            .filter { $0.expires > now && !known.contains($0.link) }
            .map(\.record)
        if !links.isEmpty {
            history = (history + links).sorted { $0.date > $1.date }
            store.saveHistory(history)
        }
        logger.info("Brought over from quickUschovna: the sender \(broughtEmail ? "yes" : "no", privacy: .public), \(links.count, privacy: .public) link(s)")
    }

    /// The old app's links, or none if it never saved any or the file can't be read.
    private static func oldLinks(at url: URL) -> [OldLinkRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        do {
            return try JSONDecoder().decode([OldLinkRecord].self, from: data)
        } catch {
            logger.error("Couldn't read quickUschovna's history: \(String(describing: type(of: error)), privacy: .public) \(String(describing: error), privacy: .private)")
            return []
        }
    }
}
