import Foundation

/// One row of Recent: a link quickUschovna sent, or what the Compressor made. One list for both,
/// newest first, because "what did I just do" is one question (spec sheet § The panel). Kept in
/// `history.json` (`SettingsStore`).
nonisolated struct HistoryRecord: Identifiable, Codable, Equatable, Sendable {
    /// What the row stands for, and what a click on it puts back on the clipboard.
    enum Content: Codable, Equatable, Sendable {
        /// A sent package's link, valid until Úschovna deletes the package.
        case link(url: URL, expires: Date)
        /// Compressed files. `folder` is the new folder they're in when there were several; one
        /// file is next to its original and has none.
        case files(urls: [URL], folder: URL?, presetID: String)
    }

    let id: UUID
    /// A link: what was sent ("report.mov", "3 files"). Files: the file's name
    /// ("report (Discord).mp4"), or for several the name of their folder ("04.10.2026:09.41").
    let label: String
    let bytes: Int64
    /// When the link was copied or the files were made.
    let date: Date
    let content: Content
    /// For files: the preset's name as it was then, which outlives a preset that's deleted. Nil in
    /// records from before presets could be, whose names are the shipped ones'.
    var presetName: String?

    /// The tool whose row this is: rows of a tool that's off are hidden.
    var tool: Tool {
        switch content {
        case .link: .send
        case .files: .compress
        }
    }

    /// A link lasts until Úschovna drops the package; files stay listed as long
    /// (`Limits.retentionDays`). Whether the files are still where they were made is checked
    /// separately (`AppModel.refreshHistory`), because that asks the disk.
    func isValid(at now: Date = .now, calendar: Calendar = .current) -> Bool {
        switch content {
        case .link(_, let expires):
            return expires > now
        case .files:
            let end = calendar.date(byAdding: .day, value: Limits.retentionDays, to: date) ?? date
            return end > now
        }
    }

    /// The files that are still there: none for a link. Asks the disk.
    var presentFiles: [URL] {
        guard case .files(let urls, _, _) = content else { return [] }
        return urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// What has to exist for a files row to stay: the folder for several files, the file for one.
    var location: URL? {
        guard case .files(let urls, let folder, _) = content else { return nil }
        return folder ?? urls.first
    }
}

/// A link as the standalone quickUschovna app saved it (`LinkRecord` in its `Model/Package.swift`),
/// read once to bring its Recent over (`Migration`).
nonisolated struct OldLinkRecord: Codable, Equatable, Sendable {
    let id: UUID
    let label: String
    let bytes: Int64
    let link: URL
    let sentAt: Date
    let expires: Date

    var record: HistoryRecord {
        HistoryRecord(id: id, label: label, bytes: bytes, date: sentAt, content: .link(url: link, expires: expires))
    }
}
