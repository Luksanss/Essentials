import Foundation
import os

// The job engine: the prototype's `tick`, with real work in place of its timers. Two workers run
// side by side, one for the upload stage and one for the compress stage; each takes the first job
// of its stage and the rest wait. The upload side is quickUschovna's, unchanged.

extension AppModel {
    // MARK: Who's running

    /// The job the compress worker is on, or will take next: the first one still compressing.
    var runningCompressJob: Job? {
        jobs.first { $0.stage == .compress }
    }

    /// The job the upload worker is on, or will take next: the one longest in the upload queue. A
    /// chain joins the queue when its compression finishes, behind whatever was dropped meanwhile.
    ///
    /// *Differs from the prototype,* which takes the first job in drop order: there, a chain that
    /// finished compressing would push in front of an upload already running.
    var runningUploadJob: Job? {
        jobs.filter { $0.stage == .upload }.min { ($0.uploadOrder ?? .max) < ($1.uploadOrder ?? .max) }
    }

    /// Starts work on the first job of each stage, unless something is already on it.
    func startWorkers() {
        startCompressWorker()
        startUploadWorker()
    }

    // MARK: Compressing

    /// Starts compressing the first job that's waiting to, unless a compression is already running.
    private func startCompressWorker() {
        guard compressWorker == nil, let job = runningCompressJob, let compression = job.compression else { return }
        let id = job.id
        // A preset leaves a video that already fits as it is; Custom…'s settings were chosen for
        // these files, so there it's done as asked. A conversion has a rule of its own.
        let converts = compression.conversion != nil
        let request = CompressRequest(items: job.items, settings: compression.settings,
                                      label: compression.label, date: compression.date,
                                      keepsWhatFits: !converts && compression.presetID != CompressPreset.customID, converts: converts)
        compressWorkerJobID = id
        compressWorker = Task {
            await self.runCompression(of: id, request: request)
            if self.compressWorkerJobID == id {
                self.compressWorker = nil
                self.compressWorkerJobID = nil
            }
            self.startWorkers()
        }
    }

    /// One job's compression, from "Reading…" to its result or its failure. The session does the
    /// work off the main actor and reports back here.
    private func runCompression(of id: UUID, request: CompressRequest) async {
        // Cancelled before it began: no session is made, so nothing can appear beside the originals.
        guard !Task.isCancelled, index(of: id) != nil else { return }
        update(id) { $0.phase = .reading }
        let session = compressService.makeSession(for: request)
        do {
            let result = try await session.run { [weak self] event in
                self?.handle(event, for: id)
            }
            // Cancelled as it finished: the copies are complete, so they stay where they are.
            guard !Task.isCancelled, index(of: id) != nil else { return }
            guard !result.files.isEmpty else {
                failCompression(of: id, CompressFailure.failed(name: request.items.first?.lastPathComponent ?? "", detail: "No result"))
                return
            }
            finishCompression(of: id, with: result)
        } catch {
            // Cancelled: the session removes whatever it had written; the model only cancels the
            // task. A session that says "cancelled" when nobody cancelled it has failed, and is
            // treated so: left in place, the job would be started over and over.
            guard !Task.isCancelled, index(of: id) != nil else {
                logger.info("Compression cancelled")
                return
            }
            failCompression(of: id, error)
        }
    }

    /// What a running compression reports: the file it's reading, or how far along it is.
    private func handle(_ event: CompressEvent, for id: UUID) {
        let now = Date.now
        update(id) { job in
            // A report that arrives after a chain has handed over to its upload is stale.
            guard job.stage == .compress else { return }
            switch event {
            case .reading(let name):
                job.readingName = name
                // Between two files the row keeps its progress instead of flickering back to
                // "Reading…": only the first read is a phase of its own, as in the prototype.
                if job.compressFraction == 0 { job.phase = .reading }
            case .progress(let fraction):
                job.phase = .compressing
                job.compressFraction = max(job.compressFraction, min(1, fraction))
                var meter = compressMeters[id] ?? SpeedMeter(window: timings.speedWindow, minimumSpan: timings.speedMinimumSpan)
                meter.add(job.compressFraction, at: now)
                compressMeters[id] = meter
                job.compressRate = meter.rate
            }
        }
        // What this job manages is the best guess for the next one. Not a conversion: a video that's
        // only rewrapped goes as fast as the disk.
        if let job = jobs.first(where: { $0.id == id }), job.compression?.conversion == nil, let rate = job.compressRate, job.bytes > 0 {
            speedGuess.compress = rate * Double(job.bytes)
        }
        updateRingLeader()
    }

