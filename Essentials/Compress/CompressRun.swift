import AVFoundation
import Foundation
import Synchronization
import os

/// Reports a run's events from whichever thread the work is on. Progress only ever goes forward,
/// and at most ten times a second.
nonisolated final class CompressProgress: Sendable {
    private struct State {
        var reported = -1.0
        var lastReport: ContinuousClock.Instant?
    }

    private let state = Mutex(State())
    private let events: AsyncStream<CompressEvent>.Continuation

    init(events: AsyncStream<CompressEvent>.Continuation) {
        self.events = events
    }

    func reading(_ name: String) {
        events.yield(.reading(name: name))
    }

    /// `fraction` of the whole request is done. `always` skips the ten-a-second limit, for the
    /// moments that shouldn't be missed: a file finished, the run finished.
    func report(_ fraction: Double, always: Bool = false) {
        let value = min(1, max(0, fraction))
        let isDue = state.withLock { state in
            guard value > state.reported else { return false }
            let now = ContinuousClock.now
            if !always, let last = state.lastReport, now - last < .milliseconds(100) { return false }
            state.reported = value
            state.lastReport = now
            return true
        }
        if isDue { events.yield(.progress(value)) }
    }
}

/// What a run can be told besides its request. The app uses the defaults; the tests change them to
/// see what they otherwise couldn't.
nonisolated struct CompressTuning: Sendable {
    /// Gives the folder a run keeps its unfinished files in, given the folder its results will
    /// land in. The run removes it when it ends, however it ends.
    var makeScratch: @Sendable (URL) -> URL = CompressRun.makeScratch(for:)
    /// The share of a size limit's budget a video's first encode plans with. Above 1, the first
    /// try comes out over the limit, which is the only way to watch the second.
    var firstBudgetScale = 1.0
}

