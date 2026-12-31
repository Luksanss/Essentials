// The user's own presets: kept from Custom…, put in order and deleted in the panel, and where they
// are in the zone (`docs/spec.md` § Presets of your own).

import CoreGraphics
import Foundation

func presetScenarios() -> [Scenario] {
    var scenarios: [Scenario] = []

    /// Keeps Custom…'s settings under a name, with Custom… opened and closed around it.
    @MainActor func keep(_ name: String, in model: AppModel, _ change: (inout CompressSettings) -> Void = { _ in }) throws {
        model.openCustom([Files.report])
        change(&model.customSettings.compress)
        model.startNamingPreset()
        model.presetNameDraft = name
        model.keepPreset()
        try expectEqual(model.keptPresetName, PresetRules.tidy(name), "kept as \(name): \(model.presetNameError ?? "no error")")
        model.cancelCustomCompression()
    }

    scenarios.append(("keeping a preset from Custom…", {
        try await withWorld { world in
            let model = world.model
            model.startNamingPreset()
            try expect(!model.isNamingPreset, "only from Custom…")
            model.openCustom([Files.report])
            try expectEqual(model.customContent?.keeping, .offered, "Keep as Preset is there")
            model.customSettings.compress.video.sizeLimit = .megabytes(50)
            model.customSettings.compress.video.resolution = .p720
            model.startNamingPreset()
            try expectEqual(model.customContent?.keeping, .naming(error: nil), "the name takes the buttons' place")
            // What can't be a name, and why.
            for (name, problem) in [("", "Give it a name."), ("   ", "Give it a name."), ("A name that is too long", "Up to 14 characters."),
                                    ("a/b", "It goes in file names, so no / : \\ ( or )."), ("x (2)", "It goes in file names, so no / : \\ ( or )."),
                                    ("discord", "There’s already a “Discord”."), ("custom", "There’s already a “Custom”.")] {
                model.presetNameDraft = name
                model.keepPreset()
                try expectEqual(model.customContent?.keeping, .naming(error: problem), "the name “\(name)”")
            }
            model.presetNameDraft = "Client"
            try expect(model.presetNameError == nil, "typing clears the error")
            model.escape()
            try expect(!model.isNamingPreset && model.custom != nil, "Esc leaves the naming and keeps Custom… open")
            try expectEqual(model.presets.count, 3, "and keeps nothing")

            model.startNamingPreset()
            model.presetNameDraft = "  Client   work "
            model.keepPreset()
            try expectEqual(model.customContent?.keeping, .kept(name: "Client work"), "kept, tidied up")
            try expect(model.custom != nil && world.jobs.isEmpty, "Custom… is still open for the file")
            let kept = try require(model.presets.last, "the preset")
            try expect(kept.isKept && kept.id.hasPrefix("kept-"), "one of the user's own")
            try expectEqual(kept.name, "Client work", "its name")
            try expectEqual(kept.settings, model.customSettings.compress, "its settings")
            try expectEqual(kept.videoHint, "Up to 50 MB", "its hint")
            // Then send isn't part of a preset: its strip does that.
            model.customSettings.thenSend = true
            try expectEqual(model.customContent?.keeping, .kept(name: "Client work"), "Then send isn't a preset's setting")
            model.customSettings.compress.video.quality = 5
            try expectEqual(model.customContent?.keeping, .offered, "other settings can be kept again")
            try expectEqual(model.presets.last?.settings.video.quality, 3, "and the kept one stays as it was")
            model.cancelCustomCompression()

            // It's in the zone, and a drop on it uses it.
            try await world.drag([Files.report])
            try expectEqual(try world.zone().smallTiles, [ZoneContent.Tile(presetID: kept.id, name: "Client work", hint: "Up to 50 MB")], "its tile")
            model.dragOver(.compress(presetID: kept.id))
            try expectEqual(try world.zone().title, "Release to compress for Client work", "the title over it")
            try expectEqual(try world.zone().detail.full, "report (Client work).mp4 · about 48 MB", "the line")
            model.dragOver(.compressThenSend(presetID: kept.id))
            try expectEqual(try world.zone().detail.full, "Client work size · about 48 MB · one link", "and over its arrow")
            model.drop([Files.report], on: .compress(presetID: kept.id), adding: false)
            try await until("the job is queued") { !world.jobs.isEmpty }
            // Deleted while it works: the job goes on, and Recent keeps the name.
            model.deletePreset(kept.id)
            try expectEqual(model.presets.count, 3, "it's gone")
            try await world.finish()
            try expectEqual(world.environment.copiedFiles.last?.map(\.lastPathComponent), ["report (Client work).mp4"], "what it made")
            try expectEqual(world.recent.first?.meta, "48 MB · Client work · today", "the Recent row's line")
            try expectEqual(world.relaunch().recent.first?.meta, "48 MB · Client work · today", "and after a relaunch")
            // A drop that was on its way to it makes nothing.
            model.compress([Files.report], presetID: kept.id, thenSend: false)
            await pause(0.03)
            try expect(world.jobs.isEmpty, "a deleted preset takes nothing")
        }
    }))

    scenarios.append(("at most six presets", {
        try await withWorld { world in
            let model = world.model
            for name in ["One", "Two", "Three"] { try keep(name, in: model) }
            try expectEqual(model.presets.map(\.name), ["Discord", "Instagram", "Email", "One", "Two", "Three"], "in the order they were kept")
            model.openCustom([Files.report])
            try expectEqual(model.customContent?.keeping, .full, "no room for a seventh")
            model.startNamingPreset()
            try expect(!model.isNamingPreset, "so it can't be named")
            model.cancelCustomCompression()
            try expectEqual(try world.toolRow(.compress).status, "6 presets  ›", "Compressor's status")
            model.deletePreset(model.presets[4].id)
            model.openCustom([Files.report])
            try expectEqual(model.customContent?.keeping, .offered, "room again after one is deleted")
        }
    }))

    scenarios.append(("putting presets in order, and deleting them", {
        try await withWorld { world in
            let model = world.model
            try keep("Client", in: model) { $0.photo.longestSide = .px4096 }
            let kept = try require(model.presets.last?.id, "the preset")
            model.togglePanel()
            model.showPresets()
            var row = try require(world.panel.presets.last, "its row")
            try expectEqual(row, PanelContent.PresetRow(id: kept, name: "Client", hint: "1080p · 4096 px", isKept: true, canMoveUp: true), "its row")
            try expect(world.panel.presets.prefix(3).allSatisfy { !$0.isKept }, "the others can't be deleted")
            model.movePreset(kept, by: 1)
            try expectEqual(model.presets.last?.id, kept, "the last can't go further down")
            for _ in 0..<3 { model.movePreset(kept, by: -1) }
            try expectEqual(model.presets.map(\.id), [kept, "discord", "instagram", "email"], "up to the top")
            model.movePreset(kept, by: -1)
            try expectEqual(model.presets.first?.id, kept, "and no further")

            // First means Finder's, and a big tile; what was third moves beside Custom….
            model.compressFromFinder([Files.recording])
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].compression?.presetID, kept, "Finder uses the first")
            try await world.finish()
            try await world.drag([Files.report])
            try expectEqual(try world.zone().tiles.map(\.presetID), [kept, "discord", "instagram"], "the big tiles")
            try expectEqual(try world.zone().smallTiles.map(\.presetID), ["email"], "the small one")
            model.endDrag()

            // Deleting asks first; Esc and Cancel keep it; a shipped one can't be deleted at all.
            model.togglePanel()
            model.showPresets()
            model.askToDeletePreset("discord")
            model.deletePreset("discord")
            try expectEqual(model.presets.count, 4, "a shipped preset stays")
            model.askToDeletePreset(kept)
            row = try require(world.panel.presets.first, "its row")
            try expect(row.isAsking, "the row asks")
            model.escape()
            try expect(model.isPanelOpen && world.panel.presets.first?.isAsking == false, "Esc takes the question back")
            model.askToDeletePreset(kept)
            model.keepAskedPreset()
            try expect(world.panel.presets.first?.isAsking == false, "so does Cancel")
            model.askToDeletePreset(kept)
            model.showMainPanel()
            model.showPresets()
            try expect(world.panel.presets.first?.isAsking == false, "and leaving the level")
            model.movePreset("email", by: -1)

            // Everything survives a relaunch.
            let next = world.relaunch()
            try expectEqual(next.model.presets, model.presets, "the same presets in the same order")
            model.deletePreset(kept)
            try expectEqual(model.presets.map(\.id), ["discord", "email", "instagram"], "deleted")
            try expectEqual(world.relaunch().model.presets.map(\.id), ["discord", "email", "instagram"], "for good")
        }
        // What's saved is the order and the user's own: a shipped preset is always this version's.
        let settings = MemorySettings()
        let store = SettingsStore(defaults: settings, historyURL: Files.root.appending(path: "none.json"))
        try expectEqual(store.presets, CompressPreset.shipped, "a first launch has the shipped ones")
        let discord = CompressPreset.shipped[0]
        let older = CompressPreset(id: discord.id, name: "Old name", videoHint: "", photoHint: "", settings: discord.settings)
        store.presets = [CompressPreset.shipped[2], older]
        try expectEqual(store.presets.map(\.name), ["Email", "Discord", "Instagram"], "saved names of shipped ones don't count, and a missing one is added")
        settings.set(Data("nonsense".utf8), forKey: "presets")
        try expectEqual(store.presets, CompressPreset.shipped, "settings that can't be read are as none")
    }))

    scenarios.append(("where the fourth, fifth and sixth tiles are", {
        // A fourth changes nothing about the zone's size; a fifth and a sixth share one more row.
        try expectEqual([0, 1, 2, 3].map { ZoneLayout.height(of: .shelf, smallTiles: $0) }, [199.5, 199.5, 235.5, 235.5], "with the shelf")
        try expectEqual([0, 1, 2, 3].map { ZoneLayout.height(of: .compressOnly, smallTiles: $0) }, [155, 155, 191, 191], "Compressor alone")
        try expectEqual(ZoneLayout.height(of: .sendOnly, smallTiles: 0), 88, "the send area alone")
        try await withWorld { world in
            let model = world.model
            for name in ["One", "Two", "Three"] { try keep(name, in: model) }
            let ids = model.presets.suffix(3).map(\.id)
            @MainActor func frames() async throws -> [String: CGRect] {
                try await world.drag([Files.report])
                let zone = try world.zone()
                let frames = Dictionary(uniqueKeysWithValues: ZoneLayout.frames(for: zone).map { (name(of: $0.target), $0.frame) })
                // The middle of each is that target, and all of them are inside the surface.
                for (target, frame) in frames {
                    try expectEqual(ZoneLayout.target(at: CGPoint(x: frame.midX, y: frame.midY), in: zone).map(name(of:)), target, "the middle of \(target)")
                    try expect(frame.maxX <= 294 && frame.maxY <= ZoneLayout.height(of: zone) - 6, "\(target) is inside")
                }
                try expectEqual(Set(frames.keys), Set(model.targets(for: [Files.report], adding: false).map(name(of:))), "a frame for every target")
                return frames
            }
            var all = try await frames()
            try expectEqual(all.count, 15, "six tiles in two parts each, the send area, Custom… and a format")
            try expectEqual(all["cz:\(ids[0])"], CGRect(x: 6, y: 163.5, width: 109, height: 30), "the fourth")
            try expectEqual(all["czs:\(ids[0])"], CGRect(x: 115, y: 163.5, width: 32, height: 30), "its arrow")
            try expectEqual(all["cz:\(ids[1])"], CGRect(x: 153, y: 163.5, width: 109, height: 30), "the fifth")
            try expectEqual(all["cz:\(ids[2])"], CGRect(x: 6, y: 199.5, width: 109, height: 30), "the sixth")
            try expectEqual(all["custom"], CGRect(x: 153, y: 199.5, width: 141, height: 30), "Custom… beside it")
            model.deletePreset(ids[2])
            all = try await frames()
            try expectEqual(all["custom"], CGRect(x: 6, y: 199.5, width: 288, height: 30), "Custom… alone under five")
            model.deletePreset(ids[1])
            all = try await frames()
            try expectEqual(all["custom"], CGRect(x: 153, y: 163.5, width: 141, height: 30), "Custom… beside the fourth")
            // quickUschovna off: no arrows, and the tile has the whole half.
            model.endDrag()
            model.setTool(.send, on: false)
            all = try await frames()
            try expectEqual(all["cz:\(ids[0])"], CGRect(x: 6, y: 119, width: 141, height: 30), "the fourth without its arrow")
            try expect(all["czs:\(ids[0])"] == nil, "which isn't there")
        }
    }))

    return scenarios
}