    /// A compression is done. A chain hands its results over to the upload stage; a plain one is
    /// finished: its files go on the clipboard and into Recent, with a bubble or, while the panel
    /// is open, "✓ File copied" on its row.
    private func finishCompression(of id: UUID, with result: CompressResult) {
        guard let index = index(of: id) else { return }
        compressMeters[id] = nil
        logger.info("Compressed \(result.files.count, privacy: .public) file(s) from \(result.originalBytes, privacy: .public) to \(result.bytes, privacy: .public) bytes")
        if jobs[index].kind == .chain, result.bytes <= Limits.freePackageBytes {
            // The hand-over: the chain joins the upload queue, its results as the package's files.
            jobs[index].result = result
            jobs[index].outputLabel = Self.outputLabel(of: result)
            jobs[index].compressFraction = 1
            jobs[index].uploadBytes = result.bytes
            jobs[index].uploadOrder = nextUploadOrder()
            jobs[index].stage = .upload
            jobs[index].phase = .queued
            updateRingLeader()
            return
        }
        let job = jobs.remove(at: index)
        cleanUp(id)
        let urls = result.files.map(\.url)
        let record = HistoryRecord(id: UUID(), label: result.folder?.lastPathComponent ?? Self.outputLabel(of: result),
                                   bytes: result.bytes, date: .now,
                                   content: .files(urls: urls, folder: result.folder,
                                                   presetID: job.compression?.presetID ?? CompressPreset.customID),
                                   presetName: job.compression?.conversion == nil ? job.compression?.label : Conversion.recordName)
        addToHistory(record)
        if job.kind == .chain {
            // Too big to send after all, which only Custom… without a size limit can manage: the
            // copies are kept and listed, and the upload is refused as any other over 30 GB.
            logger.info("Refused to send the results: \(result.bytes, privacy: .public) bytes is over the limit")
            showBubble(.tooBig(bytes: result.bytes), for: timings.tooBigBubble)
        } else {
            copyToClipboard(files: urls)
            showDone()
            if isPanelOpen {
                flashCopied(record.id, for: timings.copiedRowAfterJob)
            } else {
                showBubble(.filesCopied(label: Self.outputLabel(of: result), bytes: result.bytes,
                                        originalBytes: result.originalBytes, files: urls, folder: result.folder, kept: result.keptCount,
                                        converted: Self.converted(job, result)),
                           for: timings.copiedBubble)
            }
        }
        if jobs.isEmpty { isConfirmingQuit = false }
        updateActivity()
    }

    /// What a conversion changed the files to and from, for its bubble; nil for a compression.
    private static func converted(_ job: Job, _ result: CompressResult) -> Converted? {
        guard let conversion = job.compression?.conversion else { return nil }
        let made = zip(job.items, result.files).filter { !$1.isOriginal }
        let formats = Set(made.map { $0.0.pathExtension.uppercased() })
        return Converted(to: conversion, from: formats.count == 1 ? formats.first : nil)
    }

    /// "report (Discord).mp4" for one result, "6 files" for several.
    private static func outputLabel(of result: CompressResult) -> String {
        result.files.count == 1 ? (result.files.first?.url.lastPathComponent ?? "") : "\(result.files.count) files"
    }

    /// A compression that failed is taken off the list, with a bubble saying why for 5 s. While
    /// the panel is open no bubble shows, as with an upload's failure, so there the row just
    /// goes; the reason is in the log. Nothing is left behind: the session has removed whatever it
    /// had written.
    ///
    /// *Not in the design,* which has no failure for the Compressor.
    private func failCompression(of id: UUID, _ error: Error) {
        guard let index = index(of: id) else { return }
        let job = jobs.remove(at: index)
        cleanUp(id)
        // The failure names the file, so only its kind goes in the log for everyone to read.
        logger.error("Compression failed: \(Self.kind(of: error), privacy: .public) \(String(describing: error), privacy: .private)")
        let (title, line) = Self.failureWords(for: error, label: job.label, converts: job.compression?.conversion != nil)
        var failed = Bubble.failed(title: title, line: line)
        if case .wontFit = error as? CompressFailure, job.bytes <= Limits.freePackageBytes {
            failed = .wontFit(title: title, line: line, items: job.items)
        }
        if isPanelOpen {
            // No bubble while the panel is open, and the row is gone: the reason waits for the
            // panel to close (`closePanel`).
            missedFailure = failed
        } else {
            showFailure(failed)
        }
        if jobs.isEmpty { isConfirmingQuit = false }
        updateActivity()
    }

