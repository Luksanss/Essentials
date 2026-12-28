// What goes wrong, and several jobs at once: Úschovna down, the network gone, a compression that
// fails, cancelling, queueing, and an upload beside a compression (spec sheet § The panel, § The
// menu-bar icon).

import Foundation

func queueScenarios() -> [Scenario] {
    var scenarios: [Scenario] = []

    scenarios.append(("Úschovna isn’t answering, then Try Again resumes", {
        try await withWorld { world in
            let model = world.model
            world.uploadTakes(0.3, for: 2_400_000_000)
            world.upload.failAt = 0.4
            model.send([Files.report])
            try await until("the upload fails") { world.jobs.first?.phase == .failed }
            let failed = world.jobs[0]
            try expect(failed.sent > 0 && failed.sent < failed.uploadBytes, "it failed part of the way: \(failed.sent)")
            // The job stays, with a bubble and the icon's badge.
            try expectEqual(model.bubbleContent, .notAnswering(name: SplitName(head: "report.mov")), "the bubble")
            try expectEqual(model.iconGlyph, .error, "the icon needs a look")
            var row = try require(world.activity.first, "the activity row")
            try expectEqual(row.status, "Úschovna isn’t answering", "the row's status")
            try expect(row.isFailed && row.isMuted, "the row is red, its bar grey")
            try expect(abs((row.fraction ?? 0) - failed.fractionSent) < 0.001, "the bar stays where it stopped")
            // It waits: nothing retries by itself.
            await pause(0.05)
            try expectEqual(world.jobs.first?.phase, .failed, "it waits for Try Again")
            // A click on the bubble is the look the badge asks for: the ring shows where it stopped.
            model.bubbleClicked()
            try expectEqual(model.iconGlyph, .paused(failed.fractionSent), "the icon once it's been seen")
            try expect(model.bubbleContent != nil, "the bubble stays until dealt with")

            // Try Again picks the same package up where it stopped.
            model.retry()
            try expect(model.bubbleContent == nil, "Try Again closes the bubble")
            try expectEqual(world.jobs.first?.phase, .connecting, "it connects again")
            row = try require(world.activity.first, "the activity row")
            try expectEqual(row.status, "Resuming at \(Format.size(failed.sent))…", "the row while it resumes")
            try expect(!row.isFailed, "the row isn't red any more")
            try await until("it uploads again") { world.jobs.first?.phase == .uploading }
            try expect((world.jobs.first?.sent ?? 0) >= failed.sent, "it carried on from where it stopped")
            try await world.finish()
            try expectEqual(world.upload.sessionCount, 1, "one package on Úschovna, not two")
            try expectEqual(world.environment.copiedLinks.count, 1, "the link arrived")
        }
    }))

    scenarios.append(("Úschovna down from the start, with the panel open and with a second drop", {
        try await withWorld { world in
            let model = world.model
            world.upload.isAnswering = false
            world.upload.connectTime = .milliseconds(80)
            model.send([Files.report])
            try await until("the job is queued") { !world.jobs.isEmpty }
            model.togglePanel()
            try await until("the upload fails") { world.jobs.first?.phase == .failed }
            // With the panel open the failure shows on its row, not in a bubble or on the icon.
            try expect(model.bubble == nil, "no bubble while the panel is open")
            try expect(!model.hasUnseenError, "no badge while the panel is open")
            try expectEqual(world.activity.first?.status, "Úschovna isn’t answering", "the row's status")
            try expectEqual(world.activity.first?.isFailed, true, "the row is red")
            try expectEqual(model.iconGlyph, .paused(0), "the icon")
            model.togglePanel()

            // A second drop waits behind the failed one; the failed one keeps the upload stage.
            model.send([Files.invoice])
            try await until("the second is queued") { world.jobs.count == 2 }
            await pause(0.05)
            try expectEqual(world.jobs.map(\.phase), [.failed, .queued], "the second waits")
            try expectEqual(world.activity.map(\.status), ["Úschovna isn’t answering", "Waiting · 212 KB"], "the rows")
            // Cancelling the failed one lets the next go, and that one fails the same way.
            model.cancelJob(world.jobs[0].id)
            try await until("the second fails too") { world.jobs.first?.phase == .failed && world.jobs.count == 1 }
            try expectEqual(model.bubbleContent, .notAnswering(name: SplitName(head: "invoice-sept", tail: "ember.pdf")), "the bubble for the second")
            try expect(model.hasUnseenError, "the badge, with the panel closed")
            // A click elsewhere closes the bubble and counts as having seen it.
            model.clickedOutside()
            try expect(model.bubbleContent == nil && !model.hasUnseenError, "a click elsewhere closes it and clears the badge")
            // Úschovna comes back: Try Again from the row.
            world.upload.isAnswering = true
            model.togglePanel()
            model.retry()
            try await world.finish()
            try expectEqual(world.recent.first?.meta, "✓ Link copied", "with the panel open, the row confirms it")
            try expect(model.bubble == nil, "and no bubble does")
            try await until("the row goes back") { world.recent.first?.meta == "212 KB · 14 days left" }
        }
    }))

    scenarios.append(("the network drops, and comes back", {
        try await withWorld { world in
            let model = world.model
            world.uploadTakes(0.3, for: 2_400_000_000)
            model.send([Files.report])
            try await until("it's part of the way") { (world.jobs.first?.fractionSent ?? 0) > 0.2 }
            world.upload.isOnline = false
            try await until("it notices") { world.jobs.first?.phase == .reconnecting }
            let job = world.jobs[0]
            let row = try require(world.activity.first, "the activity row")
            try expectEqual(row.status, "Reconnecting… \(Format.size(job.sent)) of 2.4 GB sent", "the row while offline")
            try expect(row.isMuted && !row.isFailed, "the bar is grey, the status isn't red")
            try expectEqual(model.iconGlyph, .paused(job.fractionSent), "the icon while offline")
            try expect(model.bubbleContent == nil && !model.hasUnseenError, "no bubble and no badge: it resumes by itself")
            await pause(0.05)
            try expectEqual(world.jobs.first?.sent, job.sent, "nothing moves while offline")
            world.upload.connectTime = .milliseconds(80)
            world.upload.isOnline = true
            try await until("it connects again") { world.jobs.first?.phase == .connecting }
            try expectEqual(world.activity.first?.status, "Resuming at \(Format.size(job.sent))…", "the row while it resumes")
            try await world.finish()
            try expectEqual(world.upload.sessionCount, 1, "the same package")
            try expectEqual(world.environment.copiedLinks.count, 1, "the link arrived")
        }
        // quickUschovna's own switch: `--simulate-offline`.
        try await withWorld { world in
            world.uploadTakes(0.2, for: 2_400_000_000)
            world.upload.offlineAt = 0.5
            world.model.send([Files.report])
            try await until("it goes offline") { world.jobs.first?.phase == .reconnecting }
            try await world.finish()
            try expectEqual(world.environment.copiedLinks.count, 1, "the link arrived")
        }
    }))

    scenarios.append(("a compression that fails", {
        try await withWorld { world in
            let model = world.model
            world.compressionTakes(0.1, for: 2_400_000_000)
            model.setTool(.send, on: false)
            world.compress.nextFailure = .wontFit(name: "report.mov", limitBytes: 20_000_000, bestBytes: 31_400_000)
            model.drop([Files.report], on: .compress(presetID: "discord"), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            // The job is gone, with a bubble saying why, and nothing is left behind. (With
            // quickUschovna on, this one waits for an answer: "a video that won't fit".)
            try expectEqual(model.bubbleContent, .failed(title: "report.mov won’t fit in 20 MB",
                                                         line: "Even at the lowest quality it’s about 31.4 MB."), "the bubble")
            try expect(world.recent.isEmpty && world.environment.copiedFiles.isEmpty, "nothing was made")
            let leftBehind = (try? FileManager.default.subpathsOfDirectory(atPath: world.compress.outputRoot.path)) ?? []
            try expect(leftBehind.isEmpty, "nothing is left behind: \(leftBehind)")
            try expectEqual(model.iconGlyph, .idle, "no check, and no badge either")
            let shown = ContinuousClock.now
            try await until("the bubble goes") { model.bubbleContent == nil }
            try expect(ContinuousClock.now - shown >= .seconds(World.timings.failedBubble * 0.8), "it went before its 5 s were up")
            // The next one runs as usual.
            model.drop([Files.report], on: .compress(presetID: "discord"), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expectEqual(world.recent.count, 1, "the next compression worked")

            // With the panel open there's no bubble and the row just goes; the bubble that says
            // why comes out when the panel closes, and the click that closed it doesn't take it.
            model.togglePanel()
            world.compress.nextFailure = .noSpace
            model.compress([Files.report], presetID: "discord", thenSend: false)
            try expect(!model.isPanelOpen, "a drop closes the panel")
            model.togglePanel()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expect(model.bubble == nil, "no bubble while the panel is open")
            model.clickedOutside()
            try expect(!model.isPanelOpen, "a click elsewhere closes the panel")
            try expectEqual(model.bubbleContent, .failed(title: "Couldn’t compress report.mov",
                                                         line: "There’s no room left on the disk."), "the bubble, once the panel closes")
            model.togglePanel()
            try expect(model.bubble == nil, "opening the panel puts it away")
            model.togglePanel()
            try expect(model.bubble == nil, "and it doesn't come back a second time")

            // A chain whose compression fails sends nothing.
            model.setTool(.send, on: true)
            world.compress.nextFailure = .failed(name: "report.mov", detail: "The encoder gave up")
            model.drop([Files.report], on: .compressThenSend(presetID: "discord"), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expectEqual(model.bubbleContent, .failed(title: "Couldn’t compress report.mov", line: "Something went wrong while compressing."), "the bubble for a chain")
            try expect(world.upload.packages.isEmpty, "nothing was sent")
        }
        // The other failures' words.
        @MainActor func words(_ failure: CompressFailure) -> String {
            let words = AppModel.failureWords(for: failure, label: "report.mov")
            return "\(words.title) | \(words.line)"
        }
        try expectEqual(words(.unreadable(name: "clip.avi")), "Couldn’t compress clip.avi | It isn’t a video or image this Mac can read.", "unreadable")
        try expectEqual(words(.noSpace), "Couldn’t compress report.mov | There’s no room left on the disk.", "no space")
        try expectEqual(words(.notAllowed(folder: "Downloads")), "Couldn’t compress report.mov | Essentials isn’t allowed to save in “Downloads”.", "not allowed")
        try expectEqual(words(.failed(name: "clip.mov", detail: "-12345")), "Couldn’t compress clip.mov | Something went wrong while compressing.", "failed")
        let long = AppModel.failureWords(for: CompressFailure.unreadable(name: Files.long.lastPathComponent), label: "")
        try expect(long.title.count < 60 && long.title.hasSuffix(".mov") && long.title.contains("…"), "a long name is cut in its middle: \(long.title)")
    }))

    scenarios.append(("cancelling, at any point", {
        try await withWorld { world in
            let model = world.model
            // A compression: nothing is left behind, and nothing is listed.
            world.compressionTakes(0.5, for: 2_400_000_000)
            model.drop([Files.report], on: .compress(presetID: "discord"), adding: false)
            try await until("it compresses") { (world.jobs.first?.compressFraction ?? 0) > 0.1 }
            model.cancelJob(world.jobs[0].id)
            try expect(world.jobs.isEmpty && world.activity.isEmpty, "the row goes at once")
            await pause(0.08)
            let leftBehind = (try? FileManager.default.subpathsOfDirectory(atPath: world.compress.outputRoot.path)) ?? []
            try expect(leftBehind.isEmpty, "a cancelled compression leaves nothing behind: \(leftBehind)")
            try expect(world.recent.isEmpty && model.bubbleContent == nil && world.environment.copiedFiles.isEmpty, "nothing was made")
            try expectEqual(model.iconGlyph, .idle, "the icon goes back to idle")

            // An upload, part of the way.
            world.uploadTakes(0.5, for: 2_400_000_000)
            model.send([Files.report])
            try await until("it uploads") { (world.jobs.first?.fractionSent ?? 0) > 0.1 }
            model.cancelJob(world.jobs[0].id)
            await pause(0.08)
            try expect(world.jobs.isEmpty && world.environment.copiedLinks.isEmpty && world.recent.isEmpty, "no link was made")

            // A folder being sent: its archive is removed.
            world.uploadTakes(0.4, for: 501_000)
            model.send([Files.rawFootage])
            try await until("the job is queued") { !world.jobs.isEmpty }
            let id = world.jobs[0].id
            try await until("it uploads") { world.jobs.first?.phase == .uploading }
            try expect(FileManager.default.fileExists(atPath: Zipper.directory(for: id).path), "the archive is there while it uploads")
            model.cancelJob(id)
            try expect(!FileManager.default.fileExists(atPath: Zipper.directory(for: id).path), "the archive goes with the job")

            // A waiting job, and the one after it still runs. A chain cancelled while it uploads
            // keeps its compressed copy.
            world.uploadTakes(0.3, for: 24_000_000)
            world.compressionTakes(0.05, for: 480_000_000)
            model.drop([Files.recording], on: .compressThenSend(presetID: "email"), adding: false)
            try await until("the chain uploads") { world.jobs.first?.phase == .uploading }
            let made = try require(world.jobs[0].result?.files.first?.url, "the chain's compressed file")
            model.cancelJob(world.jobs[0].id)
            try expect(FileManager.default.fileExists(atPath: made.path), "the compressed copy stays")
            try expect(world.recent.isEmpty, "but nothing is listed")
            // A failed upload that's cancelled takes its bubble and badge along.
            world.upload.isAnswering = false
            model.send([Files.invoice])
            try await until("it fails") { world.jobs.first?.phase == .failed }
            try expect(model.bubble != nil && model.hasUnseenError, "the failure is announced")
            model.cancelJob(world.jobs[0].id)
            try expect(model.bubble == nil && !model.hasUnseenError && world.jobs.isEmpty, "cancelling clears it away")
        }
    }))

    scenarios.append(("a second drop queues", {
        try await withWorld { world in
            let model = world.model
            world.uploadTakes(0.25, for: 2_400_000_000)
            model.send([Files.report])
            try await until("the first is queued") { world.jobs.count == 1 }
            model.send([Files.recording])
            try await until("the second is queued") { world.jobs.count == 2 }
            try await until("the first uploads") { world.jobs.first?.phase == .uploading }
            // The running row has a bar; the waiting one has none and says what it is.
            var rows = world.activity
            try expectEqual(rows.map(\.name.full), ["report.mov", "Screen Recording 2026-10-03 at 14.12.mov"], "the rows")
            try expect(rows[0].fraction != nil && rows[1].fraction == nil, "only the running row has a bar")
            try expectEqual(rows[1].status, "Waiting · 480 MB", "the waiting row")
            try expectEqual(rows[1].name, SplitName(head: "Screen Recording 2026-10-03 at ", tail: "14.12.mov"), "a long name in the panel")
            try expectEqual(world.jobs[1].phase, .queued, "the second waits")
            try await until("the first is done") { world.jobs.count == 1 }
            try expectEqual(world.environment.copiedLinks.count, 1, "the first link")
            try await world.finish()
            // Each drop got its own link.
            try expectEqual(world.environment.copiedLinks.count, 2, "two links")
            try expectEqual(world.upload.packages.count, 2, "two packages")
            try expectEqual(world.recent.map(\.name.full), ["Screen Recording 2026-10-03 at 14.12.mov", "report.mov"], "Recent, newest first")

            // Compressions queue the same way, among themselves.
            world.compressionTakes(0.2, for: 2_400_000_000)
            model.compress([Files.report], presetID: "discord", thenSend: false)
            try await until("the first compression is queued") { world.jobs.count == 1 }
            model.compress([Files.teaser], presetID: "instagram", thenSend: false)
            try await until("the second compression is queued") { world.jobs.count == 2 }
            model.compress([Files.recording], presetID: "email", thenSend: true)
            try await until("all three are queued") { world.jobs.count == 3 }
            try await until("the first compresses") { world.jobs.first?.phase == .compressing }
            rows = world.activity
            try expectEqual(rows.map(\.status).dropFirst().map { $0 }, ["Waiting · Instagram", "Waiting · Email, then send"], "the waiting rows")
            try expectEqual(rows.map(\.mark), [.compress, .compress, .compress], "their marks")
            try await world.finish()
            try expectEqual(world.compress.sessionCount, 3, "three compressions")
        }
    }))

    scenarios.append(("an upload and a compression at once", {
        try await withWorld { world in
            let model = world.model
            // A long upload and a short compression: both run, and the icon follows the upload.
            world.uploadTakes(0.5, for: 2_400_000_000)
            world.compressionTakes(0.15, for: 480_000_000)
            model.send([Files.report])
            try await until("the upload is queued") { world.jobs.count == 1 }
            model.compress([Files.recording], presetID: "discord", thenSend: false)
            try await until("both run, with speeds") {
                world.jobs.count == 2 && world.jobs[0].bytesPerSecond != nil && world.jobs[1].compressRate != nil
            }
            try expectEqual(world.jobs.map(\.stage), [.upload, .compress], "the stages")
            try expect(world.activity.allSatisfy { $0.fraction != nil }, "both rows have a bar: they overlap")
            try expectEqual(world.activity.map(\.mark), [.send, .compress], "the rows' marks")
            guard case .progress(let fraction, let mark) = model.iconGlyph else {
                throw Failure(description: "the icon should show a ring, not \(model.iconGlyph)")
            }
            try expectEqual(mark, .up, "the ring follows the job with more time left: the upload")
            try expect(abs(fraction - world.jobs[0].fractionSent) < 0.05, "and shows that job's progress")
            // The shorter job ends: its result is announced, and the ring stays with the upload.
            try await until("the compression is done") { world.jobs.count == 1 }
            try expectEqual(world.jobs[0].kind, .send, "the upload is still going")
            if case .fileCopied = model.bubbleContent {} else { throw Failure(description: "the compression's bubble should be out") }
            try await until("the check goes") { model.doneUntil == nil }
            guard case .progress(_, .up) = model.iconGlyph else {
                throw Failure(description: "the ring should be the upload's again, not \(model.iconGlyph)")
            }
            try await world.finish()

            // The other way round: a short upload beside a long compression.
            world.uploadTakes(0.5, for: 2_400_000_000)
            world.compressionTakes(1.5, for: 480_000_000)
            model.send([Files.report])
            try await until("the upload is queued") { world.jobs.count == 1 }
            model.compress([Files.recording], presetID: "discord", thenSend: false)
            try await until("both run, with speeds, and the last check has gone") {
                world.jobs.count == 2 && world.jobs[0].bytesPerSecond != nil && world.jobs[1].compressRate != nil && model.doneUntil == nil
            }
            guard case .progress(_, .squeeze) = model.iconGlyph else {
                throw Failure(description: "the ring should follow the compression, not \(model.iconGlyph)")
            }
            for job in world.jobs { model.cancelJob(job.id) }
        }
        // The same rule on its own: more time left wins, and the upload keeps a tie.
        var upload = Job.send(items: [Files.report], label: "report.mov", bytes: 1000, uploadOrder: 1)
        upload.phase = .uploading
        upload.sent = 500
        upload.bytesPerSecond = 10
        var compress = Job.compress(items: [Files.recording], label: "recording.mov", bytes: 1000,
                                    compression: Job.Compression(presetID: "discord", label: "Discord", settings: CompressSettings(), date: .now),
                                    thenSend: false)
        compress.phase = .compressing
        compress.compressFraction = 0.25
        compress.compressRate = 0.01
        @MainActor func glyph() -> Glyph {
            IconPresentation.glyph(isOverTarget: false, isDone: false, needsALook: false, upload: upload, compress: compress, speeds: SpeedGuess())
        }
        try expectEqual(glyph(), .progress(0.25, .squeeze), "75 s of compressing beats 50 s of uploading")
        compress.compressFraction = 0.5
        try expectEqual(glyph(), .progress(0.5, .up), "a tie stays with the upload")
        compress.compressRate = 0.1
        try expectEqual(glyph(), .progress(0.5, .up), "50 s of uploading beats 5 s of compressing")
        // The priority: drop target, then done, then needs a look, then working, then idle.
        @MainActor func priority(_ target: Bool, _ done: Bool, _ look: Bool) -> Glyph {
            IconPresentation.glyph(isOverTarget: target, isDone: done, needsALook: look, upload: upload, compress: nil, speeds: SpeedGuess())
        }
        try expectEqual(priority(true, true, true), .target, "a drop target comes first")
        try expectEqual(priority(false, true, true), .done, "then done")
        try expectEqual(priority(false, false, true), .error, "then needs a look")
        try expectEqual(priority(false, false, false), .progress(0.5, .up), "then working")
        try expectEqual(IconPresentation.glyph(isOverTarget: false, isDone: false, needsALook: false, upload: nil, compress: nil, speeds: SpeedGuess()),
                        .idle, "then idle")
        // Preparing and paused.
        compress.phase = .reading
        try expectEqual(IconPresentation.glyph(isOverTarget: false, isDone: false, needsALook: false, upload: nil, compress: compress, speeds: SpeedGuess()),
                        .preparing(.squeeze), "reading a video")
        upload.phase = .reconnecting
        try expectEqual(priority(false, false, false), .paused(0.5), "reconnecting")
        upload.phase = .failed
        try expectEqual(priority(false, false, false), .paused(0.5), "failed, once seen")
    }))

    scenarios.append(("a drop counts as work from the moment it lands", {
        // Between a drop and its job the files are measured, which for a big folder takes a
        // moment. The drop already counts in that moment: these checks all happen inside it.
        try await withWorld { world in
            let model = world.model
            model.send([Files.rawFootage])
            try expect(world.jobs.isEmpty, "the job isn't there yet")
            try expect(model.isBusy(.send) && !model.isBusy(.compress), "but quickUschovna is busy already")
            try expect(try world.toolRow(.send).isBusy, "and its switch is dimmed")
            model.setTool(.send, on: false)
            try expect(model.isOn(.send), "so it can't be switched off under the drop")
            model.togglePanel()
            model.quitClicked()
            try expectEqual(world.panel.quitConfirmation, "Raw footage.zip hasn’t finished uploading.", "and Quit asks first")
            try expectEqual(world.environment.quitCount, 0, "instead of quitting")
            model.cancelQuit()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expect(model.arriving.isEmpty, "the drop has become the job")
            try await world.finish()

            model.compress([Files.teaser], presetID: "discord", thenSend: false)
            try expect(model.isBusy(.compress) && !model.isBusy(.send), "a compression on its way keeps the Compressor busy")
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            model.compress([Files.teaser], presetID: "discord", thenSend: true)
            try expect(model.isBusy(.compress) && model.isBusy(.send), "a chain on its way keeps both busy")
            model.togglePanel()
            model.quitClicked()
            try expectEqual(world.panel.quitConfirmation, "teaser.mp4 hasn’t finished compressing.", "what Quit asks for a chain on its way")
            model.cancelQuit()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()

            // Send twice in a row sends once: the collection is taken by the first.
            model.collect([Files.invoice, Files.contract])
            try await until("two are collected") { model.collected.count == 2 }
            let before = world.upload.packages.count
            model.sendCollected()
            try expect(model.collected.isEmpty, "the collection is taken at once")
            if case .readyToSend = model.bubbleContent { throw Failure(description: "“Ready to send” should be gone at once") }
            model.sendCollected()
            model.send([Files.screenshot])
            try await until("the jobs are queued") { world.jobs.count == 2 || world.upload.packages.count == before + 2 }
            try await world.finish()
            try expectEqual(world.upload.packages.dropFirst(before).map { $0.map(\.name) },
                            [["invoice-september.pdf", "contract-signed.pdf"], ["Screenshot 2026-10-03 at 14.12.png"]],
                            "the collection went once, and the next drop without it")

            // A send that's refused gives the collection back.
            model.collect([Files.invoice])
            try await until("the invoice is collected") { model.collected.count == 1 }
            model.send([Files.wedding])
            try await until("it's refused") { model.bubble == .tooBig(bytes: 45_000_212_000) }
            try expectEqual(model.collected.map(\.url), [Files.invoice], "the collection is back")
            model.clearCollected()

            // An ⌥-drop measured after quickUschovna was switched off isn't collected.
            model.collect([Files.contract])
            model.setTool(.send, on: false)
            await pause(0.05)
            try expect(model.collected.isEmpty, "nothing is collected for a tool that's off")
            model.setTool(.send, on: true)

            // Quit chosen while a drop is still being measured: the drop is let go.
            model.send([Files.rawFootage])
            model.compress([Files.teaser], presetID: "discord", thenSend: false)
            model.quitNow()
            await pause(0.08)
            try expect(world.jobs.isEmpty && model.arriving.isEmpty, "nothing starts on an app that's quitting")
            try expectEqual(world.upload.packages.count, before + 2, "and nothing more was sent")
        }
        // A send that waits for the sender gives the collection back too, and takes it again
        // once the address is in.
        try await withWorld(World(email: nil)) { world in
            let model = world.model
            model.collect([Files.invoice, Files.contract])
            try await until("two are collected") { model.collected.count == 2 }
            model.sendCollected()
            try await until("the bubble asks") { model.bubble != nil }
            try expectEqual(model.bubbleContent, .email(hint: "Press Return to send 2 files.", isError: false), "the bubble")
            try expectEqual(model.collected.count, 2, "the collection waits with it")
            model.emailDraft = "name@example.com"
            model.submitBubbleEmail()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expectEqual(world.upload.packages.map { $0.map(\.name) }, [["invoice-september.pdf", "contract-signed.pdf"]], "what went up")
            try expect(model.collected.isEmpty, "nothing is left collected")
        }
    }))

    scenarios.append(("a compressor that misbehaves", {
        // One that says "cancelled" when nobody cancelled it has failed: the job goes, with the
        // bubble, instead of being started over and over.
        let confused = OddCompressService(.saysCancelled)
        try await withWorld(World(compressor: confused)) { world in
            world.model.compress([Files.teaser], presetID: "discord", thenSend: false)
            try await until("the compression has failed") { confused.sessionCount == 1 && world.jobs.isEmpty && world.model.bubble != nil }
            try expectEqual(world.model.bubbleContent, .failed(title: "Couldn’t compress teaser.mp4", line: "Something went wrong while compressing."), "the bubble")
            await pause(0.05)
            try expectEqual(confused.sessionCount, 1, "it isn't tried again")
        }
        // Cancelling everything starts nothing new, even for a moment.
        try await withWorld { world in
            world.compressionTakes(1, for: 140_000_000)
            for _ in 0..<3 {
                let count = world.jobs.count
                world.model.compress([Files.teaser], presetID: "discord", thenSend: false)
                try await until("the job is queued") { world.jobs.count == count + 1 }
            }
            try await until("the first compresses") { world.jobs.first?.phase == .compressing }
            world.model.cancelAllJobs()
            await pause(0.05)
            try expect(world.jobs.isEmpty, "every job is gone")
            try expectEqual(world.compress.sessionCount, 1, "and the waiting ones were never started")
            // One by one is the same for the user, and the next job does start then.
            for _ in 0..<2 {
                let count = world.jobs.count
                world.model.compress([Files.teaser], presetID: "discord", thenSend: false)
                try await until("the job is queued") { world.jobs.count == count + 1 }
            }
            try await until("the first compresses") { world.jobs.first?.phase == .compressing }
            world.model.cancelJob(world.jobs[0].id)
            try await until("the second takes over") { world.compress.sessionCount == 3 && world.jobs.first?.phase == .compressing }
            world.model.cancelAllJobs()
        }
    }))

    scenarios.append(("the ring doesn't trade sides over a wobble", {
        try await withWorld { world in
            let model = world.model
            var upload = Job.send(items: [Files.report], label: "report.mov", bytes: 1000, uploadOrder: 1)
            upload.phase = .uploading
            upload.sent = 0
            upload.bytesPerSecond = 10        // 100 s left
            var compress = Job.compress(items: [Files.recording], label: "recording.mov", bytes: 1000,
                                        compression: Job.Compression(presetID: "discord", label: "Discord", settings: CompressSettings(), date: .now),
                                        thenSend: false)
            compress.phase = .compressing
            compress.compressFraction = 0
            compress.compressRate = 0.0125    // 80 s left
            @MainActor func mark() -> Glyph.Mark? {
                model.updateRingLeader()
                if case .progress(_, let mark) = model.iconGlyph { return mark }
                return nil
            }
            @MainActor func set(uploadSpeed: Double, compressRate: Double) {
                upload.bytesPerSecond = uploadSpeed
                compress.compressRate = compressRate
                model.jobs = [upload, compress]
            }
            set(uploadSpeed: 10, compressRate: 0.0125)
            try expectEqual(mark(), .up, "the upload has more left: 100 s against 80 s")
            // The compression pulls ahead, but only just: the ring stays where it is.
            set(uploadSpeed: 10, compressRate: 0.0095)
            try expectEqual(mark(), .up, "105 s against 100 s isn't enough to change sides")
            set(uploadSpeed: 10.5, compressRate: 0.0095)
            try expectEqual(mark(), .up, "nor is a wobble the other way")
            // Clearly more: it changes sides, once.
            set(uploadSpeed: 10, compressRate: 0.008)
            try expectEqual(mark(), .squeeze, "125 s against 100 s is")
            set(uploadSpeed: 9.5, compressRate: 0.0095)
            try expectEqual(mark(), .squeeze, "and it stays there while they're close again")
            set(uploadSpeed: 5, compressRate: 0.0095)
            try expectEqual(mark(), .up, "until the upload has clearly more: 200 s against 105 s")
            // With one job left the ring is that job's.
            model.jobs = [compress]
            try expectEqual(mark(), .squeeze, "the compression alone")
            try expect(model.ringLeaderID == nil, "nothing to choose between")
            model.jobs = []
        }
    }))

    scenarios.append(("a bubble that went from under the pointer doesn't hold the next one", {
        try await withWorld { world in
            let model = world.model
            model.send([Files.invoice])
            try await until("the link is copied") { if case .linkCopied = model.bubble { true } else { false } }
            // The pointer is on the bubble when a click closes it: its view never reports the
            // pointer leaving.
            model.setBubbleHovered(true)
            model.bubbleClicked()
            try expect(model.bubble == nil && !model.isBubbleHovered, "the bubble is gone, and so is the hover")
            // The next timed bubble goes by itself all the same.
            model.setBubbleHovered(true)
            model.hideBubble()
            model.showBubble(.tooBig(bytes: 45_000_000_000), for: World.timings.tooBigBubble)
            try await until("the next bubble goes by itself") { model.bubble == nil }
        }
    }))

    scenarios.append(("a chain joins the upload queue behind what's already there", {
        try await withWorld { world in
            let model = world.model
            // The chain is dropped first, but its compression takes a while; meanwhile a send
            // starts uploading. The chain's upload waits its turn behind it.
            world.compressionTakes(0.1, for: 480_000_000)
            world.uploadTakes(0.4, for: 2_400_000_000)
            model.compress([Files.recording], presetID: "email", thenSend: true)
            try await until("the chain is queued") { world.jobs.count == 1 }
            model.send([Files.report])
            try await until("the send is queued") { world.jobs.count == 2 }
            try await until("the chain has finished compressing") { world.jobs.first?.stage == .upload }
            try expectEqual(model.runningUploadJob?.label, "report.mov", "the send keeps the upload")
            try expectEqual(world.jobs.first { $0.kind == .chain }?.phase, .queued, "the chain waits")
            let rows = world.activity
            try expectEqual(rows.map(\.name.full), ["report.mov", "Screen Recording 2026-10-03 at 14.12 (Email).mp4"], "running first, then waiting")
            try expectEqual(rows.last?.status, "Waiting · 14.4 MB", "the chain's row while it waits to upload")
            try expectEqual(rows.last?.mark, .send, "its mark is quickUschovna's now")
            try await world.finish()
            try expectEqual(world.upload.packages.map { $0.first?.name ?? "" }, ["report.mov", "Screen Recording 2026-10-03 at 14.12 (Email).mp4"], "the order they went up in")
        }
    }))

    return scenarios
}
