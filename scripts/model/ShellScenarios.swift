// Around the tools: the first launch and the old apps, BetterTab's grant, Recent between launches,
// quickUschovna's settings coming over, what Finder hands over, and the formats.

import AppKit
import Foundation

func shellScenarios() -> [Scenario] {
    var scenarios: [Scenario] = []

    scenarios.append(("first launch with the old apps running", {
        try expectEqual(BubblePresentation.oldApps(running: [.send, .windows]), .oldApps(
            title: "quickUschovna and BetterTab are still running",
            body: "Both are built into Essentials now. Left running, they’d handle the same drops and ⌘§ a second time.",
            note: "Quitting also stops them opening at login.", quitLabel: "Quit Both"), "both running")
        try expectEqual(BubblePresentation.oldApps(running: [.send]), .oldApps(
            title: "quickUschovna is still running",
            body: "quickUschovna is built into Essentials now. Left running, it would handle the same drops a second time.",
            note: "Quitting also stops it opening at login.", quitLabel: "Quit It"), "quickUschovna running")
        try expectEqual(BubblePresentation.oldApps(running: [.windows]), .oldApps(
            title: "BetterTab is still running",
            body: "BetterTab is built into Essentials now. Left running, it would handle ⌘§ a second time.",
            note: "Quitting also stops it opening at login.", quitLabel: "Quit It"), "BetterTab running")
        try expectEqual(BubblePresentation.oldApps(running: []), nil, "neither running")

        // Quit Both.
        try await withWorld(World(trusted: false, oldApps: [.send, .windows])) { world in
            let model = world.model
            try expectEqual(model.bubbleContent, BubblePresentation.oldApps(running: [.send, .windows]), "the bubble at launch")
            try expect(model.isBubbleVisible, "it's out")
            // Both tools are paused, and say so: they leave the drops and ⌘§ to the old apps.
            let send = try world.toolRow(.send)
            try expectEqual(send.status, "Paused", "quickUschovna's status")
            try expectEqual(send.statusStyle, .warning, "its colour")
            try expectEqual(send.note, PanelContent.ToolRow.Note(text: "The old quickUschovna app is still running.", actionLabel: "Quit It"), "its second line")
            try expect(send.sender == nil && send.isOn, "on, but without its sender line")
            let windows = try world.toolRow(.windows)
            try expectEqual(windows.status, "Paused", "BetterTab's status")
            try expectEqual(windows.note, PanelContent.ToolRow.Note(text: "The old BetterTab app is still running.", actionLabel: "Quit It"), "its second line")
            try expect(!model.sendOn && !model.windowsActive, "both are paused")
            try expect(!world.engine.isRunning, "BetterTab's engine isn't started")
            try expectEqual(world.engine.promptCount, 0, "macOS isn't asked about Accessibility yet")
            try expectEqual(model.iconGlyph, .idle, "and the icon has no badge yet")
            // A click elsewhere doesn't answer it. The panel covers it; it's back afterwards.
            model.clickedOutside()
            try expect(model.isBubbleVisible, "a click elsewhere leaves the question")
            model.togglePanel()
            try expect(!model.isBubbleVisible, "the panel covers it")
            model.togglePanel()
            try expect(model.isBubbleVisible, "and it's back")
            // Another bubble covers it for its time, and then it's back too.
            model.compress([Files.teaser], presetID: "discord", thenSend: false)
            try await until("the compression is announced") { if case .fileCopied = model.bubbleContent { true } else { false } }
            try await until("the question is back") { if case .oldApps = model.bubbleContent { true } else { false } }

            model.quitOldApps()
            try expect(model.bubbleContent == nil, "the bubble goes once answered")
            try expectEqual(Set(world.oldApps.quitRequests), [.send, .windows], "both old apps are asked to quit")
            try expectEqual(world.environment.loginItemsOpenedCount, 1, "Login Items opens, to take them off the list")
            try expect(world.store.hasAnsweredOldApps, "the answer is remembered")
            // They quit; the tools take over; then macOS's Accessibility prompt, once.
            try await until("the old apps have quit") { world.oldApps.running.isEmpty && model.pausedTools.isEmpty }
            try expect(model.sendOn && world.engine.isRunning, "the tools take over")
            try await until("macOS asks about Accessibility") { world.engine.promptCount == 1 }
            try expectEqual(try world.toolRow(.windows).status, "Needs Accessibility", "BetterTab's status")
            try expectEqual(model.iconGlyph, .error, "the icon's badge, since it's still missing")
            await pause(World.timings.accessibilityAfterQuit * 2)
            try expectEqual(world.engine.promptCount, 1, "the prompt is shown once")
        }

        // Not Now.
        try await withWorld(World(trusted: false, oldApps: [.send, .windows])) { world in
            let model = world.model
            model.keepOldApps()
            try expect(model.bubbleContent == nil, "the bubble goes")
            try expect(world.oldApps.quitRequests.isEmpty && world.environment.loginItemsOpenedCount == 0, "nothing is quit")
            try expectEqual(world.oldApps.running, [.send, .windows], "the old apps stay")
            await pause(World.timings.accessibilityAfterNotNow * 3)
            try expectEqual(world.engine.promptCount, 0, "no Accessibility prompt while BetterTab is paused")
            try expectEqual(try world.toolRow(.send).status, "Paused", "quickUschovna stays paused")
            // Paused, the zone is the Compressor's alone, and Finder's Send does nothing.
            try expectEqual(model.targets(for: [Files.report], adding: false).map(name(of:)), compressTargets + ["to:mp4"], "the zone while paused")
            model.sendFromFinder([Files.report])
            await pause(0.03)
            try expect(world.jobs.isEmpty, "Finder's Send is left to the old app")
            // Quit It, on a row, quits that one app.
            model.toolNoteAction(.send)
            try expectEqual(world.oldApps.quitRequests, [.send], "only quickUschovna is asked")
            try await until("quickUschovna has quit") { !model.isPaused(.send) }
            try expectEqual(try world.toolRow(.send).status, "", "quickUschovna takes over")
            try expect(try world.toolRow(.send).sender != nil, "with its sender line")
            try expectEqual(try world.toolRow(.windows).status, "Paused", "BetterTab is still paused")
            try expectEqual(world.engine.promptCount, 0, "still no prompt")
            model.toolNoteAction(.windows)
            try await until("BetterTab has quit") { !model.isPaused(.windows) }
            try expect(world.engine.isRunning, "BetterTab's engine starts")
            try expectEqual(world.engine.promptCount, 1, "and now macOS asks")

            // The next launch, with an old app running again: no bubble, the row says Paused.
            let next = world.relaunch(oldApps: [.send])
            try expect(next.model.bubbleContent == nil, "the question isn't asked twice")
            try expectEqual(try next.toolRow(.send).status, "Paused", "the row still says it")
            // It starts while Essentials runs: paused. It quits: back.
            let third = world.relaunch()
            try expect(third.model.sendOn, "nothing paused without old apps")
            third.oldApps.setRunning(.send, true)
            try expect(!third.model.sendOn && third.model.bubbleContent == nil, "an old app that starts later pauses its tool, without a bubble")
            third.oldApps.setRunning(.send, false)
            try expect(third.model.sendOn, "and gives it back when it quits")
        }

        // Only one of them, and it quits by itself before the question is answered.
        try await withWorld(World(oldApps: [.windows])) { world in
            try expectEqual(world.model.bubbleContent, BubblePresentation.oldApps(running: [.windows]), "the bubble for BetterTab alone")
            try expect(world.model.sendOn, "quickUschovna isn't paused")
            world.oldApps.setRunning(.windows, false)
            try expect(world.model.bubbleContent == nil, "the question goes with the app")
            try expect(!world.store.hasAnsweredOldApps, "but wasn't answered")
            // So an old app that turns up later is asked about: at login Essentials may be the
            // first of the three to start.
            world.oldApps.setRunning(.send, true)
            try expectEqual(world.model.bubbleContent, BubblePresentation.oldApps(running: [.send]), "the bubble for an old app that starts later")
            try expect(!world.model.sendOn, "which pauses its tool")
            world.model.keepOldApps()
            world.oldApps.setRunning(.windows, true)
            try expect(world.model.bubbleContent == nil, "once answered, nothing more is asked")
        }
        // Neither running: nothing is asked.
        try await withWorld { world in
            try expect(world.model.bubbleContent == nil && !world.model.isAskingAboutOldApps, "no bubble without old apps")
        }
    }))

    scenarios.append(("BetterTab without Accessibility", {
        try await withWorld(World(trusted: false)) { world in
            let model = world.model
            // The first launch ever: macOS's prompt, once, and the icon's ordinary badge.
            try expectEqual(world.engine.promptCount, 1, "macOS's prompt at the first launch")
            try expect(world.store.hasShownAccessibilityPrompt, "it's remembered")
            try expectEqual(model.iconGlyph, .error, "the badge")
            let row = try world.toolRow(.windows)
            try expectEqual(row.status, "Needs Accessibility", "BetterTab's status")
            try expectEqual(row.statusStyle, .warning, "its colour")
            try expectEqual(row.note, PanelContent.ToolRow.Note(text: "⌘§ and the ⌘⇥ counts are off until it’s allowed.", actionLabel: "Open Settings"), "its second line")
            // The panel opening is the look it asks for; the row keeps saying it.
            model.togglePanel()
            try expectEqual(model.iconGlyph, .idle, "the badge goes when the panel opens")
            try expectEqual(try world.toolRow(.windows).status, "Needs Accessibility", "the row still says it")
            model.toolNoteAction(.windows)
            try expectEqual(world.engine.settingsOpenedCount, 1, "Open Settings opens the Accessibility pane")
            try expectEqual(model.lastOpened, "System Settings › Privacy & Security › Accessibility", "what the model says it opened")
            model.togglePanel()
            try expectEqual(model.iconGlyph, .idle, "once per launch: it doesn't come back")
            // Switching BetterTab off and on doesn't bring it back either, and doesn't ask again.
            model.setTool(.windows, on: false)
            model.setTool(.windows, on: true)
            try expectEqual(model.iconGlyph, .idle, "still once per launch")
            try expectEqual(world.engine.promptCount, 1, "the prompt is shown once ever")
            // Granted in System Settings: noticed, and the row says so.
            world.engine.setTrusted(true)
            try expectEqual(try world.toolRow(.windows).status, "⌘§ is on", "BetterTab's status once granted")
            try expect(try world.toolRow(.windows).note == nil, "nothing left to do")

            // The next launch, still missing: no prompt, the badge once.
            let next = world.relaunch(trusted: false)
            try expectEqual(next.engine.promptCount, 0, "macOS's prompt isn't shown again")
            try expectEqual(next.model.iconGlyph, .error, "the badge, once per launch")
            // Granted while the badge is out: it goes.
            next.engine.setTrusted(true)
            try expectEqual(next.model.iconGlyph, .idle, "the badge goes with the grant")
            // And with BetterTab off, nothing is asked or shown at all.
            next.model.setTool(.windows, on: false)
            let off = world.relaunch(trusted: false)
            try expect(!off.engine.isRunning && off.engine.promptCount == 0, "BetterTab off: no engine, no prompt")
            try expectEqual(off.model.iconGlyph, .idle, "and no badge")
            try expectEqual(try off.toolRow(.windows).status, "Off", "the row")
        }
        // Switched on in the panel for the first time, without the grant: the panel closes and
        // macOS asks.
        try await withWorld(World(trusted: false, off: [.windows])) { world in
            let model = world.model
            try expectEqual(world.engine.promptCount, 0, "nothing is asked while BetterTab is off")
            model.togglePanel()
            model.setTool(.windows, on: true)
            try expect(!model.isPanelOpen, "the panel makes way")
            try expectEqual(world.engine.promptCount, 1, "macOS asks")
            try expectEqual(model.iconGlyph, .error, "and the badge follows")
        }
        // One badge for both reasons: a failed upload keeps it after the panel has cleared BetterTab's.
        try await withWorld(World(trusted: false)) { world in
            let model = world.model
            world.upload.isAnswering = false
            model.send([Files.invoice])
            try await until("the upload fails") { world.jobs.first?.phase == .failed }
            try expectEqual(model.iconGlyph, .error, "the badge")
            model.setTool(.windows, on: false)
            try expectEqual(model.iconGlyph, .error, "BetterTab off: the failure still needs a look")
            model.bubbleClicked()
            try expectEqual(model.iconGlyph, .paused(0), "seen: no badge")
        }
    }))

    scenarios.append(("Recent between launches", {
        let day: TimeInterval = 86_400
        let now = Date.now
        try await withWorld { world in
            let model = world.model
            model.send([Files.invoice])
            try await until("the link is copied") { world.recent.count == 1 }
            model.compress(Files.photos, presetID: "instagram", thenSend: false)
            try await until("the photos are compressed") { world.recent.count == 2 }
            model.compress([Files.teaser], presetID: "email", thenSend: false)
            try await until("the teaser is compressed") { world.recent.count == 3 }
            let before = world.recent
            // Quit and launch again: one list, newest first, as it was.
            let next = world.relaunch()
            try expectEqual(next.recent.map(\.name), before.map(\.name), "Recent after a relaunch")
            try expectEqual(next.recent.map(\.meta), before.map(\.meta), "its lines")
            try expectEqual(next.recent.map(\.isLink), [false, false, true], "files and a link")
            // A click still copies: the files are where they were made.
            next.model.copyRecent(next.recent[0].id)
            try expectEqual(next.environment.copiedFiles.last?.map(\.lastPathComponent), ["teaser (Email).mp4"], "the file is on the clipboard again")
            // The file is moved away: its row goes, here on the click, and for the next launch.
            let teaser = try require(next.environment.copiedFiles.last?.first, "the compressed teaser")
            let elsewhere = teaser.deletingLastPathComponent().appending(path: "moved.mp4")
            try FileManager.default.moveItem(at: teaser, to: elsewhere)
            next.model.copyRecent(next.recent[0].id)
            try expectEqual(next.recent.count, 2, "a file that's gone leaves Recent")
            try expectEqual(next.environment.copiedFiles.count, 1, "and nothing is copied")
            try expectEqual(world.relaunch().recent.count, 2, "it's gone after a relaunch too")
            // It comes back: so does its row.
            try FileManager.default.moveItem(at: elsewhere, to: teaser)
            try expectEqual(world.relaunch().recent.count, 3, "a file that's back is listed again")
            // The photos' folder is what has to exist for their row, with something of theirs in it.
            let photos = try require(world.environment.copiedFiles.first, "the compressed photos")
            try FileManager.default.removeItem(at: photos[0])
            try expectEqual(world.relaunch().recent.count, 3, "one photo gone: the folder's row stays")
            let emptied = world.relaunch()
            for photo in photos.dropFirst() { try FileManager.default.removeItem(at: photo) }
            emptied.model.togglePanel()
            try expectEqual(emptied.recent.map(\.isLink), [false, true], "every photo gone: the row goes, though the folder is there")
            emptied.model.togglePanel()
            emptied.model.togglePanel()
            try expectEqual(emptied.recent.count, 2, "and stays gone when the panel opens again")
            try FileManager.default.removeItem(at: photos[0].deletingLastPathComponent())
            let after = world.relaunch()
            try expectEqual(after.recent.map(\.isLink), [false, true], "the folder gone: its row goes")
            // Opening the panel checks again.
            try FileManager.default.removeItem(at: teaser)
            after.model.togglePanel()
            try expectEqual(after.recent.map(\.isLink), [true], "the panel opening notices a file that's gone")
        }

        // What Recent keeps, and for how long.
        let link = URL(string: "https://www.uschovna.cz/zasilka/BBBB/")!
        @MainActor func linkRecord(_ label: String, sent: TimeInterval, left: TimeInterval) -> HistoryRecord {
            HistoryRecord(id: UUID(), label: label, bytes: 48_000_000, date: now.addingTimeInterval(sent),
                          content: .link(url: link, expires: now.addingTimeInterval(left)))
        }
        @MainActor func fileRecord(_ label: String, made: TimeInterval) -> HistoryRecord {
            HistoryRecord(id: UUID(), label: label, bytes: 23_400_000, date: now.addingTimeInterval(made),
                          content: .files(urls: [Files.teaser], folder: nil, presetID: "email"))
        }
        let history = [
            linkRecord("fresh.wav", sent: -1 * day, left: 13 * day),
            linkRecord("site-plans.pdf", sent: -13 * day, left: 1 * day),
            linkRecord("expired.zip", sent: -15 * day, left: -1 * day),
            fileRecord("yesterday (Email).mp4", made: -1 * day),
            fileRecord("old (Email).mp4", made: -15 * day),
        ]
        try expect(history[0].isValid() && history[1].isValid() && !history[2].isValid(), "a link is valid until it expires")
        try expect(history[3].isValid() && !history[4].isValid(), "a file is listed for 14 days")
        try await withWorld(World(history: history)) { world in
            // Saving keeps only what's in date; the list is newest first.
            try expectEqual(world.model.history.map(\.label), ["fresh.wav", "yesterday (Email).mp4", "site-plans.pdf"], "what's kept")
            let rows = world.recent
            try expectEqual(rows.map(\.meta), ["48 MB · 13 days left", "23.4 MB · Email · yesterday", "48 MB · expires tomorrow"], "the lines")
            try expectEqual(rows.map(\.style), [.normal, .normal, .soon], "a link with a day left is orange")
        }
        let midnight = Calendar.current.startOfDay(for: now)
        let expiring = HistoryRecord(id: UUID(), label: "today.pdf", bytes: 48_000_000, date: midnight.addingTimeInterval(-14 * day),
                                     content: .link(url: link, expires: midnight.addingTimeInterval(20 * 3600)))
        let row = PanelPresentation.recentRow(for: expiring, isCopied: false, now: midnight.addingTimeInterval(9 * 3600))
        try expectEqual(row.meta, "48 MB · expires today", "a link on its last day")
        try expectEqual(row.style, .soon, "is orange")
        let older = HistoryRecord(id: UUID(), label: "teaser (Email).mp4", bytes: 23_400_000, date: midnight.addingTimeInterval(-5 * day + 3600),
                                  content: .files(urls: [Files.teaser], folder: nil, presetID: "email"))
        try expectEqual(PanelPresentation.recentRow(for: older, isCopied: false, now: now).meta,
                        "23.4 MB · Email · \(Format.day(older.date))", "a file from days ago carries its date")
        // A record this version can't read doesn't lose the others.
        try await withWorld { world in
            let json = """
            [{"id":"\(UUID().uuidString)","label":"kept.pdf","bytes":1000,"date":\(now.timeIntervalSinceReferenceDate),
              "content":{"link":{"url":"https://www.uschovna.cz/zasilka/CCCC/","expires":\(now.addingTimeInterval(day).timeIntervalSinceReferenceDate)}}},
             {"id":"\(UUID().uuidString)","label":"from the future","bytes":1,"date":0,"content":{"hologram":{}}}]
            """
            try Data(json.utf8).write(to: world.historyURL)
            try expectEqual(world.relaunch().model.history.map(\.label), ["kept.pdf"], "the readable record survives")
        }
    }))

    scenarios.append(("quickUschovna's settings come over, once", {
        let now = Date.now
        let day: TimeInterval = 86_400
        // The old app's files, as it writes them: `[LinkRecord]` through a plain JSONEncoder.
        let old = FileManager.default.temporaryDirectory.appending(path: "essentials-old-quickUschovna-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: old) }
        let oldHistory = old.appending(path: "history.json")
        @MainActor func entry(_ label: String, _ code: String, sent: TimeInterval, expires: TimeInterval) -> String {
            """
            {"id":"\(UUID().uuidString)","label":"\(label)","bytes":212000000,"link":"https:\\/\\/www.uschovna.cz\\/zasilka\\/\(code)\\/","sentAt":\(now.addingTimeInterval(sent).timeIntervalSinceReferenceDate),"expires":\(now.addingTimeInterval(expires).timeIntervalSinceReferenceDate)}
            """
        }
        let json = "[" + [
            entry("mix-master-v3.wav", "AAAA-111", sent: -1 * day, expires: 13 * day),
            entry("drone-flight-02.mp4", "BBBB-222", sent: -8 * day, expires: 6 * day),
            entry("long-gone.zip", "CCCC-333", sent: -20 * day, expires: -6 * day),
        ].joined(separator: ",") + "]"
        try Data(json.utf8).write(to: oldHistory)
        let source = Migration.Source(senderEmail: { "jana.novak@example.com" }, historyURL: oldHistory)

        // A first launch: no address of its own, nothing in Recent.
        try await withWorld(World(email: nil, start: false)) { world in
            Migration.runIfNeeded(into: world.store, from: source)
            try expect(world.store.hasMigrated, "it's remembered that it ran")
            let launched = world.relaunch()
            try expectEqual(launched.model.senderEmail, "jana.novak@example.com", "the sender came over")
            try expectEqual(launched.recent.map(\.name.full), ["mix-master-v3.wav", "drone-flight-02.mp4"], "the valid links came over, newest first")
            try expectEqual(launched.recent.map(\.meta), ["212 MB · 13 days left", "212 MB · 6 days left"], "with their days left")
            try expect(launched.recent.allSatisfy(\.isLink), "as links")
            // So the first send doesn't ask for the address.
            launched.model.send([Files.invoice])
            try await until("it sends") { launched.recent.count == 3 }
            // Once: a second run brings nothing, even if the old app has more by then.
            try Data(("[" + entry("later.pdf", "DDDD-444", sent: 0, expires: 14 * day) + "]").utf8).write(to: oldHistory)
            Migration.runIfNeeded(into: world.store, from: Migration.Source(senderEmail: { "other@example.com" }, historyURL: oldHistory))
            let again = world.relaunch()
            try expectEqual(again.model.senderEmail, "jana.novak@example.com", "the sender isn't brought twice")
            try expectEqual(again.recent.count, 3, "nor the links")
            try Data(json.utf8).write(to: oldHistory)
        }
        // The old app's files are only read.
        try expectEqual(try Data(contentsOf: oldHistory), Data(json.utf8), "the old history is untouched")

        // An address already set here stays; links already here aren't doubled.
        let existing = HistoryRecord(id: UUID(), label: "mix-master-v3.wav", bytes: 212_000_000, date: now.addingTimeInterval(-day),
                                     content: .link(url: URL(string: "https://www.uschovna.cz/zasilka/AAAA-111/")!, expires: now.addingTimeInterval(13 * day)))
        try await withWorld(World(email: "mine@example.com", history: [existing], start: false)) { world in
            Migration.runIfNeeded(into: world.store, from: source)
            let launched = world.relaunch()
            try expectEqual(launched.model.senderEmail, "mine@example.com", "an address already set stays")
            try expectEqual(launched.recent.map(\.name.full), ["mix-master-v3.wav", "drone-flight-02.mp4"], "a link already here isn't added twice")
        }
        // No old app at all: nothing comes, nothing breaks, and the first send asks as today.
        try await withWorld(World(email: nil, start: false)) { world in
            Migration.runIfNeeded(into: world.store, from: Migration.Source(senderEmail: { nil }, historyURL: old.appending(path: "missing.json")))
            let launched = world.relaunch()
            try expect(launched.model.senderEmail.isEmpty && launched.recent.isEmpty, "nothing to bring")
            launched.model.send([Files.invoice])
            try await until("the bubble asks") { launched.model.bubble != nil }
            try expectEqual(launched.model.bubbleContent, .email(hint: "Press Return to send invoice-september.pdf.", isError: false), "the first send asks")
        }
        // A history file that isn't what the old app writes is passed over.
        try Data("not json".utf8).write(to: oldHistory)
        try await withWorld(World(email: nil, start: false)) { world in
            Migration.runIfNeeded(into: world.store, from: source)
            try expectEqual(world.relaunch().model.senderEmail, "jana.novak@example.com", "the sender still comes over")
        }
    }))

    scenarios.append(("what Finder hands over", {
        // The link Compress with Essentials opens.
        @MainActor func paths(_ link: String) -> [String]? {
            URL(string: link).flatMap(FinderLink.filesToCompress(from:))?.map(\.path)
        }
        try expectEqual(paths("essentials://compress?p=/Users/jana/Downloads/report.mov&p=/Users/jana/Desktop/IMG_2041.heic"),
                        ["/Users/jana/Downloads/report.mov", "/Users/jana/Desktop/IMG_2041.heic"], "two files")
        try expectEqual(paths("essentials://compress?p=/Users/jana/Screen%20Recording%202026-10-03%20at%2014.12.mov"),
                        ["/Users/jana/Screen Recording 2026-10-03 at 14.12.mov"], "a path with spaces")
        try expectEqual(paths("essentials://compress?p=/Users/jana/Nat%C3%A1%C4%8Den%C3%AD%20%26%20st%C5%99ih.mov"),
                        ["/Users/jana/Natáčení & střih.mov"], "a path with diacritics and an ampersand")
        try expectEqual(paths("ESSENTIALS://Compress?p=/a.mov"), ["/a.mov"], "the scheme and host in capitals")
        try expectEqual(paths("essentials://compress?p=relative.mov&q=/other.mov&p=/a.mov&p="), ["/a.mov"], "only absolute paths under p")
        try expectEqual(paths("essentials://compress"), [], "no paths")
        // Nothing else is a compression, and nothing at all is a send.
        try expectEqual(paths("essentials://send?p=/a.mov"), nil, "no link sends")
        try expectEqual(paths("essentials://upload?p=/a.mov"), nil, "another host")
        try expectEqual(paths("essentials:compress?p=/a.mov"), nil, "no host")
        try expectEqual(paths("https://compress?p=/a.mov"), nil, "another scheme")
        try expectEqual(paths("file:///Users/jana/report.mov"), nil, "a file isn't a link")
        var built = URLComponents()
        built.scheme = FinderLink.scheme
        built.host = FinderLink.compressHost
        built.queryItems = [Files.recording, Files.photos[0]].map { URLQueryItem(name: "p", value: $0.path) }
        try expectEqual(built.url.flatMap(FinderLink.filesToCompress(from:)), [Files.recording, Files.photos[0]].map { URL(fileURLWithPath: $0.path) }, "what the extension builds comes back whole")

        try await withWorld { world in
            let model = world.model
            // Compress with Essentials: the first preset, for what exists and is a video or an image.
            let missing = Files.downloads.appending(path: "not-there.mov")
            model.compressFromFinder([Files.recording, Files.invoice, missing, Files.rawFootage, Files.photos[0]])
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .compress, "it compresses, and never sends")
            try expectEqual(world.jobs[0].items, [Files.recording, Files.photos[0]], "only the video and the photo")
            try expectEqual(world.jobs[0].compression?.presetID, "discord", "with the first preset")
            try await world.finish()
            // The same bubble as a drop.
            if case .fileCopied(let title, _, _, _, _, _) = model.bubbleContent {
                try expectEqual(title, "Files copied", "the bubble")
            } else {
                throw Failure(description: "expected the files bubble, got \(String(describing: model.bubbleContent))")
            }
            try expect(world.upload.packages.isEmpty, "nothing was sent")
            model.compressFromFinder([Files.invoice, missing])
            await pause(0.03)
            try expect(world.jobs.isEmpty, "nothing to compress, nothing happens")

            // Send with Úschovna: any files and folders, one package, one link.
            model.sendFromFinder([Files.rawFootage, Files.invoice])
            try await until("the job is queued") { !world.jobs.isEmpty }
            try expectEqual(world.jobs[0].kind, .send, "it sends")
            try await world.finish()
            try expectEqual(world.upload.packages.last?.map(\.name), ["Raw footage.zip", "invoice-september.pdf"], "what went up")
            // It takes what's collected along, like a drop.
            model.collect([Files.contract])
            try await until("the contract is collected") { model.collected.count == 1 }
            model.sendFromFinder([Files.invoice])
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try expectEqual(world.upload.packages.last?.map(\.name), ["contract-signed.pdf", "invoice-september.pdf"], "the collection went along")
        }
    }))

    scenarios.append(("the clipboard gets a link as text and files as files", {
        // The real environment, on a pasteboard of its own: the Mac's clipboard is left alone.
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.luksanss.Essentials.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let environment = MacEnvironment(pasteboard: pasteboard, changesSystemSettings: false)
        let link = try require(URL(string: "https://www.uschovna.cz/zasilka/AAAA-111/"), "a link")
        environment.copy(link: link)
        try expectEqual(pasteboard.string(forType: .string), "https://www.uschovna.cz/zasilka/AAAA-111/", "a link, as text")
        // Files go on as file URLs, one item each, which is what Finder's own Copy writes and what
        // Discord, Mail and Finder paste as the files themselves.
        environment.copy(files: [Files.report, Files.photos[0]])
        let items = pasteboard.pasteboardItems ?? []
        try expectEqual(items.count, 2, "one item per file")
        let files = items.compactMap { $0.string(forType: .fileURL) }.compactMap(URL.init(string:))
        try expectEqual(files.map(\.path), [Files.report.path, Files.photos[0].path], "files, as file URLs")
        try expect(files.allSatisfy(\.isFileURL), "each a file URL")
        // What was there before is gone: one thing on the clipboard at a time.
        environment.copy(link: link)
        try expect((pasteboard.pasteboardItems ?? []).allSatisfy { !$0.types.contains(.fileURL) }, "a link replaces the files")
        try expectEqual(pasteboard.string(forType: .string), link.absoluteString, "and is there as text")
        // A simulated run's Launch at Login is only a switch: the real login item is left alone.
        try expect(environment.isLaunchAtLoginOn, "Launch at Login reads on")
        environment.toggleLaunchAtLogin()
        try expect(!environment.isLaunchAtLoginOn, "and switches off, in the app alone")
    }))

    scenarios.append(("names and formats", {
        // How results are named.
        let report = URL(fileURLWithPath: "/Users/jana/Downloads/report.mov")
        let photo = URL(fileURLWithPath: "/Users/jana/Downloads/IMG_2041.heic")
        let discord = try require(CompressPreset.shipped("discord"), "the Discord preset")
        try expectEqual(OutputNaming.fileName(for: report, label: "Discord", kind: .video, settings: discord.settings), "report (Discord).mp4", "a video")
        try expectEqual(OutputNaming.fileName(for: photo, label: "Discord", kind: .image, settings: discord.settings), "IMG_2041 (Discord).jpg", "a photo")
        var custom = CompressSettings()
        custom.photo.format = .heic
        try expectEqual(OutputNaming.fileName(for: photo, label: "Custom", kind: .image, settings: custom), "IMG_2041 (Custom).heic", "a HEIC")
        custom.photo.format = .png
        try expectEqual(OutputNaming.fileName(for: photo, label: "Custom", kind: .image, settings: custom), "IMG_2041 (Custom).png", "a PNG")
        try expectEqual(OutputNaming.fileName(for: URL(fileURLWithPath: "/tmp/archive.tar.mov"), label: "Email", kind: .video, settings: custom), "archive.tar (Email).mp4", "a name with two dots")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Prague") ?? .current
        let drop = try require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 4, hour: 9, minute: 41)), "the mock date")
        try expectEqual(OutputNaming.folderName(for: drop, calendar: calendar), "04.10.2026:09.41", "the folder, zero-padded and 24-hour")
        let evening = try require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 5)), "an evening")
        try expectEqual(OutputNaming.folderName(for: evening, calendar: calendar), "31.12.2026:23.05", "an evening's folder")
        try expectEqual(OutputNaming.unique("report (Discord).mp4") { _ in false }, "report (Discord).mp4", "a free name")
        try expectEqual(OutputNaming.unique("report (Discord).mp4") { $0 == "report (Discord).mp4" }, "report (Discord) 2.mp4", "a taken name")
        try expectEqual(OutputNaming.unique("report (Discord).mp4") { !$0.contains(" 4.") }, "report (Discord) 4.mp4", "taken three times")
        try expectEqual(OutputNaming.unique("04.10.2026:09.41", isFolder: true) { $0 == "04.10.2026:09.41" }, "04.10.2026:09.41 2", "a taken folder")
        try expectEqual(CompressPreset.name(for: "discord"), "Discord", "a preset's name")
        try expectEqual(CompressPreset.name(for: CompressPreset.customID), "Custom", "Custom's name")
        try expectEqual(MediaKind.of(report), .video, "a movie")
        try expectEqual(MediaKind.of(photo), .image, "a photo")
        try expectEqual(MediaKind.of(URL(fileURLWithPath: "/tmp/invoice.pdf")), nil, "a PDF")

        // Names split so the end never truncates: the prototype's `split`.
        @MainActor func split(_ name: String, _ limit: Int = 18) -> String {
            let parts = Format.splitName(name, limit: limit)
            return "\(parts.head)|\(parts.tail)"
        }
        try expectEqual(split("report.mov"), "report.mov|", "a short name")
        try expectEqual(split("123456789012345678"), "123456789012345678|", "18 characters")
        try expectEqual(split("drone-flight-02.mp4"), "drone-flig|ht-02.mp4", "19 characters")
        try expectEqual(split("Holiday pictures 2026"), "Holiday pictu|res 2026", "no extension: eight characters")
        try expectEqual(split("a-name-with-a-long-extension.numbers"), "a-name-with-a-long-exte|nsion.numbers", "a long extension")
        try expectEqual(split("report (Discord).mp4"), "report| (Discord).mp4", "a result's suffix stays whole")
        try expectEqual(split("Screen Recording 2026-10-03 at 14.12 (Email).mp4", 30), "Screen Recording 2026-10-03 at 14.12| (Email).mp4", "in the panel")
        try expectEqual(split("report (Discord).mp4", 26), "report (Discord).mp4|", "under the zone's limit")
        try expectEqual(split("04.10.2026:09.41 (Discord)"), "04.10.2026:09.41| (Discord)", "a suffix without an extension")
        try expectEqual(split(""), "|", "nothing")
        try expectEqual(Format.shortName("report.mov"), "report.mov", "a short name, whole")

        // Sizes, times and days.
        try expectEqual(Format.size(0), "0 bytes", "nothing")
        try expectEqual(Format.size(212_000), "212 KB", "kilobytes")
        try expectEqual(Format.size(9_600_000), "9.6 MB", "megabytes")
        try expectEqual(Format.size(2_400_000_000), "2.4 GB", "gigabytes")
        try expectEqual(Format.size(30_000_000_000), "30 GB", "the limit")
        try expectEqual(Format.timeLeft(seconds: 0), "a few sec left", "no time")
        try expectEqual(Format.timeLeft(seconds: 4.9), "a few sec left", "under 5 s")
        try expectEqual(Format.timeLeft(seconds: 5), "5 sec left", "5 s")
        try expectEqual(Format.timeLeft(seconds: 21), "25 sec left", "rounded up to 5 s")
        try expectEqual(Format.timeLeft(seconds: 59), "60 sec left", "just under a minute")
        try expectEqual(Format.timeLeft(seconds: 60), "1 min left", "a minute")
        try expectEqual(Format.timeLeft(seconds: 200), "3 min left", "minutes")
        try expectEqual(Format.timeLeft(seconds: 3900), "1 hr 5 min left", "over an hour")
        try expectEqual(Format.saving(ratio: 0.18), "−82 %", "a saving")
        try expectEqual(Format.saving(ratio: 1.4), "+40 %", "a result that grows")
        try expectEqual(Format.saving(ratio: 1.001), "0 %", "no change")
        let noon = try require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 4, hour: 12)), "noon")
        try expectEqual(Format.when(noon.addingTimeInterval(-3 * 3600), now: noon, calendar: calendar), "today", "this morning")
        try expectEqual(Format.when(noon.addingTimeInterval(-18 * 3600), now: noon, calendar: calendar), "yesterday", "last evening")
        try expectEqual(Format.daysLeft(until: noon.addingTimeInterval(13 * 86_400), now: noon, calendar: calendar).text, "13 days left", "13 days")
        try expectEqual(Format.daysLeft(until: noon.addingTimeInterval(86_400), now: noon, calendar: calendar).text, "expires tomorrow", "tomorrow")
        try expectEqual(Format.daysLeft(until: noon.addingTimeInterval(3600), now: noon, calendar: calendar).text, "expires today", "today")
        // An email address: something, an @, something, a dot, something.
        for good in ["name@example.com", "jana.novak@email.cz", "a@b.c"] { try expect(AppModel.isValidEmail(good), "\(good) is an address") }
        for bad in ["", "name", "name@", "name@example", "@example.com", "na me@example.com", "name@exa mple.com"] {
            try expect(!AppModel.isValidEmail(bad), "\(bad) isn't an address")
        }
        // The design's timings.
        let timings = Timings.design
        try expectEqual([timings.copiedBubble, timings.bubbleLingerAfterHover, timings.tooBigBubble, timings.done,
                         timings.copiedRowAfterJob, timings.copiedRowAfterClick], [3, 1.5, 5, 2.5, 1.8, 1.4], "the spec sheet's § Timing")
        try expectEqual(Limits.retentionDays, 14, "how long Recent keeps")
        try expectEqual(CompressPreset.shipped.map(\.id), ["discord", "instagram", "email"], "the presets Essentials comes with")
    }))

    scenarios.append(("what closes what", {
        try await withWorld { world in
            let model = world.model
            // Esc with nothing open does nothing, and isn't swallowed.
            try expect(!model.hasSomethingToEscape, "nothing for Esc to close")
            model.escape()
            // Custom compression goes before the panel can: only one of them is ever open.
            model.openCustom([Files.report])
            try expect(model.hasSomethingToEscape, "Esc has Custom compression to close")
            model.togglePanel()
            try expect(model.custom == nil && !model.isPanelOpen, "the icon cancels Custom compression first")
            // Opening the panel closes whatever bubble is out, and a drop closes the panel.
            model.send([Files.wedding])
            try await until("it's refused") { model.bubble != nil }
            model.togglePanel()
            try expect(model.bubble == nil && model.isPanelOpen, "the panel replaces the bubble")
            model.send([Files.invoice])
            try expect(!model.isPanelOpen, "a drop closes the panel")
            try await until("the job is queued") { !world.jobs.isEmpty }
            try await world.finish()
            try await until("its bubble has gone") { model.bubble == nil }
            // While the panel is open a finished job is confirmed in its row, not in a bubble.
            world.uploadTakes(0.1, for: 212_000)
            model.send([Files.invoice])
            try await until("the second job is queued") { !world.jobs.isEmpty }
            model.togglePanel()
            try await world.finish()
            try expect(model.bubble == nil, "no bubble while the panel is open")
            try expectEqual(world.recent.first?.meta, "✓ Link copied", "the row confirms it")
            let confirmed = ContinuousClock.now
            try await until("the row goes back") { world.recent.first?.meta == "212 KB · 14 days left" }
            try expect(ContinuousClock.now - confirmed >= .seconds(World.timings.copiedRowAfterJob * 0.8), "it went back before its 1.8 s were up")
            // A drop on Custom… closes the panel and any bubble.
            model.drop([Files.report], on: .custom, adding: false)
            try expect(model.custom != nil && !model.isPanelOpen && model.bubble == nil, "Custom compression stands alone")
            model.escape()
            try expect(model.custom == nil, "Esc closes it")
        }
    }))

    return scenarios
}
