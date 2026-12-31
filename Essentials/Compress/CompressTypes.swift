import Foundation
import UniformTypeIdentifiers

// The Compressor's contract: what a compression is asked to do, what it reports and what it makes.
// The model (`Essentials/Model/`) talks to it only through `CompressService`, so it never sees
// AVFoundation or ImageIO, and Debug builds can swap in a stand-in that writes nothing. The value
// types are `nonisolated`: the engine works off the main actor.

// MARK: Settings

/// How a video is made smaller. A preset fixes these; Custom… lets the user pick them.
nonisolated struct VideoSettings: Codable, Equatable, Sendable {
    /// A size limit wins over resolution and quality: the bitrate is lowered to fit, per file.
    enum SizeLimit: Codable, Equatable, Hashable, Sendable {
        case none
        /// Megabytes, decimal, as upload limits are stated: 10 MB is 10 000 000 bytes.
        case megabytes(Int)

        /// Custom…'s choices, the default first.
        static let choices: [SizeLimit] = [.none, .megabytes(10), .megabytes(25), .megabytes(50), .megabytes(100), .megabytes(500)]

        var bytes: Int64? {
            if case .megabytes(let megabytes) = self { return Int64(megabytes) * 1_000_000 }
            return nil
        }

        /// "No limit", "Up to 10 MB".
        var label: String {
            switch self {
            case .none: "No limit"
            case .megabytes(let megabytes): "Up to \(megabytes) MB"
            }
        }
    }

    /// The most lines the short side keeps. Never upscales.
    enum Resolution: String, Codable, CaseIterable, Sendable {
        case original, p2160, p1080, p720, p480

        /// Custom…'s order.
        static let choices: [Resolution] = [.original, .p2160, .p1080, .p720, .p480]

        /// The short side in pixels, or nil to keep the source's.
        var lines: Int? {
            switch self {
            case .original: nil
            case .p2160: 2160
            case .p1080: 1080
            case .p720: 720
            case .p480: 480
            }
        }

        var label: String {
            switch self {
            case .original: "Original"
            case .p2160: "2160p (4K)"
            case .p1080: "1080p"
            case .p720: "720p"
            case .p480: "480p"
            }
        }
    }

    enum Codec: String, Codable, CaseIterable, Sendable {
        /// Plays everywhere.
        case h264
        /// About 40 % smaller; newer devices.
        case hevc

        var label: String { self == .h264 ? "H.264" : "HEVC" }
    }

    /// The most frames per second. Never raises it.
    enum FrameRate: String, Codable, CaseIterable, Sendable {
        case original, fps60, fps30, fps24

        static let choices: [FrameRate] = [.original, .fps60, .fps30, .fps24]

        var framesPerSecond: Double? {
            switch self {
            case .original: nil
            case .fps60: 60
            case .fps30: 30
            case .fps24: 24
            }
        }

        var label: String {
            switch self {
            case .original: "Original"
            case .fps60: "60 fps"
            case .fps30: "30 fps"
            case .fps24: "24 fps"
            }
        }
    }

    enum Audio: String, Codable, CaseIterable, Sendable {
        case keep, mono, remove

        var label: String {
            switch self {
            case .keep: "Keep"
            case .mono: "Mono"
            case .remove: "Remove"
            }
        }
    }

    var sizeLimit: SizeLimit = .none
    var resolution: Resolution = .p1080
    /// Five steps from Smaller (1) to Better (5).
    var quality: Int = 3
    var codec: Codec = .h264
    var frameRate: FrameRate = .original
    var audio: Audio = .keep
}

