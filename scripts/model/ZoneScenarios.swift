// The drop zone: what it offers for what's dragged, its three shapes and their geometry, and every
// string it says (spec sheet § The drop zone, § Every string).

import CoreGraphics
import Foundation

func zoneScenarios() -> [Scenario] {
    var scenarios: [Scenario] = []

    scenarios.append(("what the zone offers", {
        try await withWorld { world in
            @MainActor func offered(_ items: [URL], adding: Bool = false) -> [String] {
                world.model.targets(for: items, adding: adding).map(name(of:))
            }
            // Only videos and images: the send area, a tile per preset with its strip, Custom…, and
            // the formats they can have.
            try expectEqual(offered([Files.report]), shelfTargets + ["to:mp4"], "a video")
            try expectEqual(offered(Files.photos), shelfTargets + ["to:jpg", "to:png"], "six photos")
            try expectEqual(offered([Files.report] + Files.photos), shelfTargets + ["to:jpgAndMP4"], "a video and photos")
            // A folder, a PDF, anything else, or a mix with one: sending only.
            try expectEqual(offered([Files.rawFootage]), ["send"], "a folder")
            try expectEqual(offered([Files.invoice]), ["send"], "a PDF")
            try expectEqual(offered([Files.report, Files.invoice]), ["send"], "a video and a PDF")
            try expectEqual(offered([Files.report, Files.rawFootage]), ["send"], "a video and a folder")
            // Anything, with ⌥ held: add only.
            try expectEqual(offered([Files.report], adding: true), ["add"], "a video with ⌥")
            try expectEqual(offered([Files.rawFootage], adding: true), ["add"], "a folder with ⌥")
            try expectEqual(offered([]), [], "nothing")
            // The icon takes what the zone has a target for.
            try expect(world.model.acceptsDrop(of: [Files.invoice], adding: false), "the icon should take a PDF")

            // Compressor off: today's zone, for everything.
            world.model.setTool(.compress, on: false)
            try expectEqual(offered([Files.report]), ["send"], "a video, Compressor off")
            try expectEqual(offered([Files.report], adding: true), ["add"], "a video with ⌥, Compressor off")
            world.model.setTool(.compress, on: true)

            // quickUschovna off: tiles without their strips, and Custom…. A folder or a PDF opens no zone.
            world.model.setTool(.send, on: false)
            try expectEqual(offered([Files.report]), compressTargets + ["to:mp4"], "a video, quickUschovna off")
            try expectEqual(offered(Files.photos), compressTargets + ["to:jpg", "to:png"], "photos, quickUschovna off")
            try expectEqual(offered([Files.rawFootage]), [], "a folder, quickUschovna off")
            try expectEqual(offered([Files.invoice]), [], "a PDF, quickUschovna off")
            // ⌥ means collecting, which is quickUschovna's: without it ⌥ changes nothing.
            try expectEqual(offered([Files.report], adding: true), compressTargets + ["to:mp4"], "a video with ⌥, quickUschovna off")
            try expect(!world.model.acceptsDrop(of: [Files.invoice], adding: false), "the icon shouldn't take a PDF with quickUschovna off")

            // Only BetterTab on: no zone, and the icon takes no drops.
            world.model.setTool(.compress, on: false)
            try expectEqual(offered([Files.report]), [], "a video, only BetterTab on")
            try expect(!world.model.acceptsDrop(of: [Files.report], adding: false), "the icon shouldn't take drops with only BetterTab on")
            world.model.beginDrag([Files.report], adding: false)
            world.model.openDropZone()
            world.model.dragOverIcon(true)
            try expect(!world.model.isDropZoneOpen && world.model.zoneContent == nil, "no zone with only BetterTab on")
            world.model.endDrag()
        }
        // quickUschovna paused by the old app: as off.
        try await withWorld(World(oldApps: [.send])) { world in
            world.model.keepOldApps()
            try expectEqual(world.model.targets(for: [Files.report], adding: false).map(name(of:)), compressTargets + ["to:mp4"],
                            "a video, quickUschovna paused")
            try expectEqual(world.model.targets(for: [Files.rawFootage], adding: false).map(name(of:)), [], "a folder, quickUschovna paused")
        }
    }))

    scenarios.append(("zone shapes and their heights", {
        // The spec sheet's heights are 88, 200 and 155. Its parts for the shelf add up to half a
        // point less, as the prototype's own boxes do (a tile is 1.5 + 24 + 0.5 + 54 + 1.5), and
        // `ZoneLayout` goes by the parts.
        try expectEqual(ZoneLayout.height(of: .sendOnly), 88, "the send area alone")
        try expectEqual(ZoneLayout.height(of: .shelf), 199.5, "with the shelf")
        try expectEqual(ZoneLayout.height(of: .compressOnly), 155, "Compressor alone")
        try expectEqual(ZoneLayout.tileHeight(hasStrip: true), 81.5, "a tile with its strip")
        try expectEqual(ZoneLayout.tileHeight(hasStrip: false), 65, "a tile without one")

        try await withWorld { world in
            try await world.drag([Files.report])
            try expectEqual(try world.zone().shape, .shelf, "a video's zone")
            try expectEqual(try world.zone().mainTarget, .send, "its send area")
            try expectEqual(try world.zone().tiles.map(\.presetID), ["discord", "instagram", "email"], "its tiles")
            // ⌥ going down mid-drag: only adding, 88 high; the tiles come back when it's let go.
            world.model.dragAdding(true)
            try expectEqual(try world.zone().shape, .sendOnly, "a video's zone with ⌥")
            try expectEqual(try world.zone().mainTarget, .add, "its send area with ⌥")
            try expect(try world.zone().tiles.isEmpty, "no tiles with ⌥")
            world.model.dragAdding(false)
            try expectEqual(try world.zone().shape, .shelf, "a video's zone after ⌥")

            try await world.drag([Files.rawFootage])
            try expectEqual(try world.zone().shape, .sendOnly, "a folder's zone")
            try await world.drag([Files.report, Files.invoice])
            try expectEqual(try world.zone().shape, .sendOnly, "a mixed drag's zone")

            world.model.endDrag()
            world.model.setTool(.send, on: false)
            try await world.drag([Files.report])
            try expectEqual(try world.zone().shape, .compressOnly, "a video's zone, quickUschovna off")
            try expectEqual(try world.zone().mainTarget, nil, "no send area, quickUschovna off")
            try expectEqual(try world.zone().tiles.count, 3, "its tiles, quickUschovna off")

            world.model.endDrag()
            world.model.setTool(.send, on: true)
            world.model.setTool(.compress, on: false)
            try await world.drag([Files.report])
            try expectEqual(try world.zone().shape, .sendOnly, "a video's zone, Compressor off")
            world.model.endDrag()

            // A drop that outlives its drag still finds its target: the zone is worked out afresh
            // from what was dropped, and it's the same zone.
            world.model.setTool(.compress, on: true)
            try expect(world.model.zoneContent == nil, "no drag, no zone")
            let afresh = try require(world.model.zoneContent(for: [Files.report], adding: false), "the zone for a late drop")
            try expectEqual(afresh.shape, .shelf, "its shape")
            try expectEqual(Set(ZoneLayout.frames(for: afresh).map { name(of: $0.target) }), Set(shelfTargets + ["to:mp4"]), "its targets")
            try expectEqual(world.model.zoneContent(for: [Files.report], adding: true)?.mainTarget, .add, "with ⌥")
            world.model.setTool(.send, on: false)
            world.model.setTool(.compress, on: false)
            try expect(world.model.zoneContent(for: [Files.report], adding: false) == nil, "nothing to offer, no zone")
        }
    }))

    scenarios.append(("the zone opens near the icon, for what it can offer", {
        try await withWorld { world in
            world.model.beginDrag([Files.report], adding: false)
            try expect(!world.model.isDropZoneOpen, "a drag far from the icon opens nothing")
            world.model.openDropZone()
            try expect(world.model.isDropZoneOpen, "near the icon the zone opens")
            world.model.endDrag()
            try expect(!world.model.isDropZoneOpen && world.model.drag == nil, "it closes when the drag ends")
            // Reaching the icon itself opens it too.
            world.model.beginDrag([Files.report], adding: false)
            world.model.dragOverIcon(true)
            try expect(world.model.isDropZoneOpen, "over the icon the zone opens")
            try expectEqual(world.model.iconGlyph, .target, "the icon under a drag")
            world.model.dragOverIcon(false)
            try expect(world.model.isDropZoneOpen, "and stays until the drag ends")
            try expectEqual(world.model.iconGlyph, .idle, "the icon once the drag has left it")
            world.model.dragOver(.custom)
            try expectEqual(world.model.iconGlyph, .target, "the icon while a zone target is under the drag")
            world.model.endDrag()
            // A drag starts with the panel open: the panel gives way, as in the prototype.
            world.model.togglePanel()
            world.model.beginDrag([Files.report], adding: false)
            try expect(!world.model.isPanelOpen, "a drag closes the panel")
            world.model.endDrag()
        }
    }))

    scenarios.append(("zone geometry and hit-testing", {
        try await withWorld { world in
            try await world.drag([Files.report])
            let shelf = try world.zone()
            let frames = Dictionary(uniqueKeysWithValues: ZoneLayout.frames(for: shelf).map { (name(of: $0.target), $0.frame) })
            try expectEqual(Set(frames.keys), Set(shelfTargets + ["to:mp4"]), "the shelf's targets")
            try expectEqual(frames["send"], CGRect(x: 6, y: 6, width: 288, height: 64), "the send area on the shelf")
            try expectEqual(frames["czs:discord"], CGRect(x: 6, y: 76, width: 92, height: 26), "Discord's strip")
            try expectEqual(frames["cz:discord"], CGRect(x: 6, y: 102, width: 92, height: 55.5), "Discord's tile")
            try expectEqual(frames["cz:instagram"], CGRect(x: 104, y: 102, width: 92, height: 55.5), "Instagram's tile")
            try expectEqual(frames["cz:email"], CGRect(x: 202, y: 102, width: 92, height: 55.5), "Email's tile")
            try expectEqual(frames["custom"], CGRect(x: 6, y: 163.5, width: 288, height: 30), "Custom…")
            try expectEqual(frames["to:mp4"], CGRect(x: 6, y: 199.5, width: 288, height: 30), "the format")
            @MainActor func hit(_ x: CGFloat, _ y: CGFloat, in content: ZoneContent) -> String {
                ZoneLayout.target(at: CGPoint(x: x, y: y), in: content).map(name(of:)) ?? "none"
            }
            // Every target's own middle.
            for (target, frame) in frames {
                try expectEqual(hit(frame.midX, frame.midY, in: shelf), target, "the middle of \(target)")
            }
            // The gaps and the padding go to the nearest target.
            try expectEqual(hit(50, 71, in: shelf), "send", "just under the send area")
            try expectEqual(hit(50, 75, in: shelf), "czs:discord", "just over Discord's strip")
            try expectEqual(hit(100, 120, in: shelf), "cz:discord", "the gap, nearer Discord")
            try expectEqual(hit(102.5, 120, in: shelf), "cz:instagram", "the gap, nearer Instagram")
            try expectEqual(hit(200, 90, in: shelf), "czs:email", "the gap beside Email's strip")
            try expectEqual(hit(150, 159, in: shelf), "cz:instagram", "just under Instagram's tile")
            try expectEqual(hit(150, 162, in: shelf), "custom", "just over Custom…")
            try expectEqual(hit(0, 0, in: shelf), "send", "the top-left corner")
            try expectEqual(hit(299, 195, in: shelf), "custom", "just under Custom…")
            try expectEqual(hit(299, 235, in: shelf), "to:mp4", "the bottom-right corner")
            try expectEqual(hit(-20, 130, in: shelf), "cz:discord", "left of the surface")

            // ⌥: one target, wherever the drop lands.
            world.model.dragAdding(true)
            let adding = try world.zone()
            try expectEqual(ZoneLayout.frames(for: adding).map { name(of: $0.target) }, ["add"], "the zone's targets with ⌥")
            try expectEqual(ZoneLayout.frames(for: adding).first?.frame, CGRect(x: 6, y: 6, width: 288, height: 76), "the send area alone")
            try expectEqual(hit(150, 44, in: adding), "add", "the middle with ⌥")
            try expectEqual(hit(3, 86, in: adding), "add", "a corner with ⌥")
            world.model.endDrag()

            // quickUschovna off: the header has no target of its own, so it belongs to the tiles.
            world.model.setTool(.send, on: false)
            try await world.drag([Files.report])
            let alone = try world.zone()
            let aloneFrames = Dictionary(uniqueKeysWithValues: ZoneLayout.frames(for: alone).map { (name(of: $0.target), $0.frame) })
            try expectEqual(Set(aloneFrames.keys), Set(compressTargets + ["to:mp4"]), "Compressor's targets alone")
            try expectEqual(aloneFrames["cz:discord"], CGRect(x: 6, y: 48, width: 92, height: 65), "Discord's tile without a strip")
            try expectEqual(aloneFrames["custom"], CGRect(x: 6, y: 119, width: 288, height: 30), "Custom… under the tiles")
            try expectEqual(hit(150, 20, in: alone), "cz:instagram", "the header, over Instagram")
            try expectEqual(hit(250, 80, in: alone), "cz:email", "Email's tile")
            try expectEqual(hit(150, 140, in: alone), "custom", "Custom…")
        }
    }))

    scenarios.append(("the zone's voice", {
        try await withWorld { world in
            let model = world.model
            @MainActor func says(_ title: String, _ detail: String, _ glyph: Glyph, speaking: Bool, _ what: String) throws {
                let zone = try world.zone()
                try expectEqual(zone.title, title, "\(what): title")
                try expectEqual(zone.detail.full, detail, "\(what): line")
                try expectEqual(zone.glyph, glyph, "\(what): mark")
                try expectEqual(zone.isSpeaking, speaking, "\(what): accent")
            }
            try await world.drag([Files.report])
            try says("Drop here to send", "report.mov · 2.4 GB", .send, speaking: false, "a video, nothing under it")
            try expectEqual(try world.zone().detail, SplitName(head: "report.mov", tail: " · 2.4 GB"), "the line's two parts")
            try expectEqual(try world.zone().tiles, [
                ZoneContent.Tile(presetID: "discord", name: "Discord", hint: "Up to 20 MB"),
                ZoneContent.Tile(presetID: "instagram", name: "Instagram", hint: "1080p"),
                ZoneContent.Tile(presetID: "email", name: "Email", hint: "Up to 15 MB"),
            ], "the tiles for a video")
            model.dragOver(.send)
            try says("Release to send", "report.mov · 2.4 GB", .sendOpen, speaking: true, "over the send area")
            try expectEqual(try world.zone().over, .send, "what's under the drag")
            model.dragOver(.compress(presetID: "discord"))
            try says("Release to compress for Discord", "report (Discord).mp4 · about 19.2 MB", .compress, speaking: true, "over Discord")
            model.dragOver(.compress(presetID: "instagram"))
            try says("Release to compress for Instagram", "report (Instagram).mp4 · about 363.1 MB", .compress, speaking: true, "over Instagram")
            model.dragOver(.compressThenSend(presetID: "email"))
            try says("Release to compress, then send", "Email size · about 14.4 MB · one link", .compress, speaking: true, "over Email's strip")
            model.dragOver(.compressThenSend(presetID: "discord"))
            try says("Release to compress, then send", "Discord size · about 19.2 MB · one link", .compress, speaking: true, "over Discord's strip")
            model.dragOver(.custom)
            try says("Release to choose settings", "report.mov · 2.4 GB", .custom, speaking: true, "over Custom…")
            // Over the icon is over the first target.
            model.dragOver(nil)
            model.dragOverIcon(true)
            try says("Release to send", "report.mov · 2.4 GB", .sendOpen, speaking: true, "over the icon")
            try expectEqual(try world.zone().over, .send, "the icon stands for the first target")
            model.dragOverIcon(false)

            // ⌥ held.
            model.dragAdding(true)
            try says("Drop here to add", "report.mov · 2.4 GB", .send, speaking: false, "with ⌥")
            model.dragOver(.add)
            try says("Release to add", "report.mov · 2.4 GB", .sendOpen, speaking: true, "over the send area with ⌥")
            // ⌥ let go over a tile's place: the target is found again on the drag's next move.
            model.dragAdding(false)
            try expectEqual(try world.zone().over, nil, "nothing counts as under the drag when ⌥ changes")

            // A folder shows no size before the drop.
            try await world.drag([Files.rawFootage])
            try says("Drop here to send", "Raw footage.zip", .send, speaking: false, "a folder")
            try await world.drag([Files.report, Files.rawFootage])
            try says("Drop here to send", "2 files", .send, speaking: false, "a video and a folder")
            try await world.drag([Files.invoice])
            try says("Drop here to send", "invoice-september.pdf · 212 KB", .send, speaking: false, "a PDF")

            // Photos: the tiles show their photo hints, and several results go into a new folder.
            try await world.drag(Files.photos)
            try says("Drop here to send", "6 files · 18.6 MB", .send, speaking: false, "six photos")
            try expectEqual(try world.zone().tiles.map(\.hint), ["Up to 20 MB", "1080 px wide", "Up to 15 MB"], "the tiles for photos")
            model.dragOver(.compress(presetID: "instagram"))
            try says("Release to compress for Instagram", "6 files in a new folder · about 2.1 MB", .compress, speaking: true, "photos over Instagram")
            model.dragOver(.compressThenSend(presetID: "instagram"))
            try says("Release to compress, then send", "Instagram size · about 2.1 MB · one link", .compress, speaking: true, "photos over Instagram's strip")
            try await world.drag([Files.photos[0]])
            model.dragOver(.compress(presetID: "discord"))
            try says("Release to compress for Discord", "IMG_2041 (Discord).jpg · about 3 MB", .compress, speaking: true, "one photo over Discord")
            // A video and photos together keep the video hints.
            try await world.drag([Files.report] + Files.photos)
            try expectEqual(try world.zone().tiles.map(\.hint), ["Up to 20 MB", "1080p", "Up to 15 MB"], "the tiles for a mix of both")

            // Over 30 GB: the send area's line turns orange; the tiles and Custom… still take it.
            try await world.drag([Files.wedding])
            try says("Drop here to send", "45 GB, over the 30 GB limit", .send, speaking: false, "over the limit")
            try expect(try world.zone().isWarning, "the line is orange over the limit")
            model.dragOver(.send)
            try says("Release to send", "45 GB, over the 30 GB limit", .sendOpen, speaking: true, "over the limit, over the send area")
            try expect(try world.zone().isWarning, "still orange over the send area")
            model.dragOver(.compress(presetID: "discord"))
            try says("Won’t fit in 20 MB", "168.8 MB at best", .compress, speaking: true, "over the limit, over Discord: a link isn't an answer either")
            model.dragOver(.compress(presetID: "instagram"))
            try says("Release to compress for Instagram", "wedding-4k-master (Instagram).mp4 · about 6.81 GB", .compress, speaking: true, "over the limit, over Instagram")
            try expect(!(try world.zone().isWarning), "a tile's line isn't a warning")
            model.dragAdding(true)
            try expect(!(try world.zone().isWarning), "no warning while ⌥ is held")

            // A long name: the head takes the ellipsis, the extension stays, 26 characters and up.
            try await world.drag([Files.long])
            let long = try world.zone().detail
            try expectEqual(long.head + long.tail, "\(Files.long.lastPathComponent) · 3.2 GB", "a long name, whole")
            try expectEqual(long.tail, "ledni.mov · 3.2 GB", "a long name's tail")
            model.dragOver(.compress(presetID: "discord"))
            let result = try world.zone().detail
            try expect(result.tail.hasPrefix(" (Discord).mp4 · about "), "a result's “ (Discord).mp4” stays whole in the tail: \(result.tail)")

            // While something is collected, the send area counts it too: what the drop would make.
            model.endDrag()
            model.collect([Files.invoice])
            try await until("the invoice is collected") { model.collected.count == 1 }
            try await world.drag([Files.contract])
            try says("Drop here to send", "2 files · 4.4 MB", .send, speaking: false, "with something collected")
            model.dragAdding(true)
            try says("Drop here to add", "2 files · 4.4 MB", .send, speaking: false, "adding to what's collected")
            try await world.drag([Files.invoice])
            try says("Drop here to send", "invoice-september.pdf · 212 KB", .send, speaking: false, "dragging what's already collected")
            // A preset's line is about the drag alone: the collection isn't compressed.
            try await world.drag([Files.report])
            try says("Drop here to send", "2 files · 2.4 GB", .send, speaking: false, "a video with something collected")
            model.dragOver(.custom)
            try says("Release to choose settings", "report.mov · 2.4 GB", .custom, speaking: true, "Custom… with something collected")
            model.endDrag()
            model.clearCollected()

            // quickUschovna off: the header.
            model.setTool(.send, on: false)
            try await world.drag([Files.report])
            try says("Drop on a preset to compress", "report.mov · 2.4 GB", .compress, speaking: false, "quickUschovna off")
            model.dragOver(.compress(presetID: "email"))
            try says("Release to compress for Email", "report (Email).mp4 · about 14.4 MB", .compress, speaking: true, "quickUschovna off, over Email")
            model.dragOver(nil)
            model.dragOverIcon(true)
            try says("Release to compress for Discord", "report (Discord).mp4 · about 19.2 MB", .compress, speaking: true, "quickUschovna off, over the icon")
            model.endDrag()
            // And over 30 GB means nothing there: nothing is being sent.
            try await world.drag([Files.wedding])
            try says("Drop on a preset to compress", "wedding-4k-master.mov · 45 GB", .compress, speaking: false, "quickUschovna off, a huge video")
            try expect(!(try world.zone().isWarning), "no warning when sending isn't offered")
        }
    }))

    return scenarios
}
