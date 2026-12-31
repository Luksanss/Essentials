#if DEBUG
import Foundation

/// A stand-in for the Compressor in Debug builds (`--simulate`), so every flow can be tried
/// without encoding anything. A compression takes as long as its originals' size at
/// `bytesPerSecond` says, reports progress on the way, and "makes" small placeholder files with
/// the results' real names, so the clipboard, Recent and Show in Finder have something to hold.
/// The placeholders go into a temporary folder, never next to the originals: a simulated run
/// leaves nothing among the user's files. Sizes are estimated as the prototype estimates them
/// (`czOut` and `custOut`), so the design's sample numbers come out: a 2.4 GB video is "about
/// 19.2 MB" for Discord and "About 431.5 MB" with Custom…'s defaults.
final class SimulatedCompressService: CompressService {
    /// Bytes of original compressed per second.
    var bytesPerSecond: Double
    /// How long "Reading “…”…" lasts before the first file compresses, and how often progress is
    /// reported. The model's tests shorten both.
    var readingTime: Duration = .milliseconds(600)
    var step: Duration = .milliseconds(100)
    /// The next compression fails with this once it's `failAt` of the way through, and the one
    /// after runs normally again (`DebugControl`'s `failcompress`).
    var nextFailure: CompressFailure?
    var failAt = 0.5
    /// Where the placeholders go: a folder per compression under this one.
    let outputRoot: URL
    /// How many compressions have started.
    private(set) var sessionCount = 0

    init(megabytesPerSecond: Double = 240,
         outputRoot: URL = FileManager.default.temporaryDirectory.appending(path: "Essentials-simulated-compress", directoryHint: .isDirectory)) {
        bytesPerSecond = megabytesPerSecond * 1_000_000
        self.outputRoot = outputRoot
    }

    /// Only what a drag may know: the kind from the file's type and the size from its metadata.
    nonisolated func quickInfo(for url: URL) async -> MediaInfo? {
        guard let kind = MediaKind.of(url) else { return nil }
        return MediaInfo(url: url, kind: kind, bytes: FileMeasure.fileSize(of: url))
    }

    /// The same, with the duration the prototype assumes for a video: its size at 40 Mbit/s.
    nonisolated func probe(_ url: URL) async -> MediaInfo? {
        guard var info = await quickInfo(for: url) else { return nil }
        if info.kind == .video { info.duration = Double(info.bytes) * 8 / 40_000_000 }
        return info
    }

    /// The prototype's `custOut`, over whatever settings are given: a bitrate from the resolution,
    /// the quality step, the codec and the frame rate, capped by the original's size and by 96 %
    /// of a size limit; for a photo, a typical size for its longest side. A video too long for its
    /// limit comes out over it, at the least a video can be: 150 kbit/s, which the prototype
    /// doesn't have. (Of the design's samples that's only the 45 GB one.)
    nonisolated func estimatedBytes(for info: MediaInfo, settings: CompressSettings) -> Int64 {
        let qualityFactor = [0.5, 0.7, 1, 1.35, 1.8]
        let original = Double(info.bytes)
        switch info.kind {
        case .video:
            let video = settings.video
            let duration = info.duration ?? original * 8 / 40_000_000
            let megabits: Double = switch video.resolution {
            case .original: 16
            case .p2160: 18
            case .p1080: 7
            case .p720: 3.5
            case .p480: 1.6
            }
            let frames: Double = switch video.frameRate {
            case .original, .fps60: 1
            case .fps30: 0.62
            case .fps24: 0.52
            }
            let audio: Double = switch video.audio {
            case .keep: 192_000
            case .mono: 96_000
            case .remove: 0
            }
            let bitrate = megabits * 1_000_000 * qualityFactor[min(max(video.quality, 1), 5) - 1]
                * (video.codec == .hevc ? 0.6 : 1) * frames + audio
            var bytes = min(original, duration * bitrate / 8)
            if let limit = video.sizeLimit.bytes {
                let least = duration * 150_000 / 8
                bytes = least > Double(limit) ? least : min(bytes, Double(limit) * 0.96)
            }
            return Int64(bytes)
        case .image:
            let photo = settings.photo
            let typical: Double = switch photo.longestSide {
            // Instagram's 1080 px across.
            case .original where photo.maxWidth != nil: 260_000
            case .original: original * 0.85
            case .px4096: 2_200_000
            case .px2048: 750_000
            case .px1080: 260_000
            case .px720: 130_000
            }
            var bytes = typical * qualityFactor[min(max(photo.quality, 1), 5) - 1]
                * (photo.format == .heic ? 0.55 : photo.format == .png ? 4 : 1)
            if photo.format != .png { bytes = min(bytes, original) }
            if let limit = photo.sizeLimit.bytes { bytes = min(bytes, Double(limit) * 0.96) }
            return Int64(bytes)
        }
    }