    /// A failure's kind, without the file's name or anything else of the user's.
    private static func kind(of error: Error) -> String {
        switch error as? CompressFailure {
        case .unreadable: "unreadable"
        case .wontFit(_, let limitBytes, let bestBytes): "won't fit: \(bestBytes) bytes at best for a limit of \(limitBytes)"
        case .noSpace: "no space"
        case .notAllowed: "not allowed"
        case .failed: "failed"
        case nil: "unexpected"
        }
    }

    /// What the failure bubble says. The design has no wording for these.
    static func failureWords(for error: Error, label: String, converts: Bool = false) -> (title: String, line: String) {
        func couldNot(_ name: String) -> String { "Couldn’t \(converts ? "convert" : "compress") \(Format.shortName(name))" }
        let wrong = "Something went wrong while \(converts ? "converting" : "compressing")."
        switch error as? CompressFailure {
        case .unreadable(let name):
            return (couldNot(name), "It isn’t a video or image this Mac can read.")
        case .wontFit(let name, let limitBytes, let bestBytes):
            return ("\(Format.shortName(name)) won’t fit in \(Format.size(limitBytes))",
                    "Even at the lowest quality it’s about \(Format.size(bestBytes)).")
        case .noSpace:
            return (couldNot(label), "There’s no room left on the disk.")
        case .notAllowed(let folder):
            return (couldNot(label), "Essentials isn’t allowed to save in “\(folder)”.")
        case .failed(let name, _):
            return (couldNot(name), wrong)
        case nil:
            return (couldNot(label), wrong)
        }
    }

    // MARK: Uploading

    /// Starts on the job at the head of the upload queue, unless an upload is already running or
    /// that job failed and is waiting for Try Again.
    private func startUploadWorker() {
        guard uploadWorker == nil, let job = runningUploadJob, job.phase != .failed else { return }
        let id = job.id
        uploadWorkerJobID = id
        uploadWorker = Task {
            await self.runUpload(of: id)
            if self.uploadWorkerJobID == id {
                self.uploadWorker = nil
                self.uploadWorkerJobID = nil
            }
            self.startWorkers()
        }
    }

    /// One job's upload, from zipping its folders to its link or its failure. The session is
    /// kept, so a second run after Try Again resumes it.
    private func runUpload(of id: UUID) async {
        do {
            let files = try await prepare(id)
            guard !Task.isCancelled, index(of: id) != nil else { return }
            let session = uploadSessions[id] ?? uploadService.makeSession(files: files, sender: senderEmail)
            uploadSessions[id] = session
            update(id) { $0.phase = .connecting }
            let link = try await session.run { [weak self] event in
                self?.handle(event, for: id)
            }
            guard index(of: id) != nil else { return }
            finishUpload(of: id, link: link)
        } catch {
            // As with a compression: "cancelled" only counts when the job really was.
            guard !Task.isCancelled, index(of: id) != nil else {
                logger.info("Upload cancelled")
                return
            }
            failUpload(of: id, error)
        }
    }

    /// Makes the job's files ready to send, once: a send's folders are zipped and its plain files
    /// go as they are; a chain's are what its compression made.
    private func prepare(_ id: UUID) async throws -> [UploadFile] {
        if let files = preparedFiles[id] { return files }
        guard let job = jobs.first(where: { $0.id == id }) else { throw CancellationError() }
        var files: [UploadFile] = []
        var names = UniqueNames()
        if let result = job.result {
            for file in result.files {
                files.append(UploadFile(url: file.url, name: names.claim(file.url.lastPathComponent), size: file.bytes))
            }
        } else {
            let folders = job.items.filter(FileMeasure.isDirectory)
            if !folders.isEmpty {
                let folderBytes = await FileMeasure.totalSize(of: folders)
                update(id) {
                    $0.phase = .zipping
                    $0.zipTotal = folderBytes
                    $0.zipDone = 0
                }
            }
            var zippedSoFar: Int64 = 0
            for item in job.items {
                try Task.checkCancellation()
                if FileMeasure.isDirectory(item) {
                    let base = zippedSoFar
                    let name = names.claim(item.lastPathComponent + ".zip")
                    let zip = try await Zipper.zip(folder: item, as: name, packageID: id) { [weak self] done in
                        self?.update(id) { $0.zipDone = min($0.zipTotal, base + done) }
                    }
                    zippedSoFar += await FileMeasure.totalSize(of: [item])
                    files.append(UploadFile(url: zip.url, name: name, size: zip.size))
                } else {
                    let size = await FileMeasure.totalSize(of: [item])
                    files.append(UploadFile(url: item, name: names.claim(item.lastPathComponent), size: size))
                }
            }
        }
        preparedFiles[id] = files
        let total = files.reduce(0) { $0 + $1.size }
        update(id) {
            $0.uploadBytes = total
            if $0.kind == .send { $0.bytes = total }
        }
        return files
    }

