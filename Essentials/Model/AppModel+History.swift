import Foundation

// Recent: one list of links and compressed files, newest first (spec sheet § The panel).

extension AppModel {
    /// Recent's rows: records still in date, whose tool is on, and for files, that are still where
    /// they were made. Rows of a tool that's off are hidden, not deleted: they come back with it.
    var recentRecords: [HistoryRecord] {
        history.filter { isOn($0.tool) && $0.isValid() && !missingRecordIDs.contains($0.id) }
    }

    /// Puts a new row at the top of Recent and saves the list.
    func addToHistory(_ record: HistoryRecord) {
        history.insert(record, at: 0)
        store.saveHistory(history)
    }

    /// Drops what's out of date and checks that compressed files are still where they were made:
    /// the file, or for several the folder. A missing one is only hidden, in case its disk comes
    /// back. Called when the app starts and when the panel opens; a file's existence is metadata,
    /// which macOS allows without a prompt.
    func refreshHistory() {
        history = history.filter { $0.isValid() }
        missingRecordIDs = Set(history.filter(Self.isMissing).map(\.id))
    }

    /// Whether a files row has nothing left to stand for: the file is gone, or for several files
    /// their folder is, or every one of them has left it. A link is never missing.
    private static func isMissing(_ record: HistoryRecord) -> Bool {
        guard case .files(let urls, _, _) = record.content, let location = record.location else { return false }
        let manager = FileManager.default
        return !manager.fileExists(atPath: location.path) || !urls.contains { manager.fileExists(atPath: $0.path) }
    }

    /// A click on a Recent row: the link goes on the clipboard again, or the files do.
    func copyRecent(_ id: UUID) {
        guard let record = history.first(where: { $0.id == id }) else { return }
        switch record.content {
        case .link(let url, _):
            copyToClipboard(link: url)
        case .files(let urls, _, _):
            let present = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !present.isEmpty else {
                // Moved or deleted since the panel opened: the row goes.
                refreshHistory()
                return
            }
            copyToClipboard(files: present)
        }
        flashCopied(id, for: timings.copiedRowAfterClick)
    }

    /// A Recent row's trailing button: opens the link in the browser, or shows the file (for
    /// several, their folder) in Finder.
    func openRecent(_ id: UUID) {
        guard let record = history.first(where: { $0.id == id }) else { return }
        switch record.content {
        case .link(let url, _):
            openInBrowser(url)
        case .files(let urls, let folder, _):
            showInFinder(files: urls, folder: folder)
        }
    }
}
