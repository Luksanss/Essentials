import Foundation

/// One drop, and what's being done with it: the prototype's `mkJob`
/// (`design/prototype/Essentials-v1.dc.html`). A **send** uploads the items as one package, a
/// **compress** makes a smaller copy of each, and a **chain** compresses and then sends the copies
/// as one package. A job is in the compress stage or the upload stage; a chain moves from the
/// first to the second. `AppModel` runs the first job of each stage, so an upload and a
/// compression overlap but two of a kind never do.
nonisolated struct Job: Identifiable, Equatable, Sendable {
    /// What the drop asked for.
    enum Kind: Equatable, Sendable {
        case send, compress, chain
    }

    /// Which of the two workers the job belongs to now.
    enum Stage: Equatable, Sendable {
        case compress, upload
    }

    /// How far the job is within its stage: the prototype's `phase`.
    enum Phase: Equatable, Sendable {
        /// Waiting behind another job of its stage, or about to start.
        case queued
        /// Compress stage: a file is being read before it compresses.
        case reading
        case compressing
        /// Upload stage: its folders are being zipped, before anything is sent.
        case zipping
        /// Creating the package on Úschovna, or picking it up again after a pause or a retry.
        case connecting
        case uploading
        /// The network went away; the upload continues from `sent` when it's back.
        case reconnecting
        /// Úschovna failed. The job stays until Try Again or cancel.
        case failed
    }

    /// What a compression is asked to do. A send has none.
    struct Compression: Equatable, Sendable {
        /// "discord", `CompressPreset.customID` or `Conversion.recordID`.
        var presetID: String
        /// "Discord", "Custom", or a format's name: what goes in the status lines, and all but the
        /// last in the results' names.
        var label: String
        var settings: CompressSettings
        /// When the files were dropped: names the folder several results go into.
        var date: Date
        /// Set when the drop was on a format tile.
        var conversion: Conversion?
    }

    let id: UUID
    let kind: Kind
    var stage: Stage
    var phase: Phase = .queued
    /// The items as dropped. A send zips its folders before the upload.
    let items: [URL]
    /// What the user sees for the drop: the file's name, a folder's name plus ".zip", or "4 files".
    let label: String
    /// The items' size: what a send uploads (the zipped size once its folders are zipped), and what
    /// a compression starts from.
    var bytes: Int64

    // MARK: The compress stage

    let compression: Compression?
    /// The file "Reading “…”…" names: the first item until the compressor says which.
    var readingName: String
    /// How far along the compression is, from 0 to 1.
    var compressFraction: Double = 0
    /// Smoothed speed of the compression, as a share of the whole per second. Nil until there's
    /// enough to measure.
    var compressRate: Double?
    /// About how big the results will be, from the compressor's estimate: how long a chain's
    /// upload will take is worked out from it.
    var estimatedOutputBytes: Int64?
    /// What the compression made, once it has finished: a chain uploads these.
    var result: CompressResult?
    /// What the results are called: "report (Discord).mp4", or "6 files". Worked out from the
    /// items before the compression, and the real name after it.
    var outputLabel: String

    // MARK: The upload stage

    /// Where the job stands in the upload queue: lower goes first. A send gets its place when it's
    /// dropped, a chain when its compression finishes.
    var uploadOrder: Int?
    /// Bytes to send: `bytes` for a send, the results' size for a chain.
    var uploadBytes: Int64 = 0
    /// Bytes Úschovna has acknowledged, plus the chunk in flight.
    var sent: Int64 = 0
    /// For "Zipping “Raw footage”…": the folder's name, or "2 folders".
    var zipName = ""
    var zipDone: Int64 = 0
    var zipTotal: Int64 = 0
    /// Smoothed upload speed, for "3 min left". Nil until there's enough to measure.
    var bytesPerSecond: Double?
    /// For a chain: the share of the icon's ring its compression takes, the upload taking the
    /// rest, so one ring runs from empty to full across both steps. Fixed when the job starts.
    var chainSplit: Double?

    /// What the job is called while it uploads: a chain goes up under its results' name.
    var uploadLabel: String { kind == .chain ? outputLabel : label }

    var fractionSent: Double { uploadBytes > 0 ? min(1, Double(sent) / Double(uploadBytes)) : 0 }
    var fractionZipped: Double { zipTotal > 0 ? min(1, Double(zipDone) / Double(zipTotal)) : 0 }

    /// A send: one package, one link.
    static func send(items: [URL], label: String, bytes: Int64, uploadOrder: Int) -> Job {
        var job = Job(id: UUID(), kind: .send, stage: .upload, items: items, label: label, bytes: bytes,
                      compression: nil, readingName: "", outputLabel: label)
        job.uploadOrder = uploadOrder
        job.uploadBytes = bytes
        return job
    }

    /// A compression, or with `thenSend` a chain.
    static func compress(items: [URL], label: String, bytes: Int64, compression: Compression,
                         thenSend: Bool) -> Job {
        Job(id: UUID(), kind: thenSend ? .chain : .compress, stage: .compress, items: items, label: label,
            bytes: bytes, compression: compression, readingName: items.first?.lastPathComponent ?? "",
            outputLabel: Job.outputLabel(for: items, compression: compression))
    }

    /// "report (Discord).mp4" for one item, "6 files" for several: the prototype's `outLabel`.
    static func outputLabel(for items: [URL], compression: Compression) -> String {
        guard items.count == 1, let item = items.first else { return "\(items.count) files" }
        return OutputNaming.fileName(for: item, label: compression.conversion == nil ? compression.label : nil, kind: MediaKind.of(item) ?? .video,
                                     settings: compression.settings)
    }
}

/// An item an ⌥-drop set aside, waiting for Send or a drop without ⌥ (`AppModel.collected`).
nonisolated struct CollectedItem: Equatable, Sendable {
    let url: URL
    /// Measured when it was added.
    let bytes: Int64
}

/// A drop that waits for the first-run email bubble: sending needs the sender's address first.
nonisolated enum PendingDrop: Equatable, Sendable {
    /// `alone`: without what's collected (Send as Link).
    case send(items: [URL], alone: Bool = false)
    /// Compress, then send: the chain starts once the address is in.
    case chain(items: [URL], compression: Job.Compression)
}