    /// What a running upload reports: connecting, bytes sent, or the network having gone.
    private func handle(_ event: UploadEvent, for id: UUID) {
        let now = Date.now
        update(id) { job in
            switch event {
            case .connecting(let sent):
                job.phase = .connecting
                job.sent = sent
                uploadMeters[id] = nil
                job.bytesPerSecond = nil
            case .progress(let sent):
                job.phase = .uploading
                job.sent = sent
                var meter = uploadMeters[id] ?? SpeedMeter(window: timings.speedWindow, minimumSpan: timings.speedMinimumSpan)
                meter.add(Double(sent), at: now)
                uploadMeters[id] = meter
                job.bytesPerSecond = meter.rate
            case .waitingForNetwork(let sent):
                job.phase = .reconnecting
                job.sent = sent
                uploadMeters[id] = nil
                job.bytesPerSecond = nil
            }
        }
        // What this upload manages is the best guess for the next one.
        if let rate = jobs.first(where: { $0.id == id })?.bytesPerSecond { speedGuess.upload = rate }
        updateRingLeader()
    }

    /// An upload is done: its link goes on the clipboard and into Recent, with a bubble or, while
    /// the panel is open, "✓ Link copied" on its row.
    private func finishUpload(of id: UUID, link: URL) {
        guard let index = index(of: id) else { return }
        let job = jobs.remove(at: index)
        cleanUp(id)
        let expires = Calendar.current.date(byAdding: .day, value: Limits.retentionDays, to: .now) ?? .now
        let record = HistoryRecord(id: UUID(), label: job.uploadLabel, bytes: job.uploadBytes, date: .now,
                                   content: .link(url: link, expires: expires))
        addToHistory(record)
        copyToClipboard(link: link)
        logger.info("Sent a package of \(job.uploadBytes, privacy: .public) bytes")
        showDone()
        if isPanelOpen {
            flashCopied(record.id, for: timings.copiedRowAfterJob)
        } else {
            showBubble(.linkCopied(label: record.label, bytes: record.bytes, expires: expires, link: link),
                       for: timings.copiedBubble)
        }
        if jobs.isEmpty { isConfirmingQuit = false }
        updateActivity()
    }

    /// Úschovna failed: the job stays, with Try Again in a bubble and the icon's badge, or while
    /// the panel is open, only on its row.
    private func failUpload(of id: UUID, _ error: Error) {
        if error is UploadFailure {
            // Úschovna's side of it: what the protocol said, which names no file.
            logger.error("Upload failed: \(String(describing: error), privacy: .public)")
        } else {
            // Zipping or reading a file went wrong, and such an error carries the file's path.
            logger.error("Upload failed before it reached Úschovna: \(String(describing: type(of: error)), privacy: .public) \(String(describing: error), privacy: .private)")
        }
        update(id) { $0.phase = .failed }
        guard let job = jobs.first(where: { $0.id == id }) else { return }
        if !isPanelOpen {
            showBubble(.notAnswering(label: job.uploadLabel, jobID: id), for: nil)
            hasUnseenFailure = true
        }
        updateRingLeader()
    }

    // MARK: Try Again and cancel

    /// Try Again, in the bubble or on the failed job's row: picks the same package up where it
    /// stopped, while Úschovna still has it.
    func retry() {
        guard let job = runningUploadJob, job.phase == .failed else { return }
        update(job.id) { $0.phase = .connecting }
        hideBubble()
        hasUnseenFailure = false
        startWorkers()
    }

