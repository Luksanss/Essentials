// What happens to what was made, and to what couldn't be: the original kept when it already fits,
// Send as Link when a video won't fit, files dragged out of the bubble and Recent, a link's QR
// code, Quick Look, and the tick under a drag (`docs/ideas/2026-12-28-ideas.html`).

import Foundation

func resultScenarios() -> [Scenario] {
    var scenarios: [Scenario] = []

    /// An MP4 of a given size in the sample Downloads folder.
    @MainActor func clip(_ name: String, _ bytes: UInt64) throws -> URL {
        let url = Files.downloads.appending(path: name)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: bytes)
        return url
    }

    scenarios.append(("a video that already fits is copied as it is", {
        let small = try clip("clip.mp4", 8_400_000), other = try clip("other.mp4", 5_000_000)
        try await withWorld { world in
            let model = world.model
            /// Files that all fit are done in no time, so this waits for what they leave.
            @MainActor func copied(_ count: Int) async throws {
                try await until("copy \(count) is on the clipboard") { world.environment.copiedFiles.count == count && world.jobs.isEmpty }
            }
            model.drop([small], on: .compress(presetID: "discord"), adding: false)
            try await copied(1)
            try expectEqual(world.environment.copiedFiles, [[small]], "the original is on the clipboard")
            try expectEqual(model.bubbleContent, .fileCopied(title: "Already fits", name: SplitName(head: "clip.mp4"), size: "8.4 MB",
                                                             line: "Copied the original", place: "Show in Finder", files: [small]), "the bubble")
            try expectEqual(world.recent.first?.name, SplitName(head: "clip.mp4"), "its Recent row")
            try expectEqual(world.recent.first?.meta, "8.4 MB · Discord · today", "its line")

            // Two of them.
            model.drop([small, other], on: .compress(presetID: "discord"), adding: false)
            try await copied(2)
            guard case .fileCopied("They already fit", _, "13.4 MB", "Copied the originals", _, [small, other]) = model.bubbleContent else {
                throw Failure(description: "two that fit: \(String(describing: model.bubbleContent))")
            }

            // One that fits beside one that doesn't: the small one is left alone, and said so.
            model.drop([small, Files.report], on: .compress(presetID: "discord"), adding: false)
            try await copied(3)
            let files = try require(world.environment.copiedFiles.last, "the files")
            try expectEqual(files.map(\.lastPathComponent), ["clip.mp4", "report (Discord).mp4"], "both, in the order they were dropped")
            try expectEqual(files.first, small, "the first is the original")
            if case .fileCopied(let title, _, _, let line, let place, _) = model.bubbleContent {
                try expectEqual(title, "Files copied", "the title")
                try expectEqual(line, "−99 % · 1 already fit", "the line")
                try expectEqual(place, "Show in Finder, next to the original", "one made file needs no folder")
            } else {
                throw Failure(description: "the bubble for a mix: \(String(describing: model.bubbleContent))")
            }

            // Then send: the original is what goes up.
            model.drop([small], on: .compressThenSend(presetID: "email"), adding: false)
            try await until("it's sent") { world.upload.packages.count == 1 && world.jobs.isEmpty }
            try expectEqual(world.upload.packages.last?.map(\.name), ["clip.mp4"], "a chain sends the original")
            try expect(FileManager.default.fileExists(atPath: small.path), "which stays where it was")

            // Custom…'s settings were chosen for the file, so there it's done as asked.
            model.openCustom([small])
            model.customSettings.compress.video.sizeLimit = .megabytes(25)
            model.startCustomCompression()
            try await copied(4)
            try expectEqual(world.environment.copiedFiles.last?.map(\.lastPathComponent), ["clip (Custom).mp4"], "Custom… compresses it")
        }
    }))

    scenarios.append(("no warning for a video that may already fit", {
        // 16 MB, and so long that encoding it again couldn't get it under Discord's 20 or Email's
        // 15 MB: as an MP4 it may stay as it is, as a .mov it can't.
        let long = try clip("long.mp4", 16_000_000), mov = try clip("long.mov", 16_000_000)
        let service = CompressServiceBox(HourLong())
        let settings = Dictionary(uniqueKeysWithValues: CompressPreset.shipped.map { ($0.id, $0.settings) })
        let mp4s = await AppModel.estimates(for: [long], settings: settings, service: service)
        try expectEqual(mp4s["discord"], PresetEstimate(bytes: 16_000_000), "under Discord's limit already")
        try expectEqual(mp4s["email"]?.misfits, 1, "over Email's")
        let movs = await AppModel.estimates(for: [mov], settings: settings, service: service)
        try expectEqual(movs["discord"]?.misfits, 1, "a .mov is always encoded")
    }))

    scenarios.append(("a video that won't fit", {
        // 7 GB at the prototype's 40 Mbit/s is 23 minutes: at least 26.3 MB.
        let talk = try clip("talk.mov", 7_000_000_000)
        let words = (title: "talk.mov won’t fit in 20 MB", line: "Even at the lowest quality it’s about 26.3 MB.")
        try await withWorld { world in
            let model = world.model
            @MainActor func fail() async throws {
                model.drop([talk], on: .compress(presetID: "discord"), adding: false)
                try await until("the job is queued") { !world.jobs.isEmpty }
                try await world.finish()
            }
            // The zone says so before the drop.
            try await world.drag([talk])
            try expectEqual(try world.zone().tiles, [
                ZoneContent.Tile(presetID: "discord", name: "Discord", hint: "Won’t fit", isWarning: true),
                ZoneContent.Tile(presetID: "instagram", name: "Instagram", hint: "1080p"),
                ZoneContent.Tile(presetID: "email", name: "Email", hint: "Won’t fit", isWarning: true),
            ], "the tiles")
            try expect(!(try world.zone().isWarning), "nothing is wrong with sending it")
            model.dragOver(.compress(presetID: "discord"))
            try expectEqual(try world.zone().title, "Won’t fit in 20 MB", "over Discord")
            try expectEqual(try world.zone().detail.full, "26.3 MB at best · send a link instead", "the line")
            try expect(try world.zone().isWarning, "in orange")
            model.dragOver(.compressThenSend(presetID: "email"))
            try expectEqual(try world.zone().title, "Won’t fit in 15 MB", "over Email's strip")
            model.dragOver(.compress(presetID: "instagram"))
            try expectEqual(try world.zone().title, "Release to compress for Instagram", "Instagram has no size limit")
            // One of several.
            try await world.drag([Files.teaser, talk])
            model.dragOver(.compress(presetID: "discord"))
            try expectEqual(try world.zone().title, "1 of 2 won’t fit in 20 MB", "one of two")
            model.endDrag()

            // Dropped anyway: Send as Link sends the original, on its own.
            model.collect([Files.invoice])
            try await until("something is collected") { model.collected.count == 1 }
            try await fail()
            try expectEqual(model.bubbleContent, .wontFit(title: words.title, line: words.line, sendLabel: "Send as Link"), "the bubble")
            await pause(World.timings.failedBubble * 1.5)
            try expect(model.bubble != nil, "it waits for an answer")
            model.bubbleClicked()
            try expect(model.bubble != nil && world.jobs.isEmpty, "a click beside the buttons does nothing")
            model.sendInstead()
            try expect(model.bubble == nil, "the bubble goes")
            try await until("the original is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .send, "it's sent")
            try await world.finish()
            try expectEqual(world.upload.packages.last?.map(\.name), ["talk.mov"], "the original, without what's collected")
            try expectEqual(model.collected.count, 1, "which is still collected")
            if case .linkCopied = model.bubbleContent {} else { throw Failure(description: "a link: \(String(describing: model.bubbleContent))") }
            model.clearCollected()

            // Not Now, a click elsewhere and Esc-less closing: nothing is sent.
            let sent = world.upload.sessionCount
            try await fail()
            model.dontSendInstead()
            try expect(model.bubble == nil, "Not Now closes it")
            try await fail()
            model.clickedOutside()
            try expect(model.bubble == nil, "so does a click elsewhere")
            await pause(0.03)
            try expectEqual(world.upload.sessionCount, sent, "nothing was sent")

            // Dropped with another: nothing was made of that one either, so both go, and it says so.
            model.drop([Files.teaser, talk], on: .compress(presetID: "discord"), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expectEqual(model.bubbleContent, .wontFit(title: words.title, line: words.line, sendLabel: "Send All 2 as Link"), "two files")
            model.sendInstead()
            try await until("both are queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expectEqual(world.upload.packages.last?.count, 2, "both originals")

            // Seen too late: another drop takes its place while the panel is still open.
            model.compress([talk], presetID: "discord", thenSend: false)
            model.togglePanel()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            model.send([Files.invoice])
            try await until("the invoice is queued") { !world.jobs.isEmpty }
            try await world.finish()
            model.togglePanel()
            model.togglePanel()
            if case .wontFit = model.bubbleContent { throw Failure(description: "an old failure came out with a later panel") }

            // With the panel open it comes out when the panel closes, and still offers the link.
            model.compress([talk], presetID: "discord", thenSend: false)
            model.togglePanel()
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            model.togglePanel()
            try expectEqual(model.bubbleContent, .wontFit(title: words.title, line: words.line, sendLabel: "Send as Link"), "the bubble after the panel")
            model.dontSendInstead()

            // quickUschovna off: the same words, without the offer, and it goes by itself.
            model.setTool(.send, on: false)
            try await world.drag([talk])
            model.dragOver(.compress(presetID: "discord"))
            try expectEqual(try world.zone().detail.full, "26.3 MB at best", "no link to offer")
            model.endDrag()
            try await fail()
            try expectEqual(model.bubbleContent, .failed(title: words.title, line: words.line), "the bubble without quickUschovna")
            try await until("it goes by itself") { model.bubble == nil }
            model.setTool(.send, on: true)

            // Over 30 GB a link isn't an answer either.
            model.compress([Files.wedding], presetID: "discord", thenSend: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            if case .failed = model.bubbleContent {} else { throw Failure(description: "45 GB: \(String(describing: model.bubbleContent))") }
        }
        // Without a sender yet it asks for one first, and then sends only that file.
        try await withWorld(World(email: nil)) { world in
            let model = world.model
            model.collect([Files.invoice])
            try await until("something is collected") { model.collected.count == 1 }
            model.compress([talk], presetID: "discord", thenSend: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            model.sendInstead()
            try await until("it asks for the sender") { if case .email = model.bubble { true } else { false } }
            model.emailDraft = "name@example.com"
            model.submitBubbleEmail()
            try await until("the original is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expectEqual(world.upload.packages.last?.map(\.name), ["talk.mov"], "the original alone")
            try expectEqual(model.collected.count, 1, "the collection stays")
        }
    }))

    scenarios.append(("dragging what was made out of the bubble", {
        try await withWorld { world in
            let model = world.model
            model.compress([Files.report], presetID: "discord", thenSend: false)
            try await until("the file is copied") { if case .filesCopied = model.bubble { true } else { false } }
            model.setBubbleHovered(true)
            model.setDraggingOut(true)
            // The app's own drag opens no zone, and the icon doesn't take it.
            let files = try require(world.environment.copiedFiles.last, "the file")
            model.beginDrag(files, adding: false)
            model.openDropZone()
            try expect(model.drag == nil && !model.isDropZoneOpen, "no zone for the app's own drag")
            try expect(!model.acceptsDrop(of: files, adding: false), "the icon doesn't take it either")
            // The bubble stays while the file is on its way, though the pointer left it long ago.
            model.setBubbleHovered(false)
            await pause(World.timings.copiedBubble * 2)
            try expect(model.isBubbleVisible, "the bubble waits for the drag")
            model.setDraggingOut(false)
            try expect(model.isBubbleVisible, "and stays a moment after it")
            try await until("then it goes") { model.bubble == nil }
            // Other drags are taken again.
            try await world.drag([Files.teaser])
            try expect(model.isDropZoneOpen, "a real drag opens the zone")
            model.endDrag()

            // Out of Recent: the row has its files, a link's has none.
            model.togglePanel()
            try expectEqual(world.recent.first?.files, files, "the row's files")
            model.setDraggingOut(true)
            try expect(model.isPanelOpen, "the panel stays open")
            model.setDraggingOut(false)
            try expect(model.isPanelOpen, "and after")
            model.togglePanel()
            model.send([Files.invoice])
            try await until("the link is copied") { if case .linkCopied = model.bubble { true } else { false } }
            try expectEqual(world.recent.first?.files, [], "a link has no files to drag")
        }
    }))

    scenarios.append(("a link's QR code", {
        try await withWorld { world in
            let model = world.model
            model.compress([Files.teaser], presetID: "discord", thenSend: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            model.send([Files.invoice])
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            let link = try require(world.environment.copiedLinks.last, "the link")
            model.togglePanel()
            let rows = world.recent
            model.showCode(rows[1].id)
            try expectEqual(world.panel.level, .main, "a file has no code")
            model.showCode(rows[0].id)
            try expectEqual(world.panel.level, .code, "a link has one, a level down")
            let expires = try require(Calendar.current.date(byAdding: .day, value: 14, to: .now), "the expiry")
            try expectEqual(world.panel.code, PanelContent.Code(text: link.absoluteString, name: SplitName(head: "invoice-september.pdf"),
                                                                expires: "Expires \(Format.day(expires))"), "the code")
            model.showMainPanel()
            try expectEqual(world.panel.level, .main, "‹ Recent goes back")
            try expect(world.panel.code == nil, "and the code goes")
            model.showCode(rows[0].id)
            model.escape()
            try expect(!model.isPanelOpen, "Esc closes the panel")
            model.togglePanel()
            try expectEqual(world.panel.level, .main, "which reopens on its main level")
        }
        // A link that ran out has nothing to show.
        let old = HistoryRecord(id: UUID(), label: "old.pdf", bytes: 1, date: .now.addingTimeInterval(-15 * 86_400),
                                content: .link(url: URL(string: "https://www.uschovna.cz/zasilka/AAAA/")!, expires: .now.addingTimeInterval(-86_400)))
        try expect(PanelPresentation.code(for: old) == nil, "no code for a link that's gone")
        try expect(PanelPresentation.code(for: nil) == nil, "nor for a record that is")
    }))

    scenarios.append(("Space shows a Recent row in Quick Look", {
        try await withWorld { world in
            let model = world.model, environment = world.environment
            for file in [Files.teaser, Files.recording] {
                model.compress([file], presetID: "discord", thenSend: false)
                try await until("the job is queued") { !world.jobs.isEmpty }
                try await world.finish()
            }
            model.send([Files.invoice])
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expect(!model.previewKeyPressed(), "nothing to show with the panel closed")
            model.togglePanel()
            let rows = world.recent
            try expect(!model.previewKeyPressed(), "nor with no row under the pointer")
            model.setRecentHovered(rows[0].id, true)
            try expect(!model.previewKeyPressed(), "nor for a link")
            // Onto a file's row: the new row's hover may come before the old one's leaving.
            model.setRecentHovered(rows[1].id, true)
            model.setRecentHovered(rows[0].id, false)
            try expect(model.previewKeyPressed(), "a file's row shows its file")
            try expectEqual(environment.previewed, rows[1].files, "that file")
            model.setRecentHovered(rows[1].id, false)
            model.setRecentHovered(rows[2].id, true)
            try expect(model.previewKeyPressed(), "another row takes over")
            try expectEqual(environment.previewed, rows[2].files, "with its own")
            try expect(model.previewKeyPressed(), "the same row again")
            try expect(!environment.isPreviewOpen, "closes it")
            // Esc closes Quick Look first, then the panel.
            _ = model.previewKeyPressed()
            try expect(environment.isPreviewOpen && model.hasSomethingToEscape, "open again")
            model.escape()
            try expect(!environment.isPreviewOpen && model.isPanelOpen, "Esc closes Quick Look and leaves the panel")
            _ = model.previewKeyPressed()
            model.escape()
            model.escape()
            try expect(!model.isPanelOpen, "and the next one the panel")
            // The panel takes Quick Look with it.
            model.togglePanel()
            model.setRecentHovered(rows[1].id, true)
            _ = model.previewKeyPressed()
            model.togglePanel()
            try expect(!environment.isPreviewOpen, "closing the panel closes it")
            // A space typed into the sender's address is a space.
            model.togglePanel()
            model.setRecentHovered(rows[1].id, true)
            model.startEditingEmail()
            try expect(!model.previewKeyPressed(), "not while the sender is being typed")
            model.endEditingEmail()
            // A file that's gone has nothing to show.
            for file in rows[1].files { try FileManager.default.removeItem(at: file) }
            try expect(!model.previewKeyPressed(), "nothing for a file that was deleted")
        }
    }))

    scenarios.append(("each new target is a tick", {
        try await withWorld { world in
            let model = world.model, environment = world.environment
            try await world.drag([Files.report])
            try expectEqual(environment.tickCount, 0, "opening the zone is none")
            model.dragOver(.send)
            model.dragOver(.send)
            try expectEqual(environment.tickCount, 1, "one, however long it stays")
            model.dragOver(.compress(presetID: "discord"))
            model.dragOver(.compressThenSend(presetID: "discord"))
            try expectEqual(environment.tickCount, 3, "one for each part of a tile")
            model.dragOver(nil)
            try expectEqual(environment.tickCount, 3, "none for leaving")
            model.dragOver(.custom)
            try expectEqual(environment.tickCount, 4, "one for coming back")
            model.endDrag()
            model.dragOver(.send)
            try expectEqual(environment.tickCount, 4, "none without a drag")
        }
    }))

    return scenarios
}

/// A compressor that knows every video is an hour long, as Spotlight would tell the real one.
private final class HourLong: CompressService {
    nonisolated func quickInfo(for url: URL) async -> MediaInfo? {
        guard let kind = MediaKind.of(url) else { return nil }
        var info = MediaInfo(url: url, kind: kind, bytes: FileMeasure.fileSize(of: url))
        info.duration = 3600
        return info
    }
    nonisolated func probe(_ url: URL) async -> MediaInfo? { await quickInfo(for: url) }
    nonisolated func estimatedBytes(for info: MediaInfo, settings: CompressSettings) -> Int64 { 80_000_000 }
    func makeSession(for request: CompressRequest) -> CompressSession { fatalError("only asked for estimates") }
}
