import Foundation

/// The text formats the design uses (`design/prototype/Essentials-v1-spec.dc.html` § Every
/// string). Sizes come from `ByteCountFormatter` and dates from `DateFormatter`, so they follow the
/// system's locale. quickUschovna's `Format`, with the prototype's newer `split` and "today,
/// yesterday" for files.
enum Format {
    /// "2.4 GB", "212 KB", "0 bytes". quickUschovna's said "Zero KB" for nothing, the formatter's
    /// default; the design counts from "0 bytes".
    static func size(_ bytes: Int64) -> String {
        sizeFormatter.string(fromByteCount: bytes)
    }

    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    /// "Oct 18", for "Expires Oct 18".
    static func day(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter
    }()

    /// "a few sec left", "25 sec left", "3 min left", "1 hr 5 min left": the prototype's `fmtLeft`.
    static func timeLeft(seconds: Double) -> String {
        if seconds < 5 { return "a few sec left" }
        if seconds < 60 { return "\(Int((seconds / 5).rounded(.up)) * 5) sec left" }
        if seconds < 3600 { return "\(Int((seconds / 60).rounded())) min left" }
        let hours = Int(seconds / 3600)
        let minutes = Int((seconds.truncatingRemainder(dividingBy: 3600) / 60).rounded())
        return "\(hours) hr \(minutes) min left"
    }

    /// The days left on a link in Recent: "13 days left", "expires tomorrow", "expires today".
    /// Counted in calendar days, as quickUschovna does.
    static func daysLeft(until expires: Date, now: Date = .now, calendar: Calendar = .current) -> (text: String, isSoon: Bool) {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: expires)).day ?? 0
        switch days {
        case ...0: return ("expires today", true)
        case 1: return ("expires tomorrow", true)
        default: return ("\(days) days left", false)
        }
    }

    /// When a file in Recent was made: "today", "yesterday", or "Oct 1". The prototype's `fmtWhen`.
    static func when(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "today"
        case 1: return "yesterday"
        default: return day(date)
        }
    }

    /// Splits a long name so its end, with the extension, never truncates: the head gets the
    /// ellipsis and the tail stays whole. Names of `limit` characters or fewer aren't split. A
    /// result's " (Discord).mp4" stays with the tail whole; otherwise the tail is the extension
    /// and four characters before it, at least eight in all. The prototype's `split`, whose limit
    /// differs by place: 18 in the bubbles, 26 in the zone and Custom's header, 30 in the panel.
    static func splitName(_ name: String, limit: Int = 18) -> SplitName {
        let characters = Array(name)
        guard characters.count > limit else { return SplitName(head: name) }
        var tailLength: Int
        if let suffix = name.firstMatch(of: #/ \([^()]{1,14}\)(\.[A-Za-z0-9]{1,5})?$/#) {
            tailLength = suffix.output.0.count
        } else if let dot = characters.lastIndex(of: "."), dot > 0 {
            tailLength = max(8, characters.count - dot + 5)
        } else {
            tailLength = 8
        }
        tailLength = min(tailLength, characters.count)
        return SplitName(head: String(characters.dropLast(tailLength)), tail: String(characters.suffix(tailLength)))
    }

    /// A long name cut in its middle with an ellipsis, for a line that's one plain string.
    static func shortName(_ name: String, limit: Int = 30) -> String {
        let split = splitName(name, limit: limit)
        guard !split.tail.isEmpty else { return name }
        let room = max(4, limit - split.tail.count - 1)
        return split.head.count > room ? String(split.head.prefix(room)) + "…" + split.tail : name
    }

    /// A package's label: a file's name, a folder's name plus ".zip", or "4 files". The prototype's
    /// `labelOf`.
    static func packageLabel(for items: [URL]) -> String {
        guard items.count == 1, let item = items.first else { return "\(items.count) files" }
        return item.hasDirectoryPath || FileMeasure.isDirectory(item) ? item.lastPathComponent + ".zip" : item.lastPathComponent
    }

    /// How much smaller the result is: "−82 %", "+40 %" if it grows, "0 %". The minus is the real
    /// sign (U+2212), as the design has it.
    static func saving(ratio: Double) -> String {
        let delta = Int((abs(1 - ratio) * 100).rounded())
        if delta == 0 { return "0 %" }
        return (ratio < 1 ? "−" : "+") + "\(delta) %"
    }
}