    /// A row's cancel button, at any point. A cancelled compression leaves nothing behind (its
    /// session sees to that) and a cancelled upload's archives are removed; the originals are
    /// never touched.
    func cancelJob(_ id: UUID) {
        guard index(of: id) != nil else { return }
        jobs.removeAll { $0.id == id }
        if uploadWorkerJobID == id {
            letUnwind(uploadWorker)
            uploadWorker = nil
            uploadWorkerJobID = nil
        }
        if compressWorkerJobID == id {
            letUnwind(compressWorker)
            compressWorker = nil
            compressWorkerJobID = nil
        }
        cleanUp(id)
        if case .notAnswering(_, let failedID) = bubble, failedID == id { hideBubble() }
        if !jobs.contains(where: { $0.phase == .failed }) { hasUnseenFailure = false }
        if jobs.isEmpty { isConfirmingQuit = false }
        updateActivity()
        startWorkers()
    }

    /// Cancels a worker and remembers it until it has finished clearing up.
    private func letUnwind(_ worker: Task<Void, Never>?) {
        guard let worker else { return }
        worker.cancel()
        unwinding.insert(worker)
        Task {
            await worker.value
            self.unwinding.remove(worker)
        }
    }

    /// Cancels every job at once, as quitting does. Unlike cancelling them one by one, no waiting
    /// job gets started in passing only to be cancelled the next moment.
    func cancelAllJobs() {
        let cancelled = jobs
        jobs = []
        letUnwind(uploadWorker)
        uploadWorker = nil
        uploadWorkerJobID = nil
        letUnwind(compressWorker)
        compressWorker = nil
        compressWorkerJobID = nil
        for job in cancelled { cleanUp(job.id) }
        if case .notAnswering = bubble { hideBubble() }
        hasUnseenFailure = false
        isConfirmingQuit = false
        updateActivity()
    }

    /// The app is quitting: cancels every job and waits for the cancelled work to clear up after
    /// itself, so no half-written copy is left behind. Never longer than `limit`: a compression
    /// that won't stop, or a folder still being listed, mustn't keep the app from quitting.
    func finishCancelledWork(atMost limit: Duration = .seconds(3)) async {
        isQuitting = true
        cancelAllJobs()
        let workers = unwinding
        guard !workers.isEmpty else { return }
        // Two tasks race to resume one continuation. A task group wouldn't do: it returns only
        // when every child has, and waiting for a worker can't itself be cancelled.
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let finish = ResumeOnce(continuation)
            Task {
                for worker in workers { await worker.value }
                finish.resume()
            }
            Task {
                try? await Task.sleep(for: limit)
                finish.resume()
            }
        }
    }

    // MARK: The ring's job

    /// Which job the icon's ring follows while an upload and a compression both run: the one with
    /// more time left (spec sheet § The menu-bar icon). Looked at again whenever either reports.
    ///
    /// *Differs from the prototype* by a little stickiness. The prototype's speeds are constants,
    /// so its ring changes sides at most once; real speeds wobble, and two jobs with about as
    /// long to go would trade the ring back and forth. So the ring stays with its job until the
    /// other has clearly more left, by an eighth.
    func updateRingLeader() {
        guard let upload = runningUploadJob, let compress = runningCompressJob else {
            ringLeaderID = nil
            return
        }
        let uploadLeft = IconPresentation.progress(of: upload, speeds: speedGuess).secondsLeft
        let compressLeft = IconPresentation.progress(of: compress, speeds: speedGuess).secondsLeft
        let leader: UUID
        if ringLeaderID == upload.id {
            leader = compressLeft > uploadLeft * 1.125 ? compress.id : upload.id
        } else if ringLeaderID == compress.id {
            leader = uploadLeft > compressLeft * 1.125 ? upload.id : compress.id
        } else {
            // The upload first, so it keeps the ring when both have as long to go.
            leader = compressLeft > uploadLeft ? compress.id : upload.id
        }
        if ringLeaderID != leader { ringLeaderID = leader }
    }

    /// Forgets what was kept for a job that's gone, and removes the archives zipped for it.
    func cleanUp(_ id: UUID) {
        uploadSessions[id] = nil
        preparedFiles[id] = nil
        uploadMeters[id] = nil
        compressMeters[id] = nil
        Zipper.removeArchives(for: id)
    }
}

/// Resumes a continuation the first time it's asked to, and never again.
final class ResumeOnce {
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ continuation: CheckedContinuation<Void, Never>) {
        self.continuation = continuation
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}