/// How a photo is made smaller.
nonisolated struct PhotoSettings: Codable, Equatable, Sendable {
    /// The most pixels the longest side keeps. Never upscales.
    enum LongestSide: String, Codable, CaseIterable, Sendable {
        case original, px4096, px2048, px1080, px720

        static let choices: [LongestSide] = [.original, .px4096, .px2048, .px1080, .px720]

        var pixels: Int? {
            switch self {
            case .original: nil
            case .px4096: 4096
            case .px2048: 2048
            case .px1080: 1080
            case .px720: 720
            }
        }

        var label: String { pixels.map { "\($0) px" } ?? "Original" }
    }

    enum Format: String, Codable, CaseIterable, Sendable {
        case jpeg, heic, png

        var label: String { rawValue.uppercased() }

        /// "jpg", "heic", "png".
        var fileExtension: String { self == .jpeg ? "jpg" : rawValue }

        var type: UTType {
            switch self {
            case .jpeg: .jpeg
            case .heic: .heic
            case .png: .png
            }
        }
    }

    var longestSide: LongestSide = .px2048
    var format: Format = .jpeg
    /// Five steps from Smaller (1) to Better (5). Ignored for PNG.
    var quality: Int = 3
    /// Off: the copy leaves out where the photo was taken.
    var keepLocation = false
    /// Presets only ("Up to 20 MB"): the quality is lowered until the file fits. Custom… has no such row.
    var sizeLimit: VideoSettings.SizeLimit = .none
    /// Presets only: the most pixels across the picture keeps, however tall it is. It works on top
    /// of `longestSide`. Optional, so settings saved before it existed still load.
    var maxWidth: Int?
}

/// Everything a compression needs to know, for whichever kind of file comes.
nonisolated struct CompressSettings: Codable, Equatable, Sendable {
    var video = VideoSettings()
    var photo = PhotoSettings()
}

/// What Custom… remembers between uses: the settings, and whether the result is sent afterwards.
/// Not a preset.
nonisolated struct CustomSettings: Codable, Equatable, Sendable {
    var compress = CompressSettings()
    /// "Then send with quickUschovna".
    var thenSend = false
}

// MARK: Videos that already fit

nonisolated extension VideoSettings {
    /// Whether these settings could leave any video alone (`AlreadyFits`). They need a size limit
    /// to be under, which is what makes a file good enough: Instagram's preset has none, and there
    /// the bitrate is the point. And they mustn't ask for something an original doesn't have:
    /// another codec, changed sound, or a quality below the usual, which is asking for a smaller
    /// file.
    var canLeaveAlone: Bool {
        sizeLimit.bytes != nil && codec == .h264 && audio == .keep && quality >= 3
    }

    /// What can be told of a file without opening it: an MP4 by its name, no bigger than the
    /// limit. The zone goes by this, so it doesn't warn about a video that may well be fine as it
    /// is; `AlreadyFits.check` has the whole answer after the drop.
    func mayLeaveAlone(_ url: URL, bytes: Int64) -> Bool {
        guard canLeaveAlone, let limit = sizeLimit.bytes, bytes > 0, bytes <= limit else { return false }
        return UTType(filenameExtension: url.pathExtension) == .mpeg4Movie
    }
}

// MARK: Presets

