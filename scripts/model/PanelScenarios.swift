// The panel: its sections, the tools' switches and what switching one off takes away, the sender
// edited in place, the presets level, and quitting (spec sheet § The panel).

import Foundation

/// A link and two compressions, as Recent would hold them.
private func sampleHistory(now: Date = .now) -> [HistoryRecord] {
    let day: TimeInterval = 86_400
    return [
        HistoryRecord(id: UUID(), label: "report (Discord).mp4", bytes: 9_600_000, date: now.addingTimeInterval(-60),
                      content: .files(urls: [Files.report], folder: nil, presetID: "discord")),
        HistoryRecord(id: UUID(), label: "mix-master-v3.wav", bytes: 212_000_000, date: now.addingTimeInterval(-day),
                      content: .link(url: URL(string: "https://www.uschovna.cz/zasilka/AAAA/")!, expires: now.addingTimeInterval(13 * day))),
        HistoryRecord(id: UUID(), label: "teaser (Email).mp4", bytes: 23_400_000, date: now.addingTimeInterval(-3 * day),
                      content: .files(urls: [Files.teaser], folder: nil, presetID: "email")),
    ]
}

func panelScenarios() -> [Scenario] {
    var scenarios: [Scenario] = []

    scenarios.append(("the panel at rest", {
        try await withWorld { world in
            let model = world.model
            try expect(!model.isPanelOpen, "the panel starts closed")
            model.togglePanel()
            try expect(model.isPanelOpen, "a click on the icon opens it")
            let panel = world.panel
            try expectEqual(panel.level, .main, "it opens on its main level")
            try expect(panel.ready == nil && panel.activity.isEmpty, "nothing collected, nothing running")
            try expectEqual(panel.recent, PanelContent.Recent(rows: [], emptyText: "Links and files you make stay here for 14 days."), "Recent, empty")
            try expectEqual(panel.tools.map(\.tool), [.send, .compress, .windows], "the three tools, in order")
            // quickUschovna: no status, its sender on a second line.
            let send = try world.toolRow(.send)
            try expect(send.isOn && !send.isBusy, "quickUschovna is on and free")
            try expectEqual(send.status, "", "quickUschovna has no status word")
            try expectEqual(send.sender, PanelContent.ToolRow.Sender(email: "name@example.com", isPlaceholder: false, isEditing: false, error: nil), "its sender")
            try expect(send.note == nil, "and nothing that needs doing")
            // Compressor: its status is the way to the presets.
            let compress = try world.toolRow(.compress)
            try expectEqual(compress.status, "3 presets  ›", "Compressor's status")
            try expectEqual(compress.statusStyle, .secondary, "its colour")
            try expect(compress.statusOpensPresets, "it opens the presets")
            // BetterTab, granted.
            let windows = try world.toolRow(.windows)
            try expectEqual(windows.status, "⌘§ is on", "BetterTab's status")
            try expectEqual(windows.statusStyle, .secondary, "its colour")
            try expect(windows.note == nil && !windows.isBusy, "nothing that needs doing")
            try expect(panel.launchAtLogin, "Launch at Login is on")
            try expect(panel.quitConfirmation == nil, "Quit Essentials is just a row")

            // One level down, and back.
            model.showPresets()
            try expectEqual(world.panel.level, .presets, "the presets level")
            try expectEqual(world.panel.presets, [
                PanelContent.PresetRow(id: "discord", name: "Discord", hint: "Up to 20 MB", canMoveDown: true),
                PanelContent.PresetRow(id: "instagram", name: "Instagram", hint: "1080p · 1080 px wide", canMoveUp: true, canMoveDown: true),
                PanelContent.PresetRow(id: "email", name: "Email", hint: "Up to 15 MB", canMoveUp: true),
            ], "the presets")
            model.showMainPanel()
            try expectEqual(world.panel.level, .main, "back on the main level")
            // Esc from the presets closes the panel, and it reopens on the main level.
            model.showPresets()
            model.escape()
            try expect(!model.isPanelOpen, "Esc closes the panel")
            model.togglePanel()
            try expectEqual(world.panel.level, .main, "it reopens on the main level")
            model.clickedOutside()
            try expect(!model.isPanelOpen, "a click elsewhere closes it")
            model.togglePanel()
            model.togglePanel()
            try expect(!model.isPanelOpen, "a second click on the icon closes it")

            // The footer.
            model.togglePanel()
            model.toggleLaunchAtLogin()
            try expect(!world.panel.launchAtLogin, "Launch at Login switches off")
            model.toggleLaunchAtLogin()
            try expect(world.panel.launchAtLogin, "and on again")
            // A Debug build has no updater: the row closes the panel and beeps.
            model.checkForUpdates()
            try expect(!model.isPanelOpen, "Check for Updates… closes the panel")
            try expectEqual(world.environment.beepCount, 1, "and without an updater, beeps")
            var asked = 0
            model.onCheckForUpdates = { asked += 1 }
            model.checkForUpdates()
            try expectEqual(asked, 1, "with one, it asks the updater")
            try expectEqual(world.environment.beepCount, 1, "and doesn't beep")
        }
    }))

    scenarios.append(("the sender, edited in place", {
        try await withWorld { world in
            let model = world.model
            model.togglePanel()
            model.startEditingEmail()
            try expectEqual(model.emailDraft, "name@example.com", "the field starts with the address")
            try expectEqual(try world.toolRow(.send).sender?.isEditing, true, "the address has turned into a field")
            // Return with a bad address says so, under the field, until the next keystroke.
            model.emailDraft = "not an address"
            model.commitPanelEmail()
            try expectEqual(try world.toolRow(.send).sender?.error, "That doesn’t look like an email address.", "the error")
            try expect(model.isEditingEmail, "the field stays open")
            model.emailDraft = "jana@example.com"
            try expectEqual(try world.toolRow(.send).sender?.error, nil, "typing clears the error")
            model.commitPanelEmail()
            try expectEqual(try world.toolRow(.send).sender, PanelContent.ToolRow.Sender(email: "jana@example.com", isPlaceholder: false, isEditing: false, error: nil), "the saved address")
            try expectEqual(world.store.senderEmail, "jana@example.com", "it's saved")
            // Leaving the field saves a valid address, and drops an invalid one.
            model.startEditingEmail()
            model.emailDraft = "novak@example.com"
            model.endEditingEmail()
            try expectEqual(model.senderEmail, "novak@example.com", "leaving the field saves")
            model.startEditingEmail()
            model.emailDraft = "nonsense"
            model.endEditingEmail()
            try expectEqual(model.senderEmail, "novak@example.com", "leaving it with nonsense keeps the old address")
            try expect(!model.isEditingEmail && model.emailError == nil, "and closes the field without an error")
            // Esc closes the field first, then the panel.
            model.startEditingEmail()
            model.escape()
            try expect(!model.isEditingEmail && model.isPanelOpen, "Esc closes the field, not the panel")
            model.escape()
            try expect(!model.isPanelOpen, "Esc again closes the panel")
        }
        // Before any address: "Add your email", in accent.
        try await withWorld(World(email: nil)) { world in
            try expectEqual(try world.toolRow(.send).sender, PanelContent.ToolRow.Sender(email: "Add your email", isPlaceholder: true, isEditing: false, error: nil), "no address yet")
            world.model.togglePanel()
            world.model.startEditingEmail()
            try expectEqual(world.model.emailDraft, "", "the field starts empty")
            world.model.emailDraft = "name@example.com"
            world.model.commitPanelEmail()
            try expectEqual(try world.toolRow(.send).sender?.isPlaceholder, false, "the address is in")
        }
    }))

    scenarios.append(("switching tools", {
        try await withWorld(World(history: sampleHistory())) { world in
            let model = world.model
            try expectEqual(world.recent.map(\.name.full), ["report (Discord).mp4", "mix-master-v3.wav", "teaser (Email).mp4"], "Recent, newest first")
            try expectEqual(world.recent.map(\.meta), ["9.6 MB · Discord · today", "212 MB · 13 days left", "23.4 MB · Email · \(Format.day(.now.addingTimeInterval(-3 * 86_400)))"], "Recent's lines")
            try expect(world.engine.isRunning, "BetterTab's engine runs while its tool is on")

            // Compressor off: its rows leave Recent, its targets leave the zone, its action leaves Finder.
            model.setTool(.compress, on: false)
            try expectEqual(try world.toolRow(.compress).status, "Off", "Compressor's status when off")
            try expectEqual(try world.toolRow(.compress).statusStyle, .tertiary, "its colour")
            try expect(!(try world.toolRow(.compress).statusOpensPresets), "no way to the presets")
            try expectEqual(world.recent.map(\.name.full), ["mix-master-v3.wav"], "only links are left in Recent")
            try expectEqual(world.panel.recent?.emptyText, "Links you send stay here for 14 days.", "what Recent would say when empty")
            try expectEqual(model.targets(for: [Files.report], adding: false).map(name(of:)), ["send"], "the zone for a video")
            model.compressFromFinder([Files.report])
            await pause(0.03)
            try expect(world.jobs.isEmpty, "Finder's Compress does nothing while the Compressor is off")

            // quickUschovna off as well: Recent goes altogether, and so does the zone.
            model.setTool(.send, on: false)
            try expectEqual(try world.toolRow(.send).status, "Off", "quickUschovna's status when off")
            try expect(try world.toolRow(.send).sender == nil, "no sender line when off")
            try expect(world.panel.recent == nil, "no Recent with both off")
            try expect(world.panel.ready == nil && world.panel.activity.isEmpty, "only Tools and the footer are left")
            try expect(!model.acceptsDrop(of: [Files.report], adding: false), "the icon takes no drops")
            model.sendFromFinder([Files.report])
            await pause(0.03)
            try expect(world.jobs.isEmpty, "Finder's Send does nothing while quickUschovna is off")

            // Compressor back: its rows return. They were hidden, not deleted.
            model.setTool(.compress, on: true)
            try expectEqual(world.recent.map(\.name.full), ["report (Discord).mp4", "teaser (Email).mp4"], "the files are back")
            try expectEqual(world.panel.recent?.emptyText, "Files you compress stay here for 14 days.", "what Recent would say when empty")
            try expectEqual(try world.toolRow(.compress).status, "3 presets  ›", "Compressor's status when on")
            model.setTool(.send, on: true)
            try expectEqual(world.recent.count, 3, "and the link too")

            // BetterTab off: its engine stops.
            model.setTool(.windows, on: false)
            try expect(!world.engine.isRunning, "the engine stops with its tool")
            try expectEqual(try world.toolRow(.windows).status, "Off", "BetterTab's status when off")
            try expectEqual(try world.toolRow(.windows).statusStyle, .tertiary, "its colour")
            model.setTool(.windows, on: true)
            try expect(world.engine.isRunning, "and starts with it")

            // Finder's Quick Actions follow quickUschovna and the Compressor, and only them.
            try expectEqual(world.environment.finderActions.map { "\($0.tool.rawValue) \($0.visible)" },
                            ["compress false", "send false", "compress true", "send true"], "the Quick Actions switched")

            // The switches are remembered.
            model.setTool(.compress, on: false)
            model.setTool(.windows, on: false)
            let next = world.relaunch()
            try expectEqual(next.model.toolsOn, [.send], "the switches after a relaunch")
            try expect(!next.engine.isRunning, "BetterTab's engine stays stopped")
            try expectEqual(next.recent.map(\.name.full), ["mix-master-v3.wav"], "Recent after a relaunch")
        }
    }))

    scenarios.append(("a tool that's working can't be switched off", {
        try await withWorld { world in
            let model = world.model
            world.uploadTakes(0.3, for: 2_400_000_000)
            model.send([Files.report])
            try await until("the upload runs") { world.jobs.first?.phase == .uploading }
            try expect(try world.toolRow(.send).isBusy, "quickUschovna's switch is dimmed")
            try expect(!(try world.toolRow(.compress).isBusy), "the Compressor's isn't")
            model.setTool(.send, on: false)
            try expect(model.isOn(.send), "it doesn't turn")
            model.setTool(.compress, on: false)
            try expect(!model.isOn(.compress), "the Compressor's does")
            model.setTool(.compress, on: true)
            model.cancelJob(world.jobs[0].id)
            try expect(!(try world.toolRow(.send).isBusy), "cancelled, the switch is free")
            model.setTool(.send, on: false)
            try expect(!model.isOn(.send), "and turns")
            model.setTool(.send, on: true)

            world.compressionTakes(0.3, for: 2_400_000_000)
            model.compress([Files.report], presetID: "discord", thenSend: false)
            try await until("the compression runs") { world.jobs.first?.phase == .compressing }
            try expect(try world.toolRow(.compress).isBusy, "the Compressor's switch is dimmed")
            try expect(!(try world.toolRow(.send).isBusy), "quickUschovna's isn't")
            model.setTool(.compress, on: false)
            try expect(model.isOn(.compress), "it doesn't turn")
            try await world.finish()
            model.setTool(.compress, on: false)
            try expect(!model.isOn(.compress), "finished, it turns")
            model.setTool(.compress, on: true)

            // A chain is both tools' work from the start, a waiting job counts, and BetterTab is never busy.
            model.compress([Files.report], presetID: "discord", thenSend: true)
            try await until("the chain runs") { world.jobs.first?.phase == .compressing }
            try expect(try world.toolRow(.compress).isBusy && world.toolRow(.send).isBusy, "a chain dims both switches")
            model.setTool(.send, on: false)
            try expect(model.isOn(.send), "quickUschovna can't be switched off under a chain")
            try expect(!(try world.toolRow(.windows).isBusy), "BetterTab is never busy")
            model.setTool(.windows, on: false)
            try expect(!model.isOn(.windows), "BetterTab switches off whatever else is running")
            model.cancelJob(world.jobs[0].id)
        }
    }))

    scenarios.append(("only one tool on", {
        // quickUschovna alone: its panel as today, plus Tools. The zone is today's.
        try await withWorld(World(off: [.compress, .windows], history: sampleHistory())) { world in
            let model = world.model
            try expect(world.recent.allSatisfy(\.isLink), "Recent has links only")
            try expect(!world.engine.isRunning, "BetterTab's engine isn't started")
            try await world.drag([Files.report])
            try expectEqual(try world.zone().shape, .sendOnly, "the zone")
            try expectEqual(try world.zone().title, "Drop here to send", "what it says")
            world.uploadTakes(0.2, for: 2_400_000_000)
            model.drop([Files.report], on: nil, adding: false)
            try await until("the upload runs") { world.jobs.first?.phase == .uploading }
            try expectEqual(world.activity.map(\.mark), [.send], "Activity")
            try await world.finish()
        }
        // Compressor alone: Activity, Recent with files, Tools. The zone has no send area.
        try await withWorld(World(off: [.send, .windows], history: sampleHistory())) { world in
            let model = world.model
            try expect(world.recent.allSatisfy { !$0.isLink }, "Recent has files only")
            try expect(world.panel.ready == nil, "no Ready to send")
            try await world.drag([Files.report])
            try expectEqual(try world.zone().shape, .compressOnly, "the zone")
            try expectEqual(try world.zone().title, "Drop on a preset to compress", "what it says")
            // A drop on the icon goes to the first target: the first preset.
            world.compressionTakes(0.2, for: 2_400_000_000)
            model.dragOverIcon(true)
            model.drop([Files.report], on: nil, adding: false)
            try await until("the compression runs") { world.jobs.first?.phase == .compressing }
            try expectEqual(world.jobs[0].compression?.presetID, "discord", "the first preset")
            try expectEqual(world.activity.map(\.mark), [.compress], "Activity")
            try await world.finish()
            // A folder opens no zone and isn't taken.
            world.model.beginDrag([Files.rawFootage], adding: false)
            world.model.openDropZone()
            try expect(!world.model.isDropZoneOpen, "no zone for a folder")
            world.model.drop([Files.rawFootage], on: nil, adding: false)
            await pause(0.03)
            try expect(world.jobs.isEmpty, "and a drop of one does nothing")
        }
        // BetterTab alone: Tools and the footer only, no zone at all, and the icon takes no drops.
        try await withWorld(World(off: [.send, .compress], history: sampleHistory())) { world in
            let panel = world.panel
            try expect(panel.recent == nil && panel.activity.isEmpty && panel.ready == nil, "Tools and the footer only")
            try expectEqual(panel.tools.map(\.isOn), [false, false, true], "the switches")
            try expect(world.engine.isRunning, "BetterTab's engine runs")
            world.model.beginDrag([Files.report], adding: false)
            world.model.openDropZone()
            try expect(!world.model.isDropZoneOpen, "no zone")
            world.model.drop([Files.report], on: nil, adding: false)
            await pause(0.03)
            try expect(world.jobs.isEmpty, "a drop does nothing")
            try expectEqual(world.model.iconGlyph, .idle, "the icon stays idle")
        }
    }))

    scenarios.append(("quitting while something runs", {
        // Nothing running: Quit Essentials quits.
        try await withWorld { world in
            world.model.togglePanel()
            world.model.quitClicked()
            try expectEqual(world.environment.quitCount, 1, "it quits at once")
            try expect(world.panel.quitConfirmation == nil, "without asking")
            try expect(!world.model.isPanelOpen, "and the panel closes")
        }
        try await withWorld { world in
            let model = world.model
            // One upload: it asks first, in place.
            world.uploadTakes(0.6, for: 2_400_000_000)
            model.send([Files.report])
            try await until("the upload runs") { world.jobs.first?.phase == .uploading }
            model.togglePanel()
            model.quitClicked()
            try expectEqual(world.environment.quitCount, 0, "it doesn't quit")
            try expectEqual(world.panel.quitConfirmation, "report.mov hasn’t finished uploading.", "what it asks, for an upload")
            model.cancelQuit()
            try expect(world.panel.quitConfirmation == nil, "Cancel puts the row back")
            // With a compression too: both are counted.
            world.compressionTakes(0.6, for: 480_000_000)
            model.compress([Files.recording], presetID: "discord", thenSend: false)
            try await until("both run") { world.jobs.count == 2 }
            model.togglePanel()
            model.quitClicked()
            try expectEqual(world.panel.quitConfirmation, "2 jobs haven’t finished.", "what it asks, for two jobs")
            // Closing the panel takes the question away.
            model.togglePanel()
            model.togglePanel()
            try expect(world.panel.quitConfirmation == nil, "the question doesn't survive closing the panel")
            // Quit: every job is cancelled, then it quits. Nothing new starts after that.
            model.quitClicked()
            model.quitNow()
            try expect(world.jobs.isEmpty, "the jobs are cancelled")
            try expectEqual(world.environment.quitCount, 1, "and it quits")
            try expect(world.environment.copiedLinks.isEmpty && world.environment.copiedFiles.isEmpty, "nothing half-made went anywhere")
            model.send([Files.invoice])
            model.compress([Files.teaser], presetID: "discord", thenSend: false)
            await pause(0.05)
            try expect(world.jobs.isEmpty && model.arriving.isEmpty, "a drop on an app that's quitting starts nothing")
            let leftBehind = (try? FileManager.default.subpathsOfDirectory(atPath: world.compress.outputRoot.path)) ?? []
            try expect(leftBehind.isEmpty, "the cancelled compression left nothing behind: \(leftBehind)")
        }
        // One compression: "hasn’t finished compressing." And the question goes when the job does.
        try await withWorld { world in
            let model = world.model
            world.compressionTakes(0.15, for: 480_000_000)
            model.compress([Files.recording], presetID: "discord", thenSend: false)
            try await until("the compression runs") { world.jobs.first?.phase == .compressing }
            model.togglePanel()
            model.quitClicked()
            try expectEqual(world.panel.quitConfirmation, "Screen Recording 2026-10-03 at 14.12.mov hasn’t finished compressing.", "what it asks, for a compression")
            try await world.finish()
            try expect(world.panel.quitConfirmation == nil, "the question goes once nothing runs")
        }
        // Quitting, however it comes about, cancels what's running and waits for it to clear up,
        // but not for ever.
        try await withWorld { world in
            world.compressionTakes(1, for: 480_000_000)
            world.model.compress([Files.recording], presetID: "discord", thenSend: false)
            world.model.compress([Files.teaser], presetID: "discord", thenSend: false)
            try await until("one compresses and one waits") { world.jobs.count == 2 && world.jobs[0].phase == .compressing }
            await world.model.finishCancelledWork()
            try expect(world.jobs.isEmpty && world.model.unwinding.isEmpty, "everything is cancelled and has cleared up")
            try expectEqual(world.compress.sessionCount, 1, "the waiting compression was never started")
            let leftBehind = (try? FileManager.default.subpathsOfDirectory(atPath: world.compress.outputRoot.path)) ?? []
            try expect(leftBehind.isEmpty, "nothing is left behind: \(leftBehind)")
        }
        let stubborn = OddCompressService(.ignoresCancellation(seconds: 1.5))
        try await withWorld(World(compressor: stubborn)) { world in
            world.model.compress([Files.recording], presetID: "discord", thenSend: false)
            try await until("the compression has started") { stubborn.sessionCount == 1 }
            let asked = ContinuousClock.now
            await world.model.finishCancelledWork(atMost: .milliseconds(150))
            let waited = ContinuousClock.now - asked
            try expect(waited >= .milliseconds(140) && waited < .milliseconds(900), "a compression that won't stop holds the quit for the limit, no longer: \(waited)")
        }
        // A chain reads by its stage, and keeps the original's name.
        var chain = Job.compress(items: [Files.report], label: "report.mov", bytes: 100,
                                 compression: Job.Compression(presetID: "email", label: "Email", settings: CompressSettings(), date: .now), thenSend: true)
        try expectEqual(PanelPresentation.quitDetail(for: [chain]), "report.mov hasn’t finished compressing.", "a chain, compressing")
        chain.stage = .upload
        try expectEqual(PanelPresentation.quitDetail(for: [chain]), "report.mov hasn’t finished uploading.", "a chain, uploading")
        try expectEqual(PanelPresentation.quitDetail(for: [chain, chain, chain]), "3 jobs haven’t finished.", "three jobs")
    }))

    scenarios.append(("what each row of Activity says", {
        let speeds = SpeedGuess()
        @MainActor func row(_ job: Job, running: Bool = true) -> PanelContent.ActivityRow {
            PanelPresentation.activityRow(for: job, isRunning: running, speeds: speeds)
        }
        // An upload, phase by phase.
        var upload = Job.send(items: [Files.report], label: "report.mov", bytes: 2_400_000_000, uploadOrder: 1)
        try expectEqual(row(upload, running: false).status, "Waiting · 2.4 GB", "an upload that waits")
        try expectEqual(row(upload, running: false).fraction, nil, "a waiting row has no bar")
        try expectEqual(row(upload).status, "Connecting to Úschovna…", "about to connect")
        upload.phase = .connecting
        try expectEqual(row(upload).status, "Connecting to Úschovna…", "connecting")
        upload.sent = 1_400_000_000
        try expectEqual(row(upload).status, "Resuming at 1.4 GB…", "picking up again")
        upload.phase = .uploading
        upload.sent = 1_100_000_000
        try expectEqual(row(upload).status, "1.1 GB of 2.4 GB", "uploading, before there's a speed")
        upload.bytesPerSecond = 325_000_000
        try expectEqual(row(upload).status, "1.1 GB of 2.4 GB · a few sec left", "uploading")
        upload.bytesPerSecond = 52_000_000
        try expectEqual(row(upload).status, "1.1 GB of 2.4 GB · 25 sec left", "uploading, slower")
        upload.bytesPerSecond = 7_200_000
        try expectEqual(row(upload).status, "1.1 GB of 2.4 GB · 3 min left", "uploading, much slower")
        upload.bytesPerSecond = 300_000
        try expectEqual(row(upload).status, "1.1 GB of 2.4 GB · 1 hr 12 min left", "uploading on a bad day")
        try expect(abs((row(upload).fraction ?? 0) - 1.1 / 2.4) < 0.0001, "the bar")
        upload.phase = .reconnecting
        upload.sent = 1_400_000_000
        try expectEqual(row(upload).status, "Reconnecting… 1.4 GB of 2.4 GB sent", "reconnecting")
        try expect(row(upload).isMuted, "its bar is grey")
        upload.phase = .failed
        try expectEqual(row(upload).status, "Úschovna isn’t answering", "failed")
        try expect(row(upload).isFailed && row(upload).isMuted, "red, with a grey bar")

        // A compression.
        let discord = Job.Compression(presetID: "discord", label: "Discord", settings: CompressSettings(), date: .now)
        var compress = Job.compress(items: [Files.report], label: "report.mov", bytes: 2_400_000_000, compression: discord, thenSend: false)
        try expectEqual(row(compress, running: false).status, "Waiting · Discord", "a compression that waits")
        try expectEqual(row(compress).status, "Reading “report.mov”…", "about to read")
        compress.phase = .reading
        compress.readingName = "IMG_2044.heic"
        try expectEqual(row(compress).status, "Reading “IMG_2044.heic”…", "reading the file the compressor names")
        compress.phase = .compressing
        compress.compressFraction = 0.5
        try expectEqual(row(compress).status, "Compressing for Discord", "compressing, before there's a speed")
        compress.compressRate = 0.02
        try expectEqual(row(compress).status, "Compressing for Discord · 25 sec left", "compressing")
        try expectEqual(row(compress).fraction, 0.5, "the bar")
        try expectEqual(row(compress).mark, .compress, "the mark")
        // Custom names no preset.
        let custom = Job.Compression(presetID: CompressPreset.customID, label: CompressPreset.customName, settings: CompressSettings(), date: .now)
        var customJob = Job.compress(items: [Files.report], label: "report.mov", bytes: 2_400_000_000, compression: custom, thenSend: false)
        try expectEqual(row(customJob, running: false).status, "Waiting · Custom", "a Custom compression that waits")
        customJob.phase = .compressing
        customJob.compressFraction = 0.5
        customJob.compressRate = 0.02
        try expectEqual(row(customJob).status, "Compressing · 25 sec left", "a Custom compression")
        // A chain: the time left covers the upload still to come.
        var chain = Job.compress(items: [Files.report], label: "report.mov", bytes: 2_400_000_000, compression: discord, thenSend: true)
        chain.estimatedOutputBytes = 25_000_000
        try expectEqual(row(chain, running: false).status, "Waiting · Discord, then send", "a chain that waits")
        chain.phase = .compressing
        chain.compressFraction = 0.5
        chain.compressRate = 0.02
        try expectEqual(row(chain).status, "Compressing, then sending · 35 sec left", "a chain, compressing: 25 s and a 10 s upload")
        chain.stage = .upload
        chain.phase = .queued
        chain.outputLabel = "report (Discord).mp4"
        chain.uploadBytes = 9_600_000
        try expectEqual(row(chain, running: false).status, "Waiting · 9.6 MB", "a chain that waits to upload")
        try expectEqual(row(chain).name, SplitName(head: "report (Discord).mp4"), "a chain's row is named for its result while that uploads")
        try expectEqual(row(chain).mark, .send, "and marked as quickUschovna's")
        chain.phase = .uploading
        chain.sent = 4_800_000
        chain.bytesPerSecond = 100_000
        try expectEqual(row(chain).status, "4.8 MB of 9.6 MB · 50 sec left", "a chain, uploading")

        // Running rows first, then the waiting ones.
        upload.phase = .uploading
        let third = Job.send(items: [Files.invoice], label: "invoice-september.pdf", bytes: 212_000, uploadOrder: 2)
        let rows = PanelPresentation.activity(jobs: [third, compress, upload], runningUpload: upload.id, runningCompress: compress.id, speeds: speeds)
        try expectEqual(rows.map(\.name.full), ["report.mov", "report.mov", "invoice-september.pdf"], "the order")
        try expectEqual(rows.map { $0.fraction != nil }, [true, true, false], "bars")
    }))

    return scenarios
}
