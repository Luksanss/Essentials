// Jobs from drop to result: sending, compressing, a chain, Custom…, collecting, and what happens
// when something is too big, has no sender yet, or fails (spec sheet § The panel, § Bubbles).

import Foundation

/// The fraction and mark of the icon's ring, if it's showing one.
private func ring(_ glyph: Glyph) -> (fraction: Double, mark: Glyph.Mark)? {
    if case .progress(let fraction, let mark) = glyph { return (fraction, mark) }
    return nil
}

func flowScenarios() -> [Scenario] {
    var scenarios: [Scenario] = []

    scenarios.append(("sending a video", {
        try await withWorld { world in
            let model = world.model
            world.uploadTakes(0.25, for: 2_400_000_000)
            try await world.drag([Files.report])
            model.dragOver(.send)
            model.drop([Files.report], on: .send, adding: false)
            try expect(model.drag == nil && !model.isDropZoneOpen, "the drop ends the drag")
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .send, "the job's kind")
            try expectEqual(world.jobs[0].stage, .upload, "the job's stage")
            try expect(model.bubbleContent == nil, "nothing asks to confirm")

            try await until("it connects") { world.jobs.first?.phase == .connecting }
            try expectEqual(world.activity.first?.status, "Connecting to Úschovna…", "while connecting")
            try await until("it uploads, with a speed") { world.jobs.first?.phase == .uploading && world.jobs.first?.bytesPerSecond != nil }
            let row = try require(world.activity.first, "the activity row")
            try expectEqual(row.mark, .send, "the row's mark")
            try expectEqual(row.name, SplitName(head: "report.mov"), "the row's name")
            try expect(row.status.wholeMatch(of: /[\d.]+ (MB|GB) of 2\.4 GB · (a few sec left|\d+ sec left)/) != nil, "the row's status: \(row.status)")
            try expect(!row.isMuted && !row.isFailed, "an uploading row is neither grey nor red")
            let fraction = try require(row.fraction, "the row's bar")
            try expect(fraction > 0 && fraction < 1, "the bar is part full: \(fraction)")
            let ringNow = try require(ring(model.iconGlyph), "the icon's ring")
            try expectEqual(ringNow.mark, .up, "the ring's centre")
            try expect(model.isBusy(.send) && !model.isBusy(.compress), "quickUschovna is busy, the Compressor isn't")

            try await world.finish()
            let link = try require(world.environment.copiedLinks.last, "the link on the clipboard")
            try expect(link.absoluteString.hasPrefix("https://www.uschovna.cz/zasilka/"), "the link: \(link)")
            try expectEqual(model.lastClipboard, .link(link), "what the model says it copied")
            let expires = try require(Calendar.current.date(byAdding: .day, value: 14, to: .now), "the expiry")
            try expectEqual(model.bubbleContent, .linkCopied(name: SplitName(head: "report.mov"), size: "2.4 GB",
                                                             expires: "Expires \(Format.day(expires))"), "the bubble")
            try expect(model.isBubbleVisible, "the bubble is out")
            try expectEqual(model.iconGlyph, .done, "the icon after a job")
            let recent = try require(world.recent.first, "the Recent row")
            try expect(recent.isLink, "a link's row")
            try expectEqual(recent.name, SplitName(head: "report.mov"), "the Recent row's name")
            try expectEqual(recent.meta, "2.4 GB · 14 days left", "the Recent row's line")
            try expectEqual(recent.style, .normal, "the Recent row's colour")
            try expectEqual(recent.tooltip, "Copy the link again", "the Recent row's tooltip")
            try expect(world.activity.isEmpty, "Activity is empty again")

            // The check lasts 2.5 s, the bubble 3 s.
            let finished = ContinuousClock.now
            try await until("the check goes") { model.iconGlyph == .idle }
            try expect(ContinuousClock.now - finished >= .seconds(World.timings.done * 0.9), "the check went too soon")
            try await until("the bubble goes") { model.bubbleContent == nil }
            try expect(ContinuousClock.now - finished >= .seconds(World.timings.copiedBubble * 0.9), "the bubble went too soon")

            // A click on the row copies the link again; its button opens it.
            model.togglePanel()
            model.copyRecent(recent.id)
            try expectEqual(world.environment.copiedLinks.count, 2, "copies of the link")
            try expectEqual(world.recent.first?.meta, "✓ Link copied", "the row after a click")
            try expectEqual(world.recent.first?.style, .confirmed, "the row's colour after a click")
            try await until("the row goes back") { world.recent.first?.meta == "2.4 GB · 14 days left" }
            model.openRecent(recent.id)
            try expectEqual(world.environment.openedLinks, [link], "the link opened in the browser")
            try expectEqual(model.lastOpened, "Browser: \(link.absoluteString)", "what the model says it opened")
        }
    }))

    scenarios.append(("the bubble stays while hovered, and a click opens the link", {
        try await withWorld { world in
            let model = world.model
            model.send([Files.invoice])
            try await until("the link is copied") { if case .linkCopied = model.bubble { true } else { false } }
            model.setBubbleHovered(true)
            await pause(World.timings.copiedBubble * 3)
            try expect(model.bubbleContent != nil, "a hovered bubble stays")
            let left = ContinuousClock.now
            model.setBubbleHovered(false)
            try await until("the bubble goes") { model.bubbleContent == nil }
            try expect(ContinuousClock.now - left >= .seconds(World.timings.bubbleLingerAfterHover * 0.9), "it went before its 1.5 s were up")

            model.send([Files.invoice])
            try await until("a second link is copied") { if case .linkCopied = model.bubble { true } else { false } }
            // A click in another app doesn't close "Link copied": it goes by itself.
            model.clickedOutside()
            try expect(model.bubbleContent != nil, "a click elsewhere leaves “Link copied”")
            model.bubbleClicked()
            try expectEqual(world.environment.openedLinks.count, 1, "a click on the bubble opens the link")
            try expect(model.bubbleContent == nil, "and closes the bubble")
        }
    }))

    scenarios.append(("sending a folder zips it first", {
        try await withWorld { world in
            let model = world.model
            model.drop([Files.rawFootage], on: nil, adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            let id = world.jobs[0].id
            try expectEqual(world.jobs[0].label, "Raw footage.zip", "a folder's label")
            try expectEqual(world.jobs[0].zipName, "Raw footage", "the folder being zipped")
            try await world.finish()
            let package = try require(world.upload.packages.first, "the package")
            try expectEqual(package.map(\.name), ["Raw footage.zip"], "what went up")
            try expect(package[0].size > 501_000, "the archive holds the folder: \(package[0].size) bytes")
            try expect(!FileManager.default.fileExists(atPath: Zipper.directory(for: id).path), "the archive is removed once sent")
            try expectEqual(world.recent.first?.name, SplitName(head: "Raw footage.zip"), "the Recent row")
            try expect(FileManager.default.fileExists(atPath: Files.rawFootage.appending(path: "A001.mov").path), "the folder itself is untouched")
        }
        // The row while it zips, from a job in that state.
        var job = Job.send(items: [Files.rawFootage], label: "Raw footage.zip", bytes: 2_100_000_000, uploadOrder: 1)
        job.zipName = "Raw footage"
        job.phase = .zipping
        job.zipTotal = 2_100_000_000
        job.zipDone = 525_000_000
        let row = PanelPresentation.activityRow(for: job, isRunning: true, speeds: SpeedGuess())
        try expectEqual(row.status, "Zipping “Raw footage”…", "while zipping")
        try expectEqual(row.fraction, 0.25, "the bar while zipping")
        try expect(row.isMuted, "the bar is grey while zipping")
        try expectEqual(IconPresentation.glyph(isOverTarget: false, isDone: false, needsALook: false, upload: job, compress: nil, speeds: SpeedGuess()),
                        .preparing(.up), "the icon while zipping")
        job.zipName = "2 folders"
        try expectEqual(PanelPresentation.activityRow(for: job, isRunning: true, speeds: SpeedGuess()).status, "Zipping “2 folders”…", "two folders")
    }))

    scenarios.append(("one drop is one package, with names kept apart", {
        try await withWorld { world in
            world.model.drop([Files.report, Files.invoice, Files.otherReport], on: .send, adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].label, "3 files", "several items' label")
            try await world.finish()
            try expectEqual(world.upload.packages.count, 1, "packages")
            try expectEqual(world.upload.packages[0].map(\.name), ["report.mov", "invoice-september.pdf", "report 2.mov"], "the names that went up")
            try expectEqual(world.recent.first?.meta, "2.46 GB · 14 days left", "the Recent row")
            try expectEqual(world.environment.copiedLinks.count, 1, "links")
        }
    }))

    scenarios.append(("compressing a video", {
        try await withWorld { world in
            let model = world.model
            world.compressionTakes(0.25, for: 2_400_000_000)
            world.compress.readingTime = .milliseconds(60)
            try await world.drag([Files.report])
            model.drop([Files.report], on: .compress(presetID: "discord"), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .compress, "the job's kind")
            try expectEqual(world.jobs[0].stage, .compress, "the job's stage")
            try expectEqual(world.jobs[0].outputLabel, "report (Discord).mp4", "what it will make")

            try await until("it reads the file") { world.jobs.first?.phase == .reading }
            var row = try require(world.activity.first, "the activity row")
            try expectEqual(row.mark, .compress, "the row's mark")
            try expectEqual(row.status, "Reading “report.mov”…", "while reading")
            try expectEqual(row.fraction, 0, "the bar while reading")
            try expect(row.isMuted, "the bar is grey while reading")
            try expectEqual(model.iconGlyph, .preparing(.squeeze), "the icon while reading")

            try await until("it compresses, with a speed") { world.jobs.first?.phase == .compressing && world.jobs.first?.compressRate != nil }
            row = try require(world.activity.first, "the activity row")
            try expect(row.status.wholeMatch(of: /Compressing for Discord · (a few sec left|\d+ sec left)/) != nil, "while compressing: \(row.status)")
            try expect(!row.isMuted, "the bar is accent while compressing")
            let ringNow = try require(ring(model.iconGlyph), "the icon's ring")
            try expectEqual(ringNow.mark, .squeeze, "the ring's centre")
            try expect(model.isBusy(.compress) && !model.isBusy(.send), "the Compressor is busy, quickUschovna isn't")

            try await world.finish()
            let files = try require(world.environment.copiedFiles.last, "the files on the clipboard")
            try expectEqual(files.map(\.lastPathComponent), ["report (Discord).mp4"], "what's on the clipboard")
            try expect(FileManager.default.fileExists(atPath: files[0].path), "the result exists")
            try expectEqual(model.lastClipboard, .files(files), "what the model says it copied")
            try expectEqual(model.bubbleContent, .fileCopied(title: "File copied", name: SplitName(head: "report", tail: " (Discord).mp4"),
                                                             size: "19.2 MB", line: "−99 % · from 2.4 GB",
                                                             place: "Show in Finder, next to the original", files: files), "the bubble")
            try expectEqual(model.iconGlyph, .done, "the icon after a job")
            let recent = try require(world.recent.first, "the Recent row")
            try expect(!recent.isLink, "a file's row")
            try expectEqual(recent.name, SplitName(head: "report (Discord).mp4"), "the Recent row's name, which fits the panel whole")
            try expectEqual(recent.meta, "19.2 MB · Discord · today", "the Recent row's line")
            try expectEqual(recent.tooltip, "Copy the file again", "the Recent row's tooltip")
            try expect(world.environment.copiedLinks.isEmpty && world.upload.packages.isEmpty, "nothing was sent")

            // A click on the bubble shows the file in Finder.
            model.bubbleClicked()
            try expectEqual(world.environment.shownInFinder, [files], "shown in Finder")
            try expectEqual(model.lastOpened, "Finder: showed report (Discord).mp4", "what the model says it showed")
            try expect(model.bubbleContent == nil, "the click closes the bubble")

            // In the panel: a click puts the file back on the clipboard, the button shows it.
            model.togglePanel()
            model.copyRecent(recent.id)
            try expectEqual(world.environment.copiedFiles.count, 2, "copies of the file")
            try expectEqual(world.recent.first?.meta, "✓ File copied", "the row after a click")
            try expectEqual(world.recent.first?.style, .confirmed, "the row's colour after a click")
            model.openRecent(recent.id)
            try expectEqual(world.environment.shownInFinder.count, 2, "shown in Finder again")
        }
    }))

    scenarios.append(("compressing six photos", {
        try await withWorld { world in
            let model = world.model
            let dropped = Date.now
            model.drop(Files.photos, on: .compress(presetID: "instagram"), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].label, "6 files", "the job's label")
            try expectEqual(world.jobs[0].outputLabel, "6 files", "what it will make")
            try await world.finish()
            // The clipboard gets the files, not the folder.
            let files = try require(world.environment.copiedFiles.last, "the files on the clipboard")
            try expectEqual(files.map(\.lastPathComponent), (2041...2046).map { "IMG_\($0) (Instagram).jpg" }, "what's on the clipboard")
            let folder = files[0].deletingLastPathComponent()
            let stamps = [OutputNaming.folderName(for: dropped), OutputNaming.folderName(for: .now)]
            try expect(stamps.contains(folder.lastPathComponent), "the folder is named for the drop: \(folder.lastPathComponent)")
            try expect(files.allSatisfy { $0.deletingLastPathComponent() == folder }, "every result is in the one folder")
            try expectEqual(model.bubbleContent, .fileCopied(title: "Files copied", name: SplitName(head: "6 files"), size: "2.1 MB",
                                                             line: "−89 % · from 18.6 MB",
                                                             place: "Show in Finder, in “\(folder.lastPathComponent)”", files: files), "the bubble")
            // Several files are one row, named by their folder, with "6 files" in its line.
            let recent = try require(world.recent.first, "the Recent row")
            try expectEqual(world.recent.count, 1, "rows in Recent")
            try expectEqual(recent.name, SplitName(head: folder.lastPathComponent), "the Recent row's name")
            try expectEqual(recent.meta, "6 files · 2.1 MB · Instagram · today", "the Recent row's line")
            try expectEqual(recent.tooltip, "Copy the files again", "the Recent row's tooltip")
            model.bubbleClicked()
            try expectEqual(world.environment.shownInFinder, [files], "Finder shows the files in their folder")
            try expectEqual(model.lastOpened, "Finder: showed \(folder.lastPathComponent)", "what the model says it showed")
            model.togglePanel()
            model.copyRecent(recent.id)
            try expectEqual(world.recent.first?.meta, "✓ Files copied", "the row after a click")
            try expectEqual(world.environment.copiedFiles.last, files, "the files are on the clipboard again")
        }
    }))

    scenarios.append(("a chain: compress, then send", {
        try await withWorld { world in
            let model = world.model
            world.compressionTakes(0.2, for: 480_000_000)
            world.uploadTakes(0.2, for: 24_000_000)
            try await world.drag([Files.recording])
            model.dragOver(.compressThenSend(presetID: "email"))
            model.drop([Files.recording], on: .compressThenSend(presetID: "email"), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            let id = world.jobs[0].id
            try expectEqual(world.jobs[0].kind, .chain, "the job's kind")
            try expectEqual(world.jobs[0].stage, .compress, "a chain starts by compressing")
            try expect(model.isBusy(.compress) && model.isBusy(.send), "a chain keeps both tools busy")

            // Follow the icon's ring from the first frame to the last.
            var rings: [(fraction: Double, mark: Glyph.Mark)] = []
            var stages: [Job.Stage] = []
            var statuses: Set<String> = []
            var names: Set<String> = []
            while let job = world.jobs.first(where: { $0.id == id }) {
                if let now = ring(model.iconGlyph) { rings.append(now) }
                if stages.last != job.stage { stages.append(job.stage) }
                if let row = world.activity.first {
                    statuses.insert(row.status.replacing(#/ · .*left$/#, with: " · LEFT").replacing(/[\d.]+ (bytes|KB|MB) of/, with: "SENT of"))
                    names.insert(row.name.full)
                    try expectEqual(row.mark, job.stage == .compress ? .compress : .send, "the row's mark in the \(job.stage) stage")
                }
                try await Task.sleep(for: .milliseconds(1))
            }
            try expectEqual(stages, [.compress, .upload], "the stages")
            try expect(statuses.contains("Reading “Screen Recording 2026-10-03 at 14.12.mov”…"), "it read the file: \(statuses)")
            try expect(statuses.contains("Compressing, then sending") || statuses.contains("Compressing, then sending · LEFT"), "it compressed: \(statuses)")
            try expect(statuses.contains("Connecting to Úschovna…"), "it connected: \(statuses)")
            try expect(statuses.contains("SENT of 14.4 MB") || statuses.contains("SENT of 14.4 MB · LEFT"), "it uploaded: \(statuses)")
            // The row is the original while it compresses, and the result while that uploads.
            try expectEqual(names, ["Screen Recording 2026-10-03 at 14.12.mov", "Screen Recording 2026-10-03 at 14.12 (Email).mp4"], "the row's names")

            // One ring across both steps: it never runs backwards, its centre changes once, from
            // the compress mark to the arrow, and the upload carries on where the compression stopped.
            try expect(rings.count > 10, "the ring was seen: \(rings.count) samples")
            for (before, after) in zip(rings, rings.dropFirst()) {
                try expect(after.fraction >= before.fraction - 1e-9, "the ring ran backwards: \(before.fraction) to \(after.fraction)")
            }
            let marks = rings.map(\.mark)
            let handover = try require(marks.firstIndex(of: .up), "the arrow took over")
            try expect(handover > 0 && marks[..<handover].allSatisfy { $0 == .squeeze } && marks[handover...].allSatisfy { $0 == .up },
                       "the centre changed once, at the hand-over")
            let split = rings[handover - 1].fraction
            try expect(split > 0.05 && split < 0.999, "the compression took its share of the ring: \(split)")
            try expect(rings[handover].fraction >= split - 1e-9 && rings[handover].fraction < split + 0.35,
                       "the ring carried on at the hand-over: \(split) to \(rings[handover].fraction)")
            try expect((rings.last?.fraction ?? 0) > 0.7, "the ring got near full: \(rings.last?.fraction ?? 0)")

            // One link, named for what was sent: the compressed file.
            let sent = try require(world.upload.packages.first, "the package")
            try expectEqual(sent.map(\.name), ["Screen Recording 2026-10-03 at 14.12 (Email).mp4"], "what went up")
            try expectEqual(sent.map(\.size), [14_400_000], "its size")
            try expect(FileManager.default.fileExists(atPath: sent[0].url.path), "the compressed file stays on the disk")
            let expires = try require(Calendar.current.date(byAdding: .day, value: 14, to: .now), "the expiry")
            try expectEqual(model.bubbleContent, .linkCopied(name: SplitName(head: "Screen Recording 2026-10-03 at 14.12", tail: " (Email).mp4"),
                                                             size: "14.4 MB", expires: "Expires \(Format.day(expires))"), "the bubble")
            try expectEqual(world.recent.map(\.isLink), [true], "Recent has the link and nothing else")
            try expectEqual(world.recent.first?.name, SplitName(head: "Screen Recording 2026-10-03 at 14.12", tail: " (Email).mp4"), "the Recent row's name")
            try expectEqual(world.recent.first?.meta, "14.4 MB · 14 days left", "the Recent row's line")
            try expect(world.environment.copiedFiles.isEmpty, "the clipboard got the link, not the file")
            try expectEqual(world.environment.copiedLinks.count, 1, "links on the clipboard")
        }
    }))

    scenarios.append(("a chain of photos goes up as one package", {
        try await withWorld { world in
            world.model.drop(Files.photos, on: .compressThenSend(presetID: "discord"), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            let sent = try require(world.upload.packages.first, "the package")
            try expectEqual(sent.map(\.name), (2041...2046).map { "IMG_\($0) (Discord).jpg" }, "what went up")
            try expectEqual(world.recent.first?.name, SplitName(head: "6 files"), "the Recent row's name")
            try expect(world.recent.first?.isLink == true, "the Recent row is the link")
        }
    }))

    scenarios.append(("Custom compression", {
        try await withWorld { world in
            let model = world.model
            try await world.drag([Files.report])
            model.dragOver(.custom)
            model.drop([Files.report], on: .custom, adding: false)
            // The zone closes and the settings open in its place; nothing compresses yet.
            try expect(!model.isDropZoneOpen && model.custom != nil, "Custom compression opened")
            try expect(world.jobs.isEmpty, "nothing compresses yet")
            try await until("the file is read") { model.custom?.infos.first?.duration != nil }
            var content = try require(model.customContent, "Custom's content")
            try expectEqual(content.name, SplitName(head: "report.mov"), "the header's name")
            try expectEqual(content.size, " · 2.4 GB", "the header's size")
            try expect(content.showsVideo && !content.showsPhotos, "only the Video section for a video")
            try expectEqual(content.estimate, "About 431.5 MB", "the estimate with the defaults")
            try expectEqual(content.from, " · from 2.4 GB", "what it's from")
            try expectEqual(content.saving, "−82 %", "the saving")
            try expect(abs(content.fraction - 0.1798) < 0.001, "the bar: \(content.fraction)")
            try expectEqual(content.destination, "Next to the original, with “(Custom)” in its name", "where it goes")
            try expect(content.canSend, "Then send shows while quickUschovna is on")
            try expectEqual(content.actionLabel, "Compress", "the button")
            try expectEqual(model.customSettings, CustomSettings(), "the settings start at the design's defaults")
            try expect(model.bubbleContent == nil && !model.isBubbleVisible, "no bubble while it's open")

            // The estimate follows the settings. A size limit wins over resolution and quality.
            model.customSettings.compress.video.resolution = .p720
            model.customSettings.compress.video.quality = 2
            model.customSettings.compress.video.codec = .hevc
            content = try require(model.customContent, "Custom's content")
            try expectEqual(content.estimate, "About 99.7 MB", "the estimate at 720p, quality 2, HEVC")
            try expectEqual(content.saving, "−96 %", "the saving then")
            model.customSettings.compress.video.sizeLimit = .megabytes(50)
            try expectEqual(model.customContent?.estimate, "About 48 MB", "the estimate with a 50 MB limit")
            model.customSettings.thenSend = true
            try expectEqual(model.customContent?.actionLabel, "Compress & Send", "the button with Then send")
            model.customSettings.thenSend = false
            model.customSettings.compress.video.sizeLimit = .none

            // Compress: a compression called Custom, which stays "Custom" in Recent.
            world.compressionTakes(0.15, for: 2_400_000_000)
            model.startCustomCompression()
            try expect(model.custom == nil, "the settings close")
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .compress, "the job's kind")
            try await until("it compresses, with a speed") { world.jobs.first?.compressRate != nil }
            let status = try require(world.activity.first?.status, "the row's status")
            try expect(status.wholeMatch(of: /Compressing · (a few sec left|\d+ sec left)/) != nil, "a Custom row names no preset: \(status)")
            try await world.finish()
            try expectEqual(world.environment.copiedFiles.last?.map(\.lastPathComponent), ["report (Custom).mp4"], "what's on the clipboard")
            try expectEqual(world.recent.first?.meta, "99.7 MB · Custom · today", "the Recent row's line")

            // The last settings come back next time, and after a relaunch.
            model.openCustom([Files.report])
            try expectEqual(model.customSettings.compress.video.resolution, .p720, "the settings are remembered")
            model.cancelCustomCompression()
            let next = world.relaunch()
            try expectEqual(next.model.customSettings, model.customSettings, "the settings survive a relaunch")
        }
    }))

    scenarios.append(("Custom compression: photos, sending, and closing without making anything", {
        try await withWorld { world in
            let model = world.model
            // Photos: only the Photos section, and several results go into a new folder.
            model.openCustom(Files.photos)
            var content = try require(model.customContent, "Custom's content")
            try expect(content.showsPhotos && !content.showsVideo, "only the Photos section for photos")
            try expectEqual(content.name, SplitName(head: "6 files"), "the header's name")
            try expectEqual(content.size, " · 18.6 MB", "the header's size")
            try expectEqual(content.destination, "6 files, into a new folder", "where they go")
            try expectEqual(content.estimate, "About 4.5 MB", "the estimate at 2048 px")
            model.customSettings.compress.photo.format = .png
            model.customSettings.compress.photo.longestSide = .original
            content = try require(model.customContent, "Custom's content")
            try expectEqual(content.saving, "+240 %", "a result that grows")
            try expectEqual(content.fraction, 1, "the bar is full when it grows")
            model.customSettings = CustomSettings()

            // Esc, a click elsewhere and a click on the icon each close it, and nothing is made.
            model.escape()
            try expect(model.custom == nil, "Esc closes it")
            model.openCustom(Files.photos)
            model.clickedOutside()
            try expect(model.custom == nil, "a click elsewhere closes it")
            model.openCustom(Files.photos)
            model.togglePanel()
            try expect(model.custom == nil && !model.isPanelOpen, "a click on the icon closes it, and opens no panel")
            model.openCustom(Files.photos)
            model.cancelCustomCompression()
            try expect(model.custom == nil, "Cancel closes it")
            try expectEqual(world.compress.sessionCount, 0, "nothing was compressed")
            try expect(world.jobs.isEmpty && world.recent.isEmpty, "nothing was made")

            // A video and photos: both sections.
            model.openCustom([Files.report, Files.photos[0]])
            content = try require(model.customContent, "Custom's content")
            try expect(content.showsVideo && content.showsPhotos, "both sections for a mix")
            try expectEqual(content.destination, "2 files, into a new folder", "where a mix goes")
            model.cancelCustomCompression()

            // Then send: one link for what Custom… made.
            model.openCustom([Files.recording])
            model.customSettings.thenSend = true
            try expectEqual(model.customContent?.actionLabel, "Compress & Send", "the button with Then send")
            model.startCustomCompression()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .chain, "Compress & Send is a chain")
            try await world.finish()
            try expectEqual(world.upload.packages.first?.map(\.name), ["Screen Recording 2026-10-03 at 14.12 (Custom).mp4"], "what went up")
            try expect(world.recent.first?.isLink == true, "the result is a link")

            // With quickUschovna off the switch is gone, and what it was set to doesn't count.
            model.setTool(.send, on: false)
            model.openCustom([Files.recording])
            content = try require(model.customContent, "Custom's content")
            try expect(!content.canSend, "no Then send with quickUschovna off")
            try expectEqual(content.actionLabel, "Compress", "the button with quickUschovna off")
            model.startCustomCompression()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .compress, "it only compresses")
            try await world.finish()
        }
    }))

    scenarios.append(("⌥-drop collecting", {
        try await withWorld { world in
            let model = world.model
            // An ⌥-drop doesn't send: it waits in "Ready to send".
            model.drop([Files.invoice], on: .add, adding: true)
            try await until("the invoice is collected") { model.collected.count == 1 }
            try expect(world.jobs.isEmpty, "an ⌥-drop sends nothing")
            try expectEqual(model.bubbleContent, .readyToSend(name: SplitName(head: "invoice-sept", tail: "ember.pdf"), size: "212 KB"), "the bubble")
            try expect(model.isBubbleVisible, "“Ready to send” is out")
            // A click elsewhere doesn't close it: collecting means clicking around in Finder.
            model.clickedOutside()
            try expect(model.bubbleContent != nil, "a click elsewhere leaves “Ready to send”")
            // From another folder; on the icon; and on a tile, where ⌥ still means add.
            model.drop([Files.contract, Files.screenshot], on: nil, adding: true)
            try await until("three are collected") { model.collected.count == 3 }
            try expectEqual(model.bubbleContent, .readyToSend(name: SplitName(head: "3 files"), size: "6.2 MB"), "the bubble with three")
            model.drop([Files.invoice], on: .compress(presetID: "discord"), adding: true)
            await pause(0.02)
            try expectEqual(model.collected.count, 3, "a file isn't collected twice")
            // The zone takes the bubble's place while it's open.
            try await world.drag([Files.teaser], adding: true)
            try expect(!model.isBubbleVisible, "the zone takes the bubble's place")
            try expectEqual(try world.zone().detail.full, "4 files · 146.2 MB", "the zone counts the collection")
            model.endDrag()
            try expect(model.isBubbleVisible, "the bubble comes back")
            // The panel shows it too, with Send and Clear.
            model.togglePanel()
            try expectEqual(world.panel.ready, PanelContent.Ready(name: SplitName(head: "3 files"), size: "6.2 MB"), "the panel's Ready to send")
            try expect(!model.isBubbleVisible, "no bubble while the panel is open")
            model.togglePanel()

            // Send: one package, one link.
            model.sendCollected()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expect(model.collected.isEmpty, "the collection goes out")
            try expectEqual(world.jobs[0].label, "3 files", "the package's label")
            try await world.finish()
            try expectEqual(world.upload.packages.first?.map(\.name), ["invoice-september.pdf", "contract-signed.pdf", "Screenshot 2026-10-03 at 14.12.png"], "what went up")

            // A drop without ⌥ takes the collection along, in the same package.
            model.collect([Files.invoice])
            try await until("the invoice is collected again") { model.collected.count == 1 }
            model.drop([Files.contract], on: .send, adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].label, "2 files", "the package's label")
            try await world.finish()
            try expectEqual(world.upload.packages.last?.map(\.name), ["invoice-september.pdf", "contract-signed.pdf"], "what went up")
            try expect(model.collected.isEmpty, "nothing is left collected")

            // Clear forgets it.
            model.collect([Files.invoice])
            try await until("the invoice is collected a third time") { model.collected.count == 1 }
            model.clearCollected()
            try expect(model.collected.isEmpty, "Clear empties it")
            if case .readyToSend = model.bubbleContent { throw Failure(description: "“Ready to send” should be gone after Clear") }

            // Over 30 GB the ⌥-drop is refused, and the collection stays as it was.
            model.collect([Files.invoice])
            try await until("the invoice is collected once more") { model.collected.count == 1 }
            model.collect([Files.wedding])
            try await until("it's refused") { model.bubble == .tooBig(bytes: 45_000_212_000) }
            try expectEqual(model.bubbleContent, .tooBig(title: "45 GB is too big"), "the bubble")
            try expectEqual(model.collected.map(\.url), [Files.invoice], "the collection is as it was")
            try await until("“too big” goes and “Ready to send” is back") { if case .readyToSend = model.bubbleContent { true } else { false } }

            // Switching quickUschovna off clears the collection.
            model.setTool(.send, on: false)
            try expect(model.collected.isEmpty, "the collection goes with quickUschovna")
            // And without quickUschovna ⌥ collects nothing: the drop goes where it landed.
            model.drop([Files.teaser], on: .compress(presetID: "discord"), adding: true)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .compress, "the ⌥-drop compressed")
            try expect(model.collected.isEmpty, "nothing was collected")
            try await world.finish()
        }
    }))

    scenarios.append(("over 30 GB", {
        try expectEqual(Limits.freePackageBytes, 30_000_000_000, "the limit")
        try await withWorld { world in
            let model = world.model
            model.drop([Files.wedding], on: .send, adding: false)
            try await until("it's refused") { model.bubble != nil }
            try expectEqual(model.bubbleContent, .tooBig(title: "45 GB is too big"), "the bubble")
            try expect(world.jobs.isEmpty && world.upload.packages.isEmpty, "nothing uploads")
            try expectEqual(model.iconGlyph, .idle, "the icon has nothing to say")
            let shown = ContinuousClock.now
            try await until("the bubble goes") { model.bubbleContent == nil }
            try expect(ContinuousClock.now - shown >= .seconds(World.timings.tooBigBubble * 0.9), "it went before its 5 s were up")
            // A click elsewhere closes it sooner.
            model.send([Files.wedding])
            try await until("it's refused again") { model.bubble != nil }
            model.clickedOutside()
            try expect(model.bubbleContent == nil, "a click elsewhere closes “too big”")
            // The tiles and Custom… still take it. (It won't fit Discord's limit; Instagram has none.)
            world.compressionTakes(0.1, for: 45_000_000_000)
            model.drop([Files.wedding], on: .compress(presetID: "instagram"), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expectEqual(world.environment.copiedFiles.last?.map(\.lastPathComponent), ["wedding-4k-master (Instagram).mp4"], "the compressed copy")
            // Custom… without a limit can make something too big to send: it's kept, and not sent.
            model.openCustom([Files.wedding])
            model.customSettings.compress.video.resolution = .original
            model.customSettings.compress.video.quality = 5
            model.customSettings.thenSend = true
            model.startCustomCompression()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expect(world.upload.packages.isEmpty, "nothing over the limit uploads")
            try expectEqual(model.bubbleContent, .tooBig(title: "32.62 GB is too big"), "the bubble for results over the limit")
            try expectEqual(world.recent.first?.name.full, "wedding-4k-master (Custom).mp4", "the copy is still listed")
        }
    }))

    scenarios.append(("the first send asks for the sender", {
        try await withWorld(World(email: nil)) { world in
            let model = world.model
            model.drop([Files.report], on: .send, adding: false)
            try await until("the bubble asks") { model.bubble != nil }
            try expectEqual(model.bubbleContent, .email(hint: "Press Return to send report.mov.", isError: false), "the bubble")
            try expect(world.jobs.isEmpty, "nothing is sent before there's a sender")
            // An address that isn't one says so, in red, until the next keystroke.
            model.emailDraft = "jana.novak"
            model.submitBubbleEmail()
            try expectEqual(model.bubbleContent, .email(hint: "That doesn’t look like an email address.", isError: true), "the bubble after a bad address")
            model.emailDraft = "jana.novak@"
            try expectEqual(model.bubbleContent, .email(hint: "Press Return to send report.mov.", isError: false), "typing clears the error")
            // Return with a real address saves it, trimmed, and sends what was waiting.
            model.emailDraft = " jana.novak@example.com "
            model.submitBubbleEmail()
            try expectEqual(model.senderEmail, "jana.novak@example.com", "the sender, trimmed")
            try expectEqual(world.store.senderEmail, "jana.novak@example.com", "the sender is saved")
            try expect(model.bubbleContent == nil, "the bubble closes")
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].label, "report.mov", "the drop that waited is sent")
            try await world.finish()
            // The next send doesn't ask.
            model.send([Files.invoice])
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expectEqual(world.upload.packages.count, 2, "packages")
        }
        // Esc, and a click elsewhere, close the bubble and forget the drop.
        try await withWorld(World(email: nil)) { world in
            let model = world.model
            model.send([Files.report])
            try await until("the bubble asks") { model.bubble != nil }
            try expect(model.hasSomethingToEscape, "Esc has the bubble to close")
            model.escape()
            try expect(model.bubbleContent == nil && model.pending == nil, "Esc closes the bubble and forgets the drop")
            model.send([Files.report])
            try await until("the bubble asks again") { model.bubble != nil }
            model.clickedOutside()
            try expect(model.bubbleContent == nil && model.pending == nil, "a click elsewhere does the same")
            // A compression needs no sender. One that finishes while the bubble is asking doesn't
            // take the field away: it gets its check and its row, and no bubble of its own.
            world.compressionTakes(0.15, for: 140_000_000)
            model.compress([Files.teaser], presetID: "discord", thenSend: false)
            try await until("the compression starts") { !world.jobs.isEmpty }
            model.send([Files.report])
            try await until("the bubble asks a third time") { model.bubble != nil }
            try expect(!world.jobs.isEmpty, "the compression is still running")
            try await world.finish()
            try expectEqual(world.recent.count, 1, "the compression finished")
            try expectEqual(model.bubbleContent, .email(hint: "Press Return to send report.mov.", isError: false), "the email bubble is still there")
            try expectEqual(model.iconGlyph, .done, "the job still gets its check")
            // A new drop is another matter: it takes the bubble's place.
            model.compress([Files.teaser], presetID: "discord", thenSend: false)
            try expect(model.bubbleContent == nil && model.pending == nil, "a new drop closes the question")
            try await until("the second compression starts") { !world.jobs.isEmpty }
            try await world.finish()
        }
    }))

    scenarios.append(("a chain asks for the sender first", {
        try await withWorld(World(email: nil)) { world in
            let model = world.model
            model.drop([Files.recording], on: .compressThenSend(presetID: "discord"), adding: false)
            try expectEqual(model.bubbleContent, .email(hint: "Press Return to send Screen Recording 2026-10-03 at 14.12.mov.", isError: false), "the bubble")
            try expect(world.jobs.isEmpty, "nothing compresses before there's a sender")
            model.emailDraft = "name@example.com"
            model.submitBubbleEmail()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .chain, "the chain that waited starts")
            try await world.finish()
            try expectEqual(world.upload.packages.first?.map(\.name), ["Screen Recording 2026-10-03 at 14.12 (Discord).mp4"], "what went up")
            // Compressing alone never asks.
            let fresh = World(email: nil)
            defer { fresh.tearDown() }
            fresh.model.drop([Files.recording], on: .compress(presetID: "discord"), adding: false)
            try await until("the job is queued") { !fresh.jobs.isEmpty }
            try expect(fresh.model.bubbleContent == nil, "a compression needs no sender")
            try await fresh.finish()
        }
    }))

    return scenarios
}