/// A named set of settings with a drop target of its own in the zone: one of the three Essentials
/// ships with, or one the user kept from Custom… (`KeptPreset`).
nonisolated struct CompressPreset: Identifiable, Equatable, Sendable {
    /// "discord", "instagram", "email", or an ID of its own for one the user kept; "custom" is
    /// `CompressPreset.customID`.
    let id: String
    /// "Discord". Also what goes in a result's name: "report (Discord).mp4".
    let name: String
    /// Under the name on its tile while videos are dragged: "Up to 20 MB", "1080p".
    let videoHint: String
    /// The same while only photos are dragged: "Up to 20 MB", "1080 px wide".
    let photoHint: String
    let settings: CompressSettings

    /// What Recent and the status lines call a Custom… compression's preset.
    static let customID = "custom"
    static let customName = "Custom"

    /// The presets Essentials ships with, in the order they start in. They can be moved but not
    /// changed or deleted, so a new version can follow a service's new limit.
    static let shipped: [CompressPreset] = [
        // Discord's limit for free accounts, 20 MB since August 2026. 30 fps and 1080p at most, so
        // the bitrate goes to detail.
        CompressPreset(
            id: "discord", name: "Discord", videoHint: "Up to 20 MB", photoHint: "Up to 20 MB",
            settings: CompressSettings(
                video: VideoSettings(sizeLimit: .megabytes(20), resolution: .p1080, quality: 3, codec: .h264, frameRate: .fps30, audio: .keep),
                photo: PhotoSettings(longestSide: .px4096, format: .jpeg, quality: 4, keepLocation: false, sizeLimit: .megabytes(20)))),
        // Instagram re-encodes everything, so the goal is a clean 1080p source, not a tiny file. It
        // keeps photos up to 1080 px wide, so it's the width that's capped: a photo on its side and
        // an upright one both come out as wide as Instagram shows them.
        CompressPreset(
            id: "instagram", name: "Instagram", videoHint: "1080p", photoHint: "1080 px wide",
            settings: CompressSettings(
                video: VideoSettings(sizeLimit: .none, resolution: .p1080, quality: 4, codec: .h264, frameRate: .fps30, audio: .keep),
                photo: PhotoSettings(longestSide: .original, format: .jpeg, quality: 4, keepLocation: false, sizeLimit: .none, maxWidth: 1080))),
        // iCloud Mail and Outlook.com take messages of up to 20 MB, and an attachment grows by a
        // third on its way into one: 15 MB is what still fits.
        CompressPreset(
            id: "email", name: "Email", videoHint: "Up to 15 MB", photoHint: "Up to 15 MB",
            settings: CompressSettings(
                video: VideoSettings(sizeLimit: .megabytes(15), resolution: .p1080, quality: 3, codec: .h264, frameRate: .fps30, audio: .keep),
                photo: PhotoSettings(longestSide: .px2048, format: .jpeg, quality: 3, keepLocation: false, sizeLimit: .megabytes(15)))),
    ]

    /// The preset with this ID among the shipped ones.
    static func shipped(_ id: String) -> CompressPreset? {
        shipped.first { $0.id == id }
    }

    /// "Discord" for "discord", "Custom" for `customID` and for a preset that isn't known here:
    /// one the user kept and has deleted since.
    static func name(for id: String) -> String {
        shipped(id)?.name ?? customName
    }

    /// The user kept it from Custom…, so it can be deleted.
    var isKept: Bool { Self.shipped(id) == nil }
}

/// Settings the user kept from Custom… under a name of their own ("Keep as Preset").
nonisolated struct KeptPreset: Codable, Equatable, Sendable {
    /// "kept-" and a UUID: never one of the shipped presets' IDs, now or later.
    var id: String
    var name: String
    var settings: CompressSettings

    init(id: String = "kept-\(UUID().uuidString)", name: String, settings: CompressSettings) {
        self.id = id
        self.name = name
        self.settings = settings
    }

    /// As the zone and the panel show it, with hints that say the most telling thing about the
    /// settings: the size limit, else how big the picture may be, else the format.
    var preset: CompressPreset {
        let video = settings.video, photo = settings.photo
        let videoHint = video.sizeLimit != .none ? video.sizeLimit.label
            : video.resolution != .original ? video.resolution.label : video.codec.label
        let photoHint = photo.longestSide != .original ? photo.longestSide.label : photo.format.label
        return CompressPreset(id: id, name: name, videoHint: videoHint, photoHint: photoHint, settings: settings)
    }
}

