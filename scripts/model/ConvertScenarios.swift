// Converting: which formats the zone offers for what's dragged, where they are and what they say,
// and a drop on one from its row to Recent.

import CoreGraphics
import Foundation

func convertScenarios() -> [Scenario] {
    var scenarios: [Scenario] = []

    scenarios.append(("which formats are offered", {
        func offered(_ names: String...) -> [Conversion] {
            Conversion.offered(for: names.map { URL(filePath: "/nowhere/\($0)") })
        }
        // A photo: every format it doesn't have yet.
        try expectEqual(offered("a.heic"), [.jpg, .png], "a HEIC")
        try expectEqual(offered("a.JPG"), [.png, .heic], "a JPG")
        try expectEqual(offered("a.jpeg"), [.png, .heic], "a JPG with the long extension")
        try expectEqual(offered("a.png"), [.jpg, .heic], "a PNG")
        for name in ["a.webp", "a.tiff", "a.avif", "a.gif", "a.dng", "a.heif"] { try expectEqual(offered(name), [.jpg, .png, .heic], name) }
        // Several: what at least one of them doesn't have.
        try expectEqual(offered("a.heic", "b.HEIC"), [.jpg, .png], "two HEICs")
        try expectEqual(offered("a.heic", "b.jpg"), [.jpg, .png, .heic], "a HEIC and a JPG")
        // A video: MP4, unless that's what it is.
        for name in ["a.mov", "a.m4v", "a.avi"] { try expectEqual(offered(name), [.mp4], name) }
        try expectEqual(offered("a.mp4"), [], "an MP4")
        try expectEqual(offered("a.mp4", "b.mov"), [.mp4], "an MP4 and a MOV")
        // Both: one tile for the two of them, unless everything is fine.
        try expectEqual(offered("a.heic", "a.mov"), [.jpgAndMP4], "a photo and a video")
        try expectEqual(offered("a.jpg", "a.mov"), [.jpgAndMP4], "a JPG and a MOV")
        try expectEqual(offered("a.jpg", "a.mp4"), [], "a JPG and an MP4")
        // Anything else among them, or nothing: none.
        try expectEqual(offered("a.heic", "b.pdf"), [], "a photo and a PDF")
        try expectEqual(offered("a.heic", "folder"), [], "a photo and a folder")
        try expectEqual(offered(), [], "nothing")
        // Full size, no limit, no place.
        for conversion in Conversion.allCases {
            let video = conversion.settings.video, photo = conversion.settings.photo
            try expect(video.resolution == .original && video.frameRate == .original && video.sizeLimit == .none && video.audio == .keep && video.codec == .h264, "\(conversion): \(video)")
            try expect(photo.longestSide == .original && photo.maxWidth == nil && photo.sizeLimit == .none && !photo.keepLocation, "\(conversion): \(photo)")
        }
    }))

    scenarios.append(("the formats' row and what it says", {
        try expectEqual(ZoneLayout.height(of: .shelf, hasFormats: true), 235.5, "the shelf with formats")
        try expectEqual(ZoneLayout.height(of: .compressOnly, hasFormats: true), 191, "Compressor alone with formats")
        try expectEqual(ZoneLayout.height(of: .shelf, smallTiles: 3, hasFormats: true), 271.5, "the tallest it gets")
        try await withWorld { world in
            let model = world.model
            @MainActor func frames() throws -> [String: CGRect] {
                let zone = try world.zone()
                let frames = Dictionary(uniqueKeysWithValues: ZoneLayout.frames(for: zone).map { (name(of: $0.target), $0.frame) })
                for (target, frame) in frames {
                    try expectEqual(ZoneLayout.target(at: CGPoint(x: frame.midX, y: frame.midY), in: zone).map(name(of:)), target, "the middle of \(target)")
                    try expect(frame.maxX <= 294 && frame.maxY <= ZoneLayout.height(of: zone) - 6, "\(target) is inside")
                }
                return frames
            }
            @MainActor func says(_ title: String, _ detail: String, over conversion: Conversion) throws {
                model.dragOver(.convert(conversion))
                let zone = try world.zone()
                try expectEqual(zone.title, title, "the title over \(conversion)")
                try expectEqual(zone.detail.full, detail, "the line over \(conversion)")
                try expect(zone.glyph == .convert && zone.isSpeaking && !zone.isWarning && zone.over == .convert(conversion), "over \(conversion)")
            }
            // Two halves for HEICs, under Custom…, which stays where it was.
            try await world.drag(Files.photos)
            var all = try frames()
            try expectEqual(all["custom"], CGRect(x: 6, y: 163.5, width: 288, height: 30), "Custom…")
            try expectEqual(all["to:jpg"], CGRect(x: 6, y: 199.5, width: 141, height: 30), "JPG")
            try expectEqual(all["to:png"], CGRect(x: 153, y: 199.5, width: 141, height: 30), "PNG")
            try says("Release to convert to JPG", "6 files in a new folder · full size", over: .jpg)
            try says("Release to convert to PNG", "6 files in a new folder · full size", over: .png)
            // One, and one beside a PNG, which may be left alone.
            try await world.drag([Files.photos[0]])
            try says("Release to convert to JPG", "IMG_2041.jpg · full size", over: .jpg)
            try await world.drag([Files.photos[0], Files.screenshot])
            all = try frames()
            try expectEqual(["to:jpg", "to:png", "to:heic"].map { all[$0]?.minX }, [6, 104, 202], "three, in line with the presets' tiles")
            try says("Release to convert to PNG", "2 files · full size", over: .png)
            try says("Release to convert to JPG", "2 files in a new folder · full size", over: .jpg)
            // Videos, alone and with photos.
            try await world.drag([Files.report])
            try says("Release to convert to MP4", "report.mp4 · full size", over: .mp4)
            try await world.drag([Files.report, Files.photos[0]])
            try says("Release to convert to JPG and MP4", "2 files in a new folder · full size", over: .jpgAndMP4)
            // An MP4 has nothing to be converted to: the zone is as tall as it was before there were formats.
            try await world.drag([Files.teaser])
            try expect(try world.zone().formats.isEmpty && ZoneLayout.height(of: world.zone()) == 199.5, "an MP4's zone")
            // None with ⌥, and none with the Compressor off.
            try await world.drag([Files.report])
            model.dragAdding(true)
            try expect(try world.zone().formats.isEmpty, "formats with ⌥")
            model.endDrag()
            model.setTool(.compress, on: false)
            try await world.drag([Files.report])
            try expect(try world.zone().formats.isEmpty && ZoneLayout.height(of: world.zone()) == 88, "formats with the Compressor off")
        }
    }))

    scenarios.append(("a photo converted from drop to Recent", {
        try await withWorld { world in
            let model = world.model, photo = Files.photos[0]
            world.compressionTakes(0.3, for: 3_100_000)
            try await world.drag([photo])
            model.dragOver(.convert(.jpg))
            model.drop([photo], on: .convert(.jpg), adding: false)
            try expect(!model.isDropZoneOpen, "the zone closes with the drop")
            try await until("it converts, with a speed") { world.jobs.first?.phase == .compressing && world.jobs.first?.compressRate != nil }
            try expectEqual(world.jobs[0].kind, .compress, "it never sends")
            try expectEqual(world.jobs[0].outputLabel, "IMG_2041.jpg", "what it will make")
            let row = try require(world.activity.first, "its row")
            try expect(row.status.wholeMatch(of: /Converting to JPG · (a few sec left|\d+ sec left)/) != nil, "while converting: \(row.status)")
            // One more, behind it.
            model.drop([Files.report], on: .convert(.mp4), adding: false)
            try await until("the second waits") { world.jobs.count == 2 }
            try expectEqual(world.activity.last?.status, "Waiting · to MP4", "the waiting row")
            model.quitClicked()
            try expectEqual(world.panel.quitConfirmation, "2 jobs haven’t finished.", "what Quit asks for two")
            model.cancelJob(world.jobs[1].id)
            try expectEqual(world.panel.quitConfirmation, "IMG_2041.heic hasn’t finished converting.", "and for one")
            model.cancelQuit()
            try await world.finish()

            let files = try require(world.environment.copiedFiles.last, "the file on the clipboard")
            try expectEqual(files.map(\.lastPathComponent), ["IMG_2041.jpg"], "its name says the format and nothing else")
            let size = Format.size(world.model.history[0].bytes)
            try expectEqual(world.recent.first?.name, SplitName(head: "IMG_2041.jpg"), "its Recent row")
            try expectEqual(world.recent.first?.meta, "\(size) · Converted · today", "its line")
            try expect(world.upload.packages.isEmpty, "nothing was sent")

            // The bubble says what it was. How much bigger or smaller it got isn't the point.
            model.drop([photo], on: .convert(.png), adding: false)
            try await until("the PNG is copied") { world.environment.copiedFiles.count == 2 && world.jobs.isEmpty }
            guard case .fileCopied("File copied", let name, _, "Converted from HEIC", "Show in Finder, next to the original", _) = model.bubbleContent else {
                throw Failure(description: "the bubble: \(String(describing: model.bubbleContent))")
            }
            try expectEqual(name.full, "IMG_2041.png", "its name")
        }
    }))

    scenarios.append(("several files converted at once", {
        try await withWorld { world in
            let model = world.model
            @MainActor func converted(_ items: [URL], to conversion: Conversion) async throws -> (line: String, files: [String]) {
                let count = world.environment.copiedFiles.count
                model.drop(items, on: .convert(conversion), adding: false)
                try await until("they're copied") { world.environment.copiedFiles.count == count + 1 && world.jobs.isEmpty }
                guard case .fileCopied("Files copied", _, _, let line, _, let files) = model.bubbleContent else {
                    throw Failure(description: "the bubble: \(String(describing: model.bubbleContent))")
                }
                return (line, files.map(\.lastPathComponent))
            }
            var result = try await converted(Array(Files.photos.prefix(2)), to: .jpg)
            try expectEqual(result.line, "Converted from HEIC", "all of one kind")
            try expectEqual(result.files, ["IMG_2041.jpg", "IMG_2042.jpg"], "their names")
            // From two formats, there's only what they are now.
            result = try await converted([Files.photos[0], Files.screenshot], to: .jpg)
            try expectEqual(result.line, "Converted to JPG", "of two kinds")
            // One that already was: it's left alone, and said so.
            result = try await converted([Files.photos[0], Files.screenshot], to: .png)
            try expectEqual(result.line, "1 converted · 1 unchanged", "one already was")
            try expectEqual(result.files, ["IMG_2041.png", Files.screenshot.lastPathComponent], "the original is among them")
            result = try await converted([Files.photos[0], Files.report, Files.teaser], to: .jpgAndMP4)
            try expectEqual(result.line, "2 converted · 1 unchanged", "photos and videos")
            try expectEqual(result.files, ["IMG_2041.jpg", "report.mp4", "teaser.mp4"], "each as it should be")
            // A target the zone doesn't offer for these files takes no drop.
            model.drop([Files.teaser], on: .convert(.mp4), adding: false)
            await pause(0.05)
            try expect(world.jobs.isEmpty && model.arriving.isEmpty, "an MP4 to MP4 makes nothing")
        }
    }))

    scenarios.append(("a conversion that fails", {
        try await withWorld { world in
            world.compress.nextFailure = .unreadable(name: "IMG_2041.heic")
            world.model.drop([Files.photos[0]], on: .convert(.jpg), adding: false)
            try await until("the bubble says so") { world.model.bubbleContent != nil }
            try expectEqual(world.model.bubbleContent, .failed(title: "Couldn’t convert IMG_2041.heic", line: "It isn’t a video or image this Mac can read."), "the bubble")
            try expect(world.recent.isEmpty && world.environment.copiedFiles.isEmpty, "nothing was made")
        }
        let words = AppModel.failureWords(for: CompressFailure.failed(name: "clip.mov", detail: "-1"), label: "clip.mov", converts: true)
        try expect(words == ("Couldn’t convert clip.mov", "Something went wrong while converting."), "\(words)")
    }))

    return scenarios
}
