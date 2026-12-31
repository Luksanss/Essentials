import Foundation
import os

// Compressing: a drop on a preset tile or Finder's Compress with Essentials starts at once, a drop
// on Custom… opens its settings first. The prototype's `compress`, `custGo` and `custCancel`.

extension AppModel {
    // MARK: Presets

    /// A drop on a preset's tile, or on its "then send" strip: compresses every item with that
    /// preset, and with `thenSend` sends the results as one link.
    func compress(_ urls: [URL], presetID: String, thenSend: Bool) {
        guard let preset = preset(presetID) else {
            logger.error("No preset called \(presetID, privacy: .public)")
            return
        }
        compress(urls, compression: Job.Compression(presetID: preset.id, label: preset.name,
                                                    settings: preset.settings, date: .now),
                 thenSend: thenSend)
    }

    /// A drop on a format tile: every item in that format, at full size, next to the original or in
    /// a folder as with a preset.
    func convert(_ urls: [URL], to conversion: Conversion) {
        compress(urls, compression: Job.Compression(presetID: Conversion.recordID, label: conversion.name,
                                                    settings: conversion.settings, date: .now, conversion: conversion),
                 thenSend: false)
    }

    /// Finder's Quick Actions › Compress with Essentials: the first preset, for those of the items
    /// that exist and are videos or images. Only while the Compressor is on. It never sends.
    func compressFromFinder(_ urls: [URL]) {
        guard compressOn, let preset = presets.first else {
            logger.info("Ignored \(urls.count, privacy: .public) item(s) from Finder: the Compressor is off")
            return
        }
        let items = urls.filter { url in
            url.isFileURL && !FileMeasure.isDirectory(url) && MediaKind.of(url) != nil
                && FileManager.default.fileExists(atPath: url.path)
        }
        guard !items.isEmpty else {
            logger.info("Nothing to compress among \(urls.count, privacy: .public) item(s) from Finder")
            return
        }
        compress(items, presetID: preset.id, thenSend: false)
    }

    /// Queues a compression, or with `thenSend` a chain. A chain needs the sender's address, so
    /// without one the first-run bubble comes first.
    func compress(_ urls: [URL], compression: Job.Compression, thenSend: Bool) {
        let items = urls.filter(\.isFileURL)
        guard !items.isEmpty, !isQuitting else { return }
        closeForDrop()
        if thenSend, senderEmail.isEmpty {
            askForEmail(before: .chain(items: items, compression: compression),
                        label: Format.packageLabel(for: items))
            return
        }
        keepOnlyLastingBubble()
        let service = CompressServiceBox(compressService)
        let drop = arrive(thenSend ? .chain : .compress, items, converts: compression.conversion != nil)
        Task {
            let bytes = await FileMeasure.totalSize(of: items)
            var job = Job.compress(items: items, label: Format.packageLabel(for: items), bytes: bytes,
                                   compression: compression, thenSend: thenSend)
            if thenSend {
                // How long the upload will take is guessed from how big the results will be.
                job.estimatedOutputBytes = await Self.estimates(for: items, settings: ["": compression.settings], service: service)[""]?.bytes
                job.chainSplit = self.chainSplit(compressing: bytes, uploading: job.estimatedOutputBytes ?? bytes)
            }
            guard self.arrived(drop) else { return }
            self.jobs.append(job)
            self.logger.info("Queued a compression of \(items.count, privacy: .public) items, \(bytes, privacy: .public) bytes")
            self.updateActivity()
            self.startWorkers()
        }
    }

    /// The share of a chain's ring its compression takes: its share of the time both steps are
    /// expected to take (spec sheet § The menu-bar icon), going by the speeds the last jobs ran at.
    /// Fixed when the job starts, so the ring never runs backwards.
    func chainSplit(compressing bytes: Int64, uploading outputBytes: Int64) -> Double {
        let compressSeconds = max(Double(bytes) / speedGuess.compress, 0.1)
        let uploadSeconds = max(Double(outputBytes) / speedGuess.upload, 0.1)
        return compressSeconds / (compressSeconds + uploadSeconds)
    }