/// What the presets' names may be, and what the list holds.
nonisolated enum PresetRules {
    /// The most presets there can be: as many as the zone has room for, so every preset can be
    /// dropped on.
    static let most = 6
    /// The big tiles: the first presets of the list.
    static let bigTiles = 3
    /// The longest name that's never cut inside a result's name (`Format.splitName` keeps
    /// " (name).mp4" whole up to here).
    static let longestName = 14

    /// The name as it would be kept: without spaces at its ends or doubled inside.
    static func tidy(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Why a name can't be used, or nil if it can. It becomes part of file names, in parentheses,
    /// which rules out a few characters.
    static func problem(with name: String, among presets: [CompressPreset]) -> String? {
        let name = tidy(name)
        if name.isEmpty { return "Give it a name." }
        if name.count > longestName { return "Up to \(longestName) characters." }
        if name.contains(where: { "/:()\\".contains($0) || $0.unicodeScalars.contains { $0.properties.generalCategory == .control } }) {
            return "It goes in file names, so no / : \\ ( or )."
        }
        let taken = presets.map(\.name) + [CompressPreset.customName]
        if let same = taken.first(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            return "There’s already a “\(same)”."
        }
        return nil
    }
}

// MARK: What can be compressed

/// The two kinds of file the Compressor takes. Anything else, a folder or a PDF, is only offered
/// sending.
nonisolated enum MediaKind: String, Codable, Sendable {
    case video, image

    /// By the file's type alone, so it's safe during a drag: nothing is opened.
    static func of(_ url: URL) -> MediaKind? {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .image) { return .image }
        return nil
    }
}

/// What's known about a file before it's compressed. During a drag only the size is certain; the
/// rest comes from Spotlight if it has it, or from reading the file once a drop has granted access.
nonisolated struct MediaInfo: Equatable, Sendable {
    var url: URL
    var kind: MediaKind
    var bytes: Int64
    /// Seconds, for a video.
    var duration: Double?
    /// As displayed, after any rotation.
    var pixelWidth: Int?
    var pixelHeight: Int?
    var framesPerSecond: Double?
    var hasAudio: Bool?
}

// MARK: Names

/// How results are named. Pure, so the zone can say "report (Discord).mp4" before the drop.
nonisolated enum OutputNaming {
    /// "report (Discord).mp4" for "report.mov": the original's name, the preset's in parentheses,
    /// and the extension of what comes out. Without a label, for a conversion, it's "report.mp4":
    /// the extension says all there is to say.
    static func fileName(for original: URL, label: String?, kind: MediaKind, settings: CompressSettings) -> String {
        let stem = original.deletingPathExtension().lastPathComponent
        let fileExtension = kind == .video ? "mp4" : settings.photo.format.fileExtension
        return "\(stem)\(label.map { " (\($0))" } ?? "").\(fileExtension)"
    }

    /// The new folder several results go into: "04.10.2026:09.41", from the time of the drop,
    /// 24-hour and zero-padded, in the Mac's time zone. Finder shows the colon as a slash, as it
    /// does for every file name.
    static func folderName(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.day, .month, .year, .hour, .minute], from: date)
        func pad(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
        return "\(pad(parts.day)).\(pad(parts.month)).\(parts.year ?? 0):\(pad(parts.hour)).\(pad(parts.minute))"
    }

    /// `name`, or if it's taken, `name` with " 2", " 3"… as Finder names a copy: before a file's
    /// extension ("report (Discord) 2.mp4"), or at the end of a folder's name, whose dots aren't
    /// an extension ("04.10.2026:09.41 2"). `isTaken` is asked about each candidate.
    static func unique(_ name: String, isFolder: Bool = false, isTaken: (String) -> Bool) -> String {
        guard isTaken(name) else { return name }
        var base = Substring(name), suffix = Substring("")
        if !isFolder, let dot = name.lastIndex(of: "."), dot != name.startIndex {
            base = name[..<dot]
            suffix = name[dot...]
        }
        var number = 2
        while isTaken("\(base) \(number)\(suffix)") { number += 1 }
        return "\(base) \(number)\(suffix)"
    }
}

// MARK: The service