    /// Whether a video already fits: here, any MP4 under the limit. The real compressor looks
    /// inside the file too (`AlreadyFits`).
    func alreadyFits(_ url: URL, bytes: Int64, settings: VideoSettings) -> Bool {
        guard url.pathExtension.lowercased() == "mp4", let limit = settings.sizeLimit.bytes else { return false }
        return bytes <= limit && settings.codec == .h264 && settings.quality >= 3
    }

    func makeSession(for request: CompressRequest) -> CompressSession {
        sessionCount += 1
        let failure = nextFailure
        nextFailure = nil
        return SimulatedCompressSession(request: request, service: self, failure: failure)
    }
}

/// One simulated compression.
private final class SimulatedCompressSession: CompressSession {
    private let request: CompressRequest
    private let service: SimulatedCompressService
    private let failure: CompressFailure?
    /// Everything this compression writes is under here, so cancelling or failing removes it whole.
    private let directory: URL

    init(request: CompressRequest, service: SimulatedCompressService, failure: CompressFailure?) {
        self.request = request
        self.service = service
        self.failure = failure
        directory = service.outputRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    /// "Compresses" the request's files, and if it's cancelled or fails, removes what it had
    /// written.
    func run(onEvent: @escaping @MainActor (CompressEvent) -> Void) async throws -> CompressResult {
        do {
            return try await compress(onEvent)
        } catch {
            // Nothing partial is left behind, as the real compressor promises.
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    /// The files one after another: each takes its size's worth of time, then gets its placeholder
    /// under the result's real name, in a dated folder when there are several.
    private func compress(_ onEvent: @escaping @MainActor (CompressEvent) -> Void) async throws -> CompressResult {
        let sizes = request.items.map { FileMeasure.fileSize(of: $0) }
        let kept = zip(request.items, sizes).map {
            request.converts ? request.settings.isFormat(of: $0)
                : request.keepsWhatFits && service.alreadyFits($0, bytes: $1, settings: request.settings.video)
        }
        let total = Double(max(zip(sizes, kept).reduce(0) { $0 + ($1.1 ? 0 : $1.0) }, 1))
        let stepSeconds = Double(service.step.components.attoseconds) / 1e18 + Double(service.step.components.seconds)
        let several = kept.count { !$0 } > 1
        let folder = several
            ? directory.appending(path: OutputNaming.folderName(for: request.date), directoryHint: .isDirectory)
            : nil
        try FileManager.default.createDirectory(at: folder ?? directory, withIntermediateDirectories: true)

        var files: [CompressedFile] = []
        var names: Set<String> = []
        var done = 0.0
        for (index, item) in request.items.enumerated() {
            guard !kept[index] else {
                files.append(CompressedFile(url: item, bytes: sizes[index], originalBytes: sizes[index], isOriginal: true))
                continue
            }
            onEvent(.reading(name: item.lastPathComponent))
            if done == 0 { try await Task.sleep(for: service.readingTime) }
            guard let info = await service.probe(item) else {
                throw CompressFailure.unreadable(name: item.lastPathComponent)
            }
            let size = service.estimatedBytes(for: info, settings: request.settings)
            if info.kind == .video, let limit = request.settings.video.sizeLimit.bytes, size > limit {
                throw CompressFailure.wontFit(name: item.lastPathComponent, limitBytes: limit, bestBytes: size)
            }
            let end = done + Double(sizes[index])
            repeat {
                try await Task.sleep(for: service.step)
                done = min(end, done + service.bytesPerSecond * stepSeconds)
                if let failure, done / total >= service.failAt { throw failure }
                onEvent(.progress(done / total))
            } while done < end
            let name = OutputNaming.unique(
                OutputNaming.fileName(for: item, label: request.nameLabel, kind: info.kind, settings: request.settings),
                isTaken: { names.contains($0.lowercased()) })
            names.insert(name.lowercased())
            let output = (folder ?? directory).appending(path: name)
            try Data("Essentials simulated \(request.label) copy of \(item.lastPathComponent)\n".utf8).write(to: output)
            files.append(CompressedFile(url: output, bytes: size, originalBytes: sizes[index]))
        }
        if let failure { throw failure }
        return CompressResult(files: files, folder: folder)
    }
}
#endif