/// The work of one request, off the main actor: every file compressed in turn into a temporary
/// place, then moved next to its original or into the request's new folder.
///
/// **Nothing half-made reaches the user's folder.** A result is written under the system's
/// item-replacement directory for the destination's volume (`…/T/TemporaryItems/NSIRD_…` on the
/// startup disk, `.TemporaryItems` on another volume) and renamed into place once it's whole, which
/// on one volume is a single step. If the run fails or is cancelled, the results it had already
/// put in place are removed again, and so is the folder it made if nothing else is in it. An
/// original is only ever read, one that already fits and stands for its own result included: it's
/// never among the files a failed run removes.
nonisolated enum CompressRun {
    /// How many times a video is encoded to get under its size limit before giving up.
    static let attempts = 3
    /// The first encode of a video fills this much of its share of the bar; a second or third try
    /// only gets the slivers after it, so the bar never has to go back.
    static let attemptSpans: [ClosedRange<Double>] = [0...0.97, 0.97...0.985, 0.985...0.995]

    /// One of the request's files.
    private struct Item {
        let url: URL
        let name: String
        let bytes: Int64
        /// It already fits, or already has the format (`AlreadyFits`): there's nothing to make of it.
        var isKept = false
        /// Its part of the bar: files share it by size, which is about how long each takes.
        var weight: Double { isKept ? 0 : Double(max(bytes, 1)) }
    }

    /// Where in an item's handling something went wrong, which decides what the failure means: a
    /// permission error while reading is about the original, while placing it's about the folder.
    private enum Stage {
        case reading, encoding, placing
    }

    /// An error with what it happened to.
    private struct Trouble: Error {
        let error: any Error
        let item: Item
        let stage: Stage
    }

    @concurrent static func perform(_ request: CompressRequest, progress: CompressProgress,
                                    tuning: CompressTuning = CompressTuning()) async throws -> CompressResult {
        var items = request.items.map { url in
            Item(url: url, name: url.lastPathComponent, bytes: MediaProbe.fileSize(url) ?? 0)
        }
        if request.keepsWhatFits || request.converts {
            // Known for all of them first, because where the results go depends on how many
            // there will be.
            for index in items.indices {
                items[index].isKept = request.converts
                    ? await AlreadyFits.isConverted(items[index].url, settings: request.settings)
                    : await AlreadyFits.check(items[index].url, bytes: items[index].bytes, settings: request.settings.video)
            }
            guard !Task.isCancelled else { throw CancellationError() }
        }
        let toMake = items.filter { !$0.isKept }
        guard let last = toMake.last else {
            // Nothing to make: the originals are the result. (Or nothing was asked for.)
            compressLog.info("\(items.count, privacy: .public) file(s) are fine as they are")
            if !items.isEmpty { progress.report(1, always: true) }
            return CompressResult(files: items.map(kept), folder: nil)
        }
        let isSeveral = toMake.count > 1
        // One result lands next to its original; several go into a new folder beside the last.
        let parent = last.url.deletingLastPathComponent()
        let total = items.reduce(0) { $0 + $1.weight }
        var placed: [URL] = []
        var folder: URL?
        var scratch: URL?
        defer {
            if let scratch { try? FileManager.default.removeItem(at: scratch) }
        }

        do {
            try checkAccess(to: parent)
            let scratchFolder = tuning.makeScratch(parent)
            scratch = scratchFolder
            var files: [CompressedFile] = []
            var done = 0.0
            for item in items {
                try Task.checkCancellation()
                guard !item.isKept else {
                    files.append(kept(item))
                    continue
                }
                progress.reading(item.name)
                guard let kind = MediaKind.of(item.url) else { throw CompressFailure.unreadable(name: item.name) }
                let name = OutputNaming.fileName(for: item.url, label: request.nameLabel, kind: kind, settings: request.settings)
                let temporary = scratchFolder.appending(path: "\(UUID().uuidString).\((name as NSString).pathExtension)")
                let base = done, weight = item.weight
                let bytes: Int64
                switch kind {
                case .video:
                    bytes = try await compressVideo(item, settings: request.settings.video, converts: request.converts, to: temporary,
                                                    budgetScale: tuning.firstBudgetScale) { fraction in
                        progress.report((base + weight * fraction) / total)
                    }
                case .image:
                    bytes = try compressPhoto(item, settings: request.settings.photo, converts: request.converts, to: temporary)
                }
                try Task.checkCancellation()
                do {
                    if isSeveral, folder == nil { folder = try makeFolder(for: request.date, in: parent) }
                    let destination = try place(temporary, in: folder ?? parent, named: name)
                    placed.append(destination)
                    files.append(CompressedFile(url: destination, bytes: bytes, originalBytes: item.bytes))
                } catch {
                    throw Trouble(error: error, item: item, stage: .placing)
                }
                done += weight
                progress.report(done / total, always: true)
            }
            progress.report(1, always: true)
            compressLog.info("Compressed \(toMake.count, privacy: .public) file(s) of \(files.count, privacy: .public): \(items.reduce(0) { $0 + $1.bytes }, privacy: .public) → \(files.reduce(0) { $0 + $1.bytes }, privacy: .public) bytes")
            return CompressResult(files: files, folder: folder)
        } catch {
            for url in placed { try? FileManager.default.removeItem(at: url) }
            if let folder { removeIfEmpty(folder) }
            let failure = failure(for: error, parent: parent)
            if failure is CancellationError {
                compressLog.info("Compression cancelled; \(placed.count, privacy: .public) finished file(s) removed")
            } else {
                // The kind is safe to show; the rest names files and folders.
                compressLog.error("Compression failed (\(kind(of: failure), privacy: .public)): \(String(describing: failure), privacy: .private)")
            }
            throw failure
        }
    }

    // MARK: One file

    /// An original that already fits, as its own result.
    private static func kept(_ item: Item) -> CompressedFile {
        CompressedFile(url: item.url, bytes: item.bytes, originalBytes: item.bytes, isOriginal: true)
    }

    /// Encodes a video into `temporary` and returns its size. Under a size limit, a result that
    /// comes out over it is encoded again with a smaller budget, up to `attempts` times in all.
    ///
    /// When it only `converts`, a video that can go into an MP4 as it is isn't encoded at all, and
    /// one that can't gets the bits it needs: a copy that's meant to be smaller is held under the
    /// original's own bitrate, which for an HEVC original is too little for H.264 to look the same.
    private static func compressVideo(_ item: Item, settings: VideoSettings, converts: Bool, to temporary: URL, budgetScale firstBudgetScale: Double,
                                      progress: @escaping @Sendable (Double) -> Void) async throws -> Int64 {
        let opened: VideoCompressor.Opened
        do {
            opened = try await VideoCompressor.open(item.url)
        } catch {
            throw Trouble(error: error, item: item, stage: .reading)
        }
        var source = opened.source
        if converts {
            do {
                if opened.canCopy, try await VideoCompressor.copy(opened, to: temporary, progress: progress) {
                    compressLog.info("Rewrapped a \(source.duration, privacy: .public) s video as MP4")
                    return MediaProbe.fileSize(temporary) ?? 0
                }
            } catch {
                throw Trouble(error: error, item: item, stage: .encoding)
            }
            source.videoBitsPerSecond = source.videoBitsPerSecond.map {
                $0 / VideoPlanner.sourceShare / (opened.isHEVC ? VideoPlanner.hevcFactor : 1)
            }
        }
        var budgetScale = firstBudgetScale
        var smallest: Int64?
        for attempt in 0..<attempts {
            let plan: VideoPlan
            switch VideoPlanner.plan(for: source, settings: settings, budgetScale: budgetScale) {
            case .success(let fitting):
                plan = fitting
            case .failure(let wontFit):
                compressLog.notice("A \(opened.source.duration, privacy: .public) s video can't fit \(wontFit.limitBytes, privacy: .public) bytes")
                throw CompressFailure.wontFit(name: item.name, limitBytes: wontFit.limitBytes, bestBytes: smallest ?? wontFit.bestBytes)
            }
            compressLog.info("""
                Encoding \(opened.source.width, privacy: .public)×\(opened.source.height, privacy: .public) \
                \(opened.source.duration, privacy: .public) s as \(plan.codec.rawValue, privacy: .public) \
                \(plan.width, privacy: .public)×\(plan.height, privacy: .public) at \(plan.videoBitsPerSecond, privacy: .public) bit/s, \
                audio \(plan.audio?.bitsPerSecond ?? 0, privacy: .public) bit/s, attempt \(attempt + 1, privacy: .public)
                """)
            let span = attemptSpans[min(attempt, attemptSpans.count - 1)]
            do {
                try await VideoCompressor.encode(opened, plan: plan, to: temporary) { fraction in
                    progress(span.lowerBound + (span.upperBound - span.lowerBound) * fraction)
                }
            } catch {
                throw Trouble(error: error, item: item, stage: .encoding)
            }
            let bytes = MediaProbe.fileSize(temporary) ?? 0
            guard let limit = settings.sizeLimit.bytes, bytes > limit else { return bytes }
            // The encoder ran over its bitrate. Aim lower by as much as it overshot, and a little more.
            smallest = min(smallest ?? bytes, bytes)
            try? FileManager.default.removeItem(at: temporary)
            budgetScale *= Double(limit) * VideoPlanner.limitMargin / Double(bytes) * 0.97
            compressLog.notice("The result was \(bytes, privacy: .public) bytes, over the limit of \(limit, privacy: .public); encoding again")
        }
        throw CompressFailure.wontFit(name: item.name, limitBytes: settings.sizeLimit.bytes ?? 0, bestBytes: smallest ?? 0)
    }

    /// Compresses a photo into `temporary` and returns its size.
    private static func compressPhoto(_ item: Item, settings: PhotoSettings, converts: Bool, to temporary: URL) throws -> Int64 {
        let opened: PhotoCompressor.Opened
        do {
            opened = try PhotoCompressor.open(item.url)
        } catch {
            throw Trouble(error: error, item: item, stage: .reading)
        }
        do {
            let data = try PhotoCompressor.compress(opened, settings: settings, originalBytes: item.bytes, mayGrow: converts)
            try data.write(to: temporary)
            return Int64(data.count)
        } catch let wontFit as PhotoCompressor.WontFit {
            throw CompressFailure.wontFit(name: item.name, limitBytes: wontFit.limitBytes, bestBytes: wontFit.bestBytes)
        } catch PhotoCompressor.PhotoError.notAnImage {
            // The header read as an image, the pixels didn't.
            throw Trouble(error: PhotoCompressor.PhotoError.notAnImage, item: item, stage: .reading)
        } catch {
            throw Trouble(error: error, item: item, stage: .encoding)
        }
    }

    // MARK: Places

    /// Fails early, before minutes of encoding, when the results couldn't be put where they belong.
    /// Listing the folder is also the app's first use of the folder itself (a dropped file can be
    /// read without it), which is when macOS asks for Desktop, Documents or Downloads
    /// (`../quickUschovna/docs/archive/handoffs/2026-10-04.md` § Protected folders): so the
    /// question comes at the drop rather than after the encode.
    private static func checkAccess(to parent: URL) throws(CompressFailure) {
        let path = parent.path(percentEncoded: false)
        guard let directory = opendir(path) else {
            // A folder that's gone or unreadable can't take a result either.
            throw .notAllowed(folder: parent.lastPathComponent)
        }
        _ = readdir(directory)
        closedir(directory)
        guard FileManager.default.isWritableFile(atPath: path) else { throw .notAllowed(folder: parent.lastPathComponent) }
    }

    /// A folder for a run's unfinished files, on the destination's volume so the final move is a
    /// rename. If the volume won't give one, the system's temporary folder does, and the move
    /// becomes a copy.
    static func makeScratch(for parent: URL) -> URL {
        if let url = try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: parent, create: true) {
            return url
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "Essentials-Compress-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Makes the dated folder several results go into: "04.10.2026:09.41", or with " 2", " 3"…
    private static func makeFolder(for date: Date, in parent: URL) throws -> URL {
        var lastError: any Error = CocoaError(.fileWriteFileExists)
        for _ in 0..<20 {
            let name = OutputNaming.unique(OutputNaming.folderName(for: date), isFolder: true) { exists($0, in: parent) }
            let url = parent.appending(path: name, directoryHint: .isDirectory)
            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
                return url
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                // Something took the name between the check and the making; pick the next.
                lastError = error
            }
        }
        throw lastError
    }

    /// Moves a finished file to `name` in `directory`, or to "name 2", "name 3"… when that's
    /// taken. Never replaces anything. (When the scratch folder had to be on another volume the
    /// move is a copy; `FileManager` takes back a copy that fails halfway, checked on a full disk.)
    private static func place(_ temporary: URL, in directory: URL, named name: String) throws -> URL {
        var lastError: any Error = CocoaError(.fileWriteFileExists)
        for _ in 0..<20 {
            let unique = OutputNaming.unique(name) { exists($0, in: directory) }
            let destination = directory.appending(path: unique, directoryHint: .notDirectory)
            do {
                try FileManager.default.moveItem(at: temporary, to: destination)
                return destination
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                // Something took the name between the check and the move; pick the next.
                lastError = error
            }
        }
        throw lastError
    }

    private static func exists(_ name: String, in directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: name).path(percentEncoded: false))
    }

    /// Removes the folder a failed run made, unless something that isn't the run's is in it.
    /// Finder's `.DS_Store` doesn't count.
    private static func removeIfEmpty(_ folder: URL) {
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? [".keep"]
        if contents.allSatisfy({ $0 == ".DS_Store" }) { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: Failures

    /// What the user is told for `error`: `CancellationError` for a cancelled run, else a
    /// `CompressFailure`.
    private static func failure(for error: any Error, parent: URL) -> any Error {
        if error is CancellationError || Task.isCancelled { return CancellationError() }
        if let failure = error as? CompressFailure { return failure }
        guard let trouble = error as? Trouble else {
            return CompressFailure.failed(name: "", detail: describe(error))
        }
        if trouble.error is CancellationError { return CancellationError() }
        if let failure = trouble.error as? CompressFailure { return failure }
        let codes = codes(of: trouble.error)
        if codes.contains(where: isOutOfSpace) { return CompressFailure.noSpace }
        switch trouble.stage {
        case .reading:
            return CompressFailure.unreadable(name: trouble.item.name)
        case .placing:
            if codes.contains(where: isDenied) { return CompressFailure.notAllowed(folder: parent.lastPathComponent) }
            return CompressFailure.failed(name: trouble.item.name, detail: describe(trouble.error))
        case .encoding:
            if trouble.error is VideoCompressor.SourceError { return CompressFailure.unreadable(name: trouble.item.name) }
            return CompressFailure.failed(name: trouble.item.name, detail: describe(trouble.error))
        }
    }

    /// The error and everything under it, as domain and code: AVFoundation wraps the POSIX error
    /// that says what really happened.
    private static func codes(of error: any Error) -> [(domain: String, code: Int)] {
        var result: [(String, Int)] = []
        var current: NSError? = error as NSError
        while let error = current, result.count < 8 {
            result.append((error.domain, error.code))
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return result
    }

    private static func isOutOfSpace(_ error: (domain: String, code: Int)) -> Bool {
        switch error.domain {
        case NSPOSIXErrorDomain: error.code == Int(ENOSPC) || error.code == Int(EDQUOT)
        case NSCocoaErrorDomain: error.code == CocoaError.fileWriteOutOfSpace.rawValue
        case AVFoundationErrorDomain: error.code == AVError.diskFull.rawValue
        default: false
        }
    }

    private static func isDenied(_ error: (domain: String, code: Int)) -> Bool {
        switch error.domain {
        case NSPOSIXErrorDomain: [Int(EPERM), Int(EACCES), Int(EROFS)].contains(error.code)
        case NSCocoaErrorDomain:
            [CocoaError.fileWriteNoPermission.rawValue, CocoaError.fileWriteVolumeReadOnly.rawValue,
             CocoaError.fileReadNoPermission.rawValue].contains(error.code)
        default: false
        }
    }

    private static func describe(_ error: any Error) -> String {
        if let error = error as? VideoCompressor.EncodeError { return error.description }
        if error is PhotoCompressor.PhotoError { return "The photo couldn't be written in this format" }
        let error = error as NSError
        return "\(error.localizedDescription) (\(error.domain) \(error.code))"
    }

    /// A failure's case without what it's about, for the log.
    private static func kind(of failure: any Error) -> String {
        switch failure as? CompressFailure {
        case .unreadable: "unreadable"
        case .wontFit: "won't fit"
        case .noSpace: "no space"
        case .notAllowed: "not allowed"
        case .failed: "failed"
        case nil: "other"
        }
    }
}