/// One drop on a preset or a format, or one Custom… run: every file is compressed on its own, into
/// a file of its own.
nonisolated struct CompressRequest: Sendable {
    /// Videos and images, as dropped.
    var items: [URL]
    var settings: CompressSettings
    /// The preset's name, or "Custom": what goes in the results' names, except a conversion's.
    var label: String
    /// When the files were dropped, for the folder several results go into.
    var date: Date
    /// A video that's already what the settings would make of it is left alone, and the original
    /// itself is its result (`AlreadyFits`). For the presets; Custom…'s settings were picked for
    /// the files at hand, so there everything is compressed.
    var keepsWhatFits = false
    /// The files are wanted in another format (`Conversion`), not smaller. Results have the
    /// originals' names with the new extension, a video that only needs another container isn't
    /// encoded again, and a file that already has the format is its own result
    /// (`AlreadyFits.isConverted`).
    var converts = false

    /// What goes in the results' names, in parentheses.
    var nameLabel: String? { converts ? nil : label }
}

/// What a running compression reports, on the main actor.
nonisolated enum CompressEvent: Sendable, Equatable {
    /// Reading a file before it compresses: `name` is the file's.
    case reading(name: String)
    /// How far along the whole request is, from 0 to 1, a few times a second. It never goes back.
    case progress(Double)
}

/// One compressed file, next to its original or in the request's new folder.
nonisolated struct CompressedFile: Equatable, Sendable {
    var url: URL
    var bytes: Int64
    var originalBytes: Int64
    /// Nothing was made: it already fit, or already had the format, and this is the original,
    /// where it was. It's the user's file, so nothing here may ever move it or remove it.
    var isOriginal = false
}

/// What a finished request made.
nonisolated struct CompressResult: Equatable, Sendable {
    /// In the order of the request's items.
    var files: [CompressedFile]
    /// The new folder the files are in, when several were made; nil for one file, which is next
    /// to its original.
    var folder: URL?
    /// How many of the files are originals that were fine as they are.
    var keptCount: Int { files.count { $0.isOriginal } }

    var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }
    var originalBytes: Int64 { files.reduce(0) { $0 + $1.originalBytes } }
}

/// Why a compression stopped for good. Whatever it had written is removed, and the originals are
/// as they were.
nonisolated enum CompressFailure: Error, Sendable, Equatable {
    /// The file can't be read, isn't a video or image after all, or is copy-protected.
    case unreadable(name: String)
    /// Even at the lowest quality it's bigger than the size limit.
    case wontFit(name: String, limitBytes: Int64, bestBytes: Int64)
    /// The disk is full.
    case noSpace
    /// macOS wouldn't let the app write next to the original.
    case notAllowed(folder: String)
    /// The encoder failed in some other way.
    case failed(name: String, detail: String)
}

/// One request's compression. `run` is called once.
protocol CompressSession: AnyObject {
    /// Compresses the request's files one after another and returns what it made. Throws
    /// `CompressFailure`, or `CancellationError` when the calling task is cancelled; either way no
    /// partial file is left behind. Never changes, moves or deletes an original. Must not block the
    /// main actor.
    func run(onEvent: @escaping @MainActor (CompressEvent) -> Void) async throws -> CompressResult
}

/// Makes compressions, and says beforehand about how big their results will be. The real one is
/// `MediaCompressor`; Debug builds also have a simulated one.
protocol CompressService {
    /// What can be known without opening the file: its kind and size, and whatever Spotlight has
    /// for it. Safe during a drag, when the files aren't the app's to read yet.
    nonisolated func quickInfo(for url: URL) async -> MediaInfo?

    /// Reads the file for its exact duration, size and frame rate. Only after a drop or a Quick
    /// Action has granted access to it.
    nonisolated func probe(_ url: URL) async -> MediaInfo?

    /// About how many bytes the result will be. A guess when `info` has only the file's size.
    nonisolated func estimatedBytes(for info: MediaInfo, settings: CompressSettings) -> Int64

    func makeSession(for request: CompressRequest) -> CompressSession
}