    /// About how big the results of compressing `items` would be under each of `settings` (keyed
    /// as given), from what's known without opening the files: each is looked up once
    /// (`CompressService.quickInfo`), then estimated for every key, with the files that won't fit
    /// a size limit counted. Empty if any of them isn't something the compressor knows. Off the
    /// main actor: Spotlight may take a moment.
    @concurrent
    nonisolated static func estimates(for items: [URL], settings: [String: CompressSettings],
                                      service: CompressServiceBox) async -> [String: PresetEstimate] {
        var infos: [MediaInfo] = []
        for item in items {
            guard let info = await service.service.quickInfo(for: item) else { return [:] }
            infos.append(info)
        }
        return settings.mapValues { settings in
            infos.reduce(into: PresetEstimate()) { estimate, info in
                // It may stay as it is, however long it is: no telling before it's opened.
                if info.kind == .video, settings.video.mayLeaveAlone(info.url, bytes: info.bytes) {
                    estimate.add(info.bytes, limit: nil)
                    return
                }
                let limit = info.kind == .video ? settings.video.sizeLimit.bytes : settings.photo.sizeLimit.bytes
                estimate.add(service.service.estimatedBytes(for: info, settings: settings), limit: limit)
            }
        }
    }

    // MARK: Custom…

    /// A drop on Custom…: the zone closes and the settings open in its place. Nothing compresses
    /// yet. The estimate starts from the files' sizes and becomes exact once they've been read,
    /// which the drop allows.
    func openCustom(_ urls: [URL]) {
        let items = urls.filter { $0.isFileURL && MediaKind.of($0) != nil }
        guard !items.isEmpty, !isQuitting else { return }
        closeForDrop()
        hideBubble()
        stopNamingPreset()
        keptPresetName = nil
        let infos = items.map { MediaInfo(url: $0, kind: MediaKind.of($0) ?? .video, bytes: FileMeasure.fileSize(of: $0)) }
        custom = CustomDraft(items: items, infos: infos, date: .now)
        let service = CompressServiceBox(compressService)
        Task {
            let probed = await Self.probe(infos, service: service)
            guard self.custom?.items == items else { return }
            self.custom?.infos = probed
        }
    }

    /// Reads each file for its exact duration and size; what can't be read keeps what was known.
    @concurrent
    private nonisolated static func probe(_ infos: [MediaInfo], service: CompressServiceBox) async -> [MediaInfo] {
        var probed: [MediaInfo] = []
        for info in infos {
            probed.append(await service.service.probe(info.url) ?? info)
        }
        return probed
    }

    /// Compress, or Compress & Send, and Return: compresses what was dropped with Custom…'s
    /// settings, which stay for next time.
    func startCustomCompression() {
        guard let draft = custom else { return }
        custom = nil
        stopNamingPreset()
        let settings = customSettings
        compress(draft.items,
                 compression: Job.Compression(presetID: CompressPreset.customID, label: CompressPreset.customName,
                                              settings: settings.compress, date: draft.date),
                 thenSend: settings.thenSend && sendOn)
    }

    /// Cancel, Esc, a click elsewhere or a click on the icon: the settings close and nothing is made.
    func cancelCustomCompression() {
        custom = nil
        stopNamingPreset()
    }
}

/// Carries the compressor to a background task. Its `quickInfo`, `probe` and `estimatedBytes` are
/// `nonisolated` in the contract precisely so they can be asked off the main actor; the box says
/// so to the compiler, which can't know the service is safe to share.
nonisolated struct CompressServiceBox: @unchecked Sendable {
    let service: any CompressService

    init(_ service: any CompressService) {
        self.service = service
    }
}

extension FileMeasure {
    /// One file's size from its metadata, without opening it: 0 for a folder or what isn't there.
    nonisolated static func fileSize(of url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }

    /// The same for several files, off the main actor: a drag can hold hundreds.
    @concurrent
    nonisolated static func fileSizes(of urls: [URL]) async -> [Int64] {
        urls.map(fileSize(of:))
    }
}
