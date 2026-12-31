#if DEBUG
import SwiftUI

/// One surface in one state: what the Debug gallery renders. Built from content values alone,
/// with the design's own sample data (`design/prototype/Essentials-v1.dc.html`: report.mov,
/// IMG_2041.heic…, and its sample address), so a render can be laid beside the prototype.
struct GalleryState {
    let name: String
    /// What the state shows, for the index.
    let note: String
    /// Draws the bubble as if the pointer were over it.
    var isHovered = false
    /// Draws this row (a Recent row's or a preset's ID) as if the pointer were over it.
    var hoveredRow: String?
    let view: () -> AnyView

    static let groups: [(title: String, states: [GalleryState])] = [
        ("The drop zone", zone),
        ("Custom compression", custom),
        ("Bubbles", bubbles),
        ("The panel", panel),
    ]
}

/// The gallery's `SurfaceActions`: it keeps what the fields and controls show, and does nothing.
final class GalleryActions: SurfaceActions {
    var emailDraft: String
    var customSettings: CustomSettings
    var presetNameDraft: String

    init(emailDraft: String = "", customSettings: CustomSettings = CustomSettings(), presetName: String = "") {
        self.emailDraft = emailDraft
        self.customSettings = customSettings
        presetNameDraft = presetName
    }

    func bubbleClicked() {}
    func setBubbleHovered(_ hovered: Bool) {}
    func submitBubbleEmail() {}
    func retry() {}
    func sendCollected() {}
    func clearCollected() {}
    func quitOldApps() {}
    func keepOldApps() {}
    func cancelJob(_ id: UUID) {}
    func copyRecent(_ id: UUID) {}
    func openRecent(_ id: UUID) {}
    func setTool(_ tool: Tool, on: Bool) {}
    func toolNoteAction(_ tool: Tool) {}
    func startEditingEmail() {}
    func commitPanelEmail() {}
    func endEditingEmail() {}
    func showPresets() {}
    func showMainPanel() {}
    func toggleLaunchAtLogin() {}
    func checkForUpdates() {}
    func quitClicked() {}
    func cancelQuit() {}
    func quitNow() {}
    func startCustomCompression() {}
    func cancelCustomCompression() {}
    func sendInstead() {}
    func dontSendInstead() {}
    func setDraggingOut(_ dragging: Bool) {}
    func setRecentHovered(_ id: UUID, _ hovered: Bool) {}
    func showCode(_ id: UUID) {}
    func movePreset(_ id: String, by offset: Int) {}
    func askToDeletePreset(_ id: String) {}
    func keepAskedPreset() {}
    func deletePreset(_ id: String) {}
    func startNamingPreset() {}
    func keepPreset() {}
    func stopNamingPreset() {}
}

// MARK: - Sample data

private enum Sample {
    static let email = "jana.novak@email.cz"
    static let badEmail = "That doesn’t look like an email address."
    static let longName = "Final_Final_v7_Prezentace_pro_klienta_Q4_2026_schvalena_verze_OPRAVDU_posledni.mov"

    /// The prototype's `split`: a name longer than `max` keeps its end whole, the extension and a
    /// little before it, or a result's " (Discord).mp4".
    static func split(_ name: String, max: Int = 18) -> SplitName {
        guard name.count > max else { return SplitName(head: name) }
        var keep = 8
        if let suffix = name.range(of: #" \([^()]{1,14}\)(\.[A-Za-z0-9]{1,5})?$"#, options: .regularExpression) {
            keep = name.distance(from: suffix.lowerBound, to: name.endIndex)
        } else if let dot = name.lastIndex(of: "."), dot != name.startIndex {
            keep = Swift.max(8, name.distance(from: dot, to: name.endIndex) + 5)
        }
        let cut = name.index(name.endIndex, offsetBy: -Swift.min(keep, name.count))
        return SplitName(head: String(name[..<cut]), tail: String(name[cut...]))
    }

    /// Stable ids, so a state can point at a row.
    static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number)) ?? UUID()
    }

    static let videoTiles = [ZoneContent.Tile(presetID: "discord", name: "Discord", hint: "Up to 20 MB"),
                             ZoneContent.Tile(presetID: "instagram", name: "Instagram", hint: "1080p"),
                             ZoneContent.Tile(presetID: "email", name: "Email", hint: "Up to 15 MB")]
    static let photoTiles = [ZoneContent.Tile(presetID: "discord", name: "Discord", hint: "Up to 20 MB"),
                             ZoneContent.Tile(presetID: "instagram", name: "Instagram", hint: "1080 px wide"),
                             ZoneContent.Tile(presetID: "email", name: "Email", hint: "Up to 15 MB")]
    /// Presets the user kept.
    static let keptTiles = [ZoneContent.Tile(presetID: "kept-1", name: "Client", hint: "Up to 50 MB"),
                            ZoneContent.Tile(presetID: "kept-2", name: "Archive", hint: "1080p"),
                            ZoneContent.Tile(presetID: "kept-3", name: "Long talks hd", hint: "Up to 100 MB")]

    /// A made-up picture, for the bubble's thumbnail.
    static let picture = Image(size: CGSize(width: 160, height: 90)) { context in
        let all = CGRect(x: 0, y: 0, width: 160, height: 90)
        context.fill(Path(all), with: .linearGradient(Gradient(colors: [Color(0xF6B26B), Color(0x7A5CB8)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 90)))
        context.fill(Path(ellipseIn: CGRect(x: 96, y: 22, width: 26, height: 26)), with: .color(Color(0xFFF1D0)))
        context.fill(Path { path in
            path.addLines([CGPoint(x: 0, y: 90), CGPoint(x: 0, y: 66), CGPoint(x: 42, y: 38), CGPoint(x: 80, y: 68), CGPoint(x: 112, y: 52), CGPoint(x: 160, y: 78), CGPoint(x: 160, y: 90)])
        }, with: .color(Color(0x2E2552)))
    }
}

// MARK: - The drop zone

private extension GalleryState {
    static func zone(_ name: String, _ note: String, _ content: ZoneContent) -> GalleryState {
        GalleryState(name: name, note: note) { AnyView(DropZoneView(content: content)) }
    }

    /// The shelf for a dragged video, as the spec sheet's figures: report.mov, 2.4 GB. A row taller
    /// than there, for the format a video can be converted to.
    static func shelf(glyph: Glyph = .send, title: String = "Drop here to send",
                      detail: SplitName = SplitName(head: "report.mov", tail: " · 2.4 GB"),
                      isWarning: Bool = false, tiles: [ZoneContent.Tile] = Sample.videoTiles,
                      small: [ZoneContent.Tile] = [], formats: [Conversion] = [.mp4], over: DropTarget? = nil) -> ZoneContent {
        ZoneContent(shape: .shelf, glyph: glyph, title: title, detail: detail, isSpeaking: over != nil,
                    isWarning: isWarning, mainTarget: .send, tiles: tiles, smallTiles: small, formats: formats, over: over)
    }

    static func sendOnly(glyph: Glyph = .send, title: String, detail: SplitName, main: DropTarget = .send,
                         over: DropTarget? = nil) -> ZoneContent {
        ZoneContent(shape: .sendOnly, glyph: glyph, title: title, detail: detail, isSpeaking: over != nil,
                    isWarning: false, mainTarget: main, tiles: [], over: over)
    }

    static func compressOnly(title: String, detail: SplitName, small: [ZoneContent.Tile] = [], over: DropTarget? = nil) -> ZoneContent {
        ZoneContent(shape: .compressOnly, glyph: .compress, title: title, detail: detail, isSpeaking: over != nil,
                    isWarning: false, mainTarget: nil, tiles: Sample.videoTiles, smallTiles: small, formats: [.mp4], over: over)
    }

    static let zone: [GalleryState] = {
        let long = Sample.split(Sample.longName, max: 26)
        let misfits = Sample.videoTiles.map { tile in
            tile.presetID == "instagram" ? tile : ZoneContent.Tile(presetID: tile.presetID, name: tile.name, hint: "Won’t fit", isWarning: true)
        }
        let longResult = Sample.split(Sample.longName.replacingOccurrences(of: ".mov", with: " (Discord).mp4"), max: 26)
        return [
            zone("zone-video", "Opened for a video: the send area, a tile per preset, Custom…, and the format it can have. 300 × 235.5.", shelf()),
            zone("zone-mp4", "An MP4 has nothing to be converted to: 300 × 199.5, as in the design.",
                 shelf(detail: SplitName(head: "teaser.mp4", tail: " · 140 MB"), formats: [])),
            zone("zone-over-mp4", "Over the format: a MOV becomes an MP4.",
                 shelf(glyph: .convert, title: "Release to convert to MP4", detail: SplitName(head: "report.mp4", tail: " · full size"),
                       over: .convert(.mp4))),
            zone("zone-over-send", "Over the send area: it tints and speaks.",
                 shelf(glyph: .sendOpen, title: "Release to send", over: .send)),
            zone("zone-over-discord", "Over a preset: its part tints, the tile’s border turns accent, the send area speaks.",
                 shelf(glyph: .compress, title: "Release to compress for Discord",
                       detail: SplitName(head: "report (Discord).mp4", tail: " · about 18.8 MB"),
                       over: .compress(presetID: "discord"))),
            zone("zone-over-strip-email", "Over a top strip: compress to Email size, then send that as one link.",
                 shelf(glyph: .compress, title: "Release to compress, then send",
                       detail: SplitName(head: "", tail: "Email size · about 14.1 MB · one link"),
                       over: .compressThenSend(presetID: "email"))),
            zone("zone-over-custom", "Over Custom…: the drop opens the settings.",
                 shelf(glyph: .custom, title: "Release to choose settings", over: .custom)),
            zone("zone-folder", "A folder, a PDF or a mixed drag: sending only, 300 × 88. A folder shows no size.",
                 sendOnly(title: "Drop here to send", detail: SplitName(head: "Raw footage.zip"))),
            zone("zone-option", "⌥ held: only adding to Ready to send.",
                 sendOnly(title: "Drop here to add", detail: SplitName(head: "report.mov", tail: " · 2.4 GB"), main: .add)),
            zone("zone-option-over", "⌥ held, over the area.",
                 sendOnly(glyph: .sendOpen, title: "Release to add", detail: SplitName(head: "report.mov", tail: " · 2.4 GB"),
                          main: .add, over: .add)),
            zone("zone-compress-only", "quickUschovna off or paused: a header, tiles without strips, Custom…, the format. 300 × 191.",
                 compressOnly(title: "Drop on a preset to compress", detail: SplitName(head: "report.mov", tail: " · 2.4 GB"))),
            zone("zone-compress-only-over", "quickUschovna off, over a preset.",
                 compressOnly(title: "Release to compress for Instagram",
                              detail: SplitName(head: "report (Instagram).mp4", tail: " · about 288 MB"),
                              over: .compress(presetID: "instagram"))),
            zone("zone-toobig", "Over 30 GB: the line turns orange; the tiles and Custom… still take it.",
                 shelf(detail: SplitName(head: "", tail: "45 GB, over the 30 GB limit"), isWarning: true)),
            zone("zone-toobig-over", "Over 30 GB, over the send area.",
                 shelf(glyph: .sendOpen, title: "Release to send",
                       detail: SplitName(head: "", tail: "45 GB, over the 30 GB limit"), isWarning: true, over: .send)),
            zone("zone-photos", "Six photos: the tiles show their photo hints.",
                 shelf(detail: SplitName(head: "6 files", tail: " · 18.6 MB"), tiles: Sample.photoTiles, formats: [.jpg, .png])),
            zone("zone-photos-over-jpg", "Six HEICs, over JPG.",
                 shelf(glyph: .convert, title: "Release to convert to JPG", detail: SplitName(head: "6 files in a new folder", tail: " · full size"),
                       tiles: Sample.photoTiles, formats: [.jpg, .png], over: .convert(.jpg))),
            zone("zone-photo-formats", "Photos in several formats: all three are offered.",
                 shelf(glyph: .convert, title: "Release to convert to HEIC", detail: SplitName(head: "4 files", tail: " · full size"),
                       tiles: Sample.photoTiles, formats: [.jpg, .png, .heic], over: .convert(.heic))),
            zone("zone-both", "Photos and a video together: one tile for both.",
                 shelf(detail: SplitName(head: "7 files", tail: " · 2.42 GB"), formats: [.jpgAndMP4])),
            zone("zone-photos-over", "Six photos, over a preset: the results go into a new folder.",
                 shelf(glyph: .compress, title: "Release to compress for Instagram",
                       detail: SplitName(head: "6 files in a new folder", tail: " · about 2.2 MB"),
                       tiles: Sample.photoTiles, formats: [.jpg, .png], over: .compress(presetID: "instagram"))),
            zone("zone-long", "A very long name: its head truncates, its extension and the size stay.",
                 shelf(detail: SplitName(head: long.head, tail: long.tail + " · 3.2 GB"))),
            zone("zone-long-over-discord", "A very long name, over a preset: “(Discord).mp4” stays whole.",
                 shelf(glyph: .compress, title: "Release to compress for Discord",
                       detail: SplitName(head: longResult.head, tail: longResult.tail + " · about 18.8 MB"),
                       over: .compress(presetID: "discord"))),
            zone("zone-long-compress-only", "A very long name with quickUschovna off.",
                 compressOnly(title: "Drop on a preset to compress",
                              detail: SplitName(head: long.head, tail: long.tail + " · 3.2 GB"))),
            zone("zone-four", "A fourth preset, one the user kept: it shares Custom…’s row, so the zone stays 300 × 235.5.",
                 shelf(small: Array(Sample.keptTiles.prefix(1)))),
            zone("zone-four-over", "Over the fourth preset.",
                 shelf(glyph: .compress, title: "Release to compress for Client",
                       detail: SplitName(head: "report (Client).mp4", tail: " · about 48 MB"),
                       small: Array(Sample.keptTiles.prefix(1)), over: .compress(presetID: "kept-1"))),
            zone("zone-four-over-strip", "Over its “then send” end.",
                 shelf(glyph: .compress, title: "Release to compress, then send",
                       detail: SplitName(head: "", tail: "Client size · about 48 MB · one link"),
                       small: Array(Sample.keptTiles.prefix(1)), over: .compressThenSend(presetID: "kept-1"))),
            zone("zone-five", "Five presets: a row more.", shelf(small: Array(Sample.keptTiles.prefix(2)))),
            zone("zone-six", "Six, the most there can be, one with the longest name.", shelf(small: Sample.keptTiles)),
            zone("zone-six-compress-only", "Six presets with quickUschovna off.",
                 compressOnly(title: "Drop on a preset to compress", detail: SplitName(head: "report.mov", tail: " · 2.4 GB"),
                              small: Sample.keptTiles)),
            zone("zone-wontfit", "A video too long for two of the presets: their tiles say so before the drop.",
                 shelf(detail: SplitName(head: "talk.mov", tail: " · 6.1 GB"), tiles: misfits)),
            zone("zone-wontfit-over", "Over one of them: what the least would be, and what there is instead.",
                 shelf(glyph: .compress, title: "Won’t fit in 20 MB",
                       detail: SplitName(head: "", tail: "27 MB at best · send a link instead"), isWarning: true, tiles: misfits,
                       over: .compress(presetID: "discord"))),
        ]
    }()
}

// MARK: - Custom compression

private extension GalleryState {
    static func custom(_ name: String, _ note: String, _ content: CustomContent,
                       settings: CustomSettings = CustomSettings(), presetName: String = "") -> GalleryState {
        GalleryState(name: name, note: note) {
            AnyView(CustomCompressionView(content: content, actions: GalleryActions(customSettings: settings, presetName: presetName)))
        }
    }

    static let custom: [GalleryState] = {
        var thenSend = CustomSettings()
        thenSend.compress.video = VideoSettings(sizeLimit: .megabytes(25), resolution: .p720, quality: 2, codec: .hevc,
                                                frameRate: .fps30, audio: .mono)
        thenSend.thenSend = true
        func keeping(_ keeping: CustomContent.Keeping) -> CustomContent {
            CustomContent(name: SplitName(head: "report.mov"), size: " · 2.4 GB", showsVideo: true, showsPhotos: false,
                          estimate: "About 431.5 MB", from: " · from 2.4 GB", saving: "−82 %", fraction: 0.18,
                          destination: "Next to the original, with “(Custom)” in its name",
                          canSend: true, actionLabel: "Compress", keeping: keeping)
        }
        var png = CustomSettings()
        png.compress.photo = PhotoSettings(longestSide: .px1080, format: .png, quality: 3, keepLocation: true)
        return [
            custom("custom-video", "After a drop of report.mov, first time, defaults showing: the spec sheet’s figure.",
                   CustomContent(name: SplitName(head: "report.mov"), size: " · 2.4 GB", showsVideo: true, showsPhotos: false,
                                 estimate: "About 431.5 MB", from: " · from 2.4 GB", saving: "−82 %", fraction: 0.18,
                                 destination: "Next to the original, with “(Custom)” in its name",
                                 canSend: true, actionLabel: "Compress")),
            custom("custom-photos", "Six photos: only the Photos section.",
                   CustomContent(name: SplitName(head: "6 files"), size: " · 18.6 MB", showsVideo: false, showsPhotos: true,
                                 estimate: "About 4.5 MB", from: " · from 18.6 MB", saving: "−76 %", fraction: 0.242,
                                 destination: "6 files, into a new folder", canSend: true, actionLabel: "Compress")),
            custom("custom-mixed", "A video and a photo: both sections.",
                   CustomContent(name: SplitName(head: "2 files"), size: " · 2.4 GB", showsVideo: true, showsPhotos: true,
                                 estimate: "About 432.3 MB", from: " · from 2.4 GB", saving: "−82 %", fraction: 0.18,
                                 destination: "2 files, into a new folder", canSend: true, actionLabel: "Compress")),
            custom("custom-then-send", "Other choices, and Then send on: the button becomes Compress & Send.",
                   CustomContent(name: SplitName(head: "report.mov"), size: " · 2.4 GB", showsVideo: true, showsPhotos: false,
                                 estimate: "About 24 MB", from: " · from 2.4 GB", saving: "−99 %", fraction: 0.02,
                                 destination: "Next to the original, with “(Custom)” in its name",
                                 canSend: true, actionLabel: "Compress & Send"),
                   settings: thenSend),
            custom("custom-photos-png", "PNG chosen: Quality dims. Keep location on.",
                   CustomContent(name: SplitName(head: "6 files"), size: " · 18.6 MB", showsVideo: false, showsPhotos: true,
                                 estimate: "About 6.2 MB", from: " · from 18.6 MB", saving: "−66 %", fraction: 0.335,
                                 destination: "6 files, into a new folder", canSend: true, actionLabel: "Compress"),
                   settings: png),
            custom("custom-no-send", "quickUschovna off: no Then send row. A long name, and a result that grows.",
                   CustomContent(name: Sample.split(Sample.longName, max: 26), size: " · 3.2 GB", showsVideo: true, showsPhotos: false,
                                 estimate: "About 4.5 GB", from: " · from 3.2 GB", saving: "+40 %", fraction: 1,
                                 destination: "Next to the original, with “(Custom)” in its name",
                                 canSend: false, actionLabel: "Compress")),
            custom("custom-naming", "Keep as Preset: a name, in place of the buttons.", keeping(.naming(error: nil))),
            custom("custom-naming-error", "A name that’s taken.",
                   keeping(.naming(error: "There’s already a “Discord”.")), presetName: "discord"),
            custom("custom-kept", "Just kept.", keeping(.kept(name: "Client"))),
            custom("custom-full", "All six places are taken: Keep as Preset dims.", keeping(.full)),
        ]
    }()
}

// MARK: - Bubbles

private extension GalleryState {
    static func bubble(_ name: String, _ note: String, _ content: BubbleContent, hovered: Bool = false,
                       draft: String = "") -> GalleryState {
        GalleryState(name: name, note: note, isHovered: hovered) {
            AnyView(BubbleView(content: content, actions: GalleryActions(emailDraft: draft))
                .environment(\.sampleThumbnail, name.hasSuffix("-waiting") ? nil : Sample.picture))
        }
    }

    static let bubbles: [GalleryState] = {
        let link = BubbleContent.linkCopied(name: SplitName(head: "report.mov"), size: "2.4 GB", expires: "Expires Oct 18")
        let sample = URL(fileURLWithPath: "/nowhere/report (Discord).mp4")
        let file = BubbleContent.fileCopied(title: "File copied", name: SplitName(head: "report (Discord).mp4"),
                                            size: "18.8 MB", line: "−99 % · from 2.4 GB", place: "", files: [sample])
        return [
            bubble("bubble-link", "Link copied.", link),
            bubble("bubble-link-hover", "Link copied, hovered: ↗, since a click opens the link.", link, hovered: true),
            bubble("bubble-link-long", "Link copied, a very long name.",
                   .linkCopied(name: Sample.split(Sample.longName), size: "3.2 GB", expires: "Expires Oct 18")),
            bubble("bubble-file", "File copied: a picture of it, and how much smaller it is.", file),
            bubble("bubble-file-waiting", "File copied, before the system has its picture ready.", file),
            bubble("bubble-file-fits", "A video that already fit: the original is on the clipboard.",
                   .fileCopied(title: "Already fits", name: SplitName(head: "clip.mp4"), size: "8.4 MB", line: "Copied the original",
                               place: "", files: [sample])),
            bubble("bubble-file-hover", "File copied, hovered: a magnifier, since a click shows it in Finder.", file, hovered: true),
            bubble("bubble-files", "Files copied: several results, in their new folder.",
                   .fileCopied(title: "Files copied", name: SplitName(head: "6 files"), size: "2.2 MB",
                               line: "−88 % · from 18.6 MB", place: "", files: Array(repeating: sample, count: 6))),
            bubble("bubble-files-mixed", "Files copied, one of which already fit.",
                   .fileCopied(title: "Files copied", name: SplitName(head: "3 files"), size: "41.2 MB",
                               line: "−95 % · 1 already fit", place: "", files: Array(repeating: sample, count: 3))),
            bubble("bubble-converted", "A converted photo: what it was, not how much it saves.",
                   .fileCopied(title: "File copied", name: SplitName(head: "IMG_2041.jpg"), size: "5.2 MB",
                               line: "Converted from HEIC", place: "", files: [sample])),
            bubble("bubble-converted-mixed", "Photos and videos, some of which had the format already.",
                   .fileCopied(title: "Files copied", name: SplitName(head: "30 files"), size: "812 MB",
                               line: "18 converted · 12 unchanged", place: "", files: Array(repeating: sample, count: 30))),
            bubble("bubble-email", "The first send without an address.",
                   .email(hint: "Press Return to send report.mov.", isError: false)),
            bubble("bubble-email-error", "An address that doesn’t look like one.",
                   .email(hint: Sample.badEmail, isError: true), draft: "jana.novak@"),
            bubble("bubble-toobig", "Too big for a free package.", .tooBig(title: "45 GB is too big")),
            bubble("bubble-error", "Úschovna isn’t answering.", .notAnswering(name: SplitName(head: "report.mov"))),
            bubble("bubble-error-long", "Úschovna isn’t answering, a very long name.",
                   .notAnswering(name: Sample.split(Sample.longName))),
            bubble("bubble-failed", "A compression that failed (not in the design: “Not answering” without its button).",
                   .failed(title: "Couldn’t compress report.mov", line: "It won’t fit in 20 MB, even at the lowest quality.")),
            bubble("bubble-wontfit", "A video that won’t fit the preset, with quickUschovna on.",
                   .wontFit(title: "talk.mov won’t fit in 20 MB", line: "Even at the lowest quality it’s about 27 MB.", sendLabel: "Send as Link")),
            bubble("bubble-wontfit-several", "The same, dropped with others: they all go.",
                   .wontFit(title: "talk.mov won’t fit in 20 MB", line: "Even at the lowest quality it’s about 27 MB.", sendLabel: "Send All 12 as Link")),
            bubble("bubble-ready", "Ready to send: what ⌥-drops have collected.",
                   .readyToSend(name: SplitName(head: "2 files"), size: "2.4 GB")),
            bubble("bubble-oldapps-both", "First launch, both old apps running.",
                   .oldApps(title: "quickUschovna and BetterTab are still running",
                            body: "Both are built into Essentials now. Left running, they’d handle the same drops and ⌘§ a second time.",
                            note: "Quitting also stops them opening at login.", quitLabel: "Quit Both")),
            bubble("bubble-oldapps-one", "First launch, one old app running.",
                   .oldApps(title: "BetterTab is still running",
                            body: "BetterTab is built into Essentials now. Left running, it would handle ⌘§ a second time.",
                            note: "Quitting also stops it opening at login.", quitLabel: "Quit It")),
        ]
    }()
}

// MARK: - The panel

private extension GalleryState {
    static func panel(_ name: String, _ note: String, draft: String = "", hovering row: String? = nil,
                      _ content: PanelContent) -> GalleryState {
        GalleryState(name: name, note: note, hoveredRow: row) {
            AnyView(PanelView(content: content, actions: GalleryActions(emailDraft: draft)))
        }
    }

    // Recent's rows, as the prototype's `HIST3` and `HIST8`.

    static func link(_ number: Int, _ name: String, _ meta: String, style: PanelContent.RecentRow.Style = .normal) -> PanelContent.RecentRow {
        PanelContent.RecentRow(id: Sample.id(number), isLink: true, name: Sample.split(name, max: 30), meta: meta,
                               style: style, tooltip: "Copy the link again")
    }

    static func file(_ number: Int, _ name: String, _ meta: String, style: PanelContent.RecentRow.Style = .normal,
                     several: Bool = false) -> PanelContent.RecentRow {
        PanelContent.RecentRow(id: Sample.id(number), isLink: false, name: Sample.split(name, max: 30), meta: meta,
                               style: style, tooltip: several ? "Copy the files again" : "Copy the file again")
    }

    static let mixMaster = link(1, "mix-master-v3.wav", "212 MB · 13 days left")
    static let teaser = file(2, "teaser (Email).mp4", "14.4 MB · Email · Oct 1")
    static let drone = link(3, "drone-flight-02.mp4", "1.7 GB · 6 days left")
    static let reportFile = file(4, "report (Discord).mp4", "18.8 MB · Discord · today")
    static let sitePlans = link(5, "site-plans.pdf", "48 MB · expires tomorrow", style: .soon)

    static let threeRows = [mixMaster, teaser, drone]

    static func eightRows(first: PanelContent.RecentRow = reportFile) -> [PanelContent.RecentRow] {
        [first,
         file(6, "03.10.2026:18.00", "6 files · 2.2 MB · Instagram · yesterday", several: true),
         mixMaster, teaser,
         link(7, "3 files", "640 MB · 10 days left"),
         drone,
         link(8, "Holiday 2026.zip", "4.2 GB · 3 days left"),
         sitePlans]
    }

    static func recent(_ rows: [PanelContent.RecentRow], empty: String = "Links and files you make stay here for 14 days.") -> PanelContent.Recent {
        PanelContent.Recent(rows: rows, emptyText: empty)
    }

    // The Tools section's rows.

    static func sendTool(email: String = Sample.email, isEditing: Bool = false, error: String? = nil,
                         isBusy: Bool = false) -> PanelContent.ToolRow {
        PanelContent.ToolRow(tool: .send, isOn: true, isBusy: isBusy, status: "", statusStyle: .tertiary,
                             statusOpensPresets: false,
                             sender: .init(email: email.isEmpty ? "Add your email" : email, isPlaceholder: email.isEmpty,
                                           isEditing: isEditing, error: error),
                             note: nil)
    }

    static func compressTool(isBusy: Bool = false) -> PanelContent.ToolRow {
        PanelContent.ToolRow(tool: .compress, isOn: true, isBusy: isBusy, status: "3 presets  ›", statusStyle: .secondary,
                             statusOpensPresets: true, sender: nil, note: nil)
    }

    static let windowsTool = PanelContent.ToolRow(tool: .windows, isOn: true, isBusy: false, status: "⌘§ is on",
                                                  statusStyle: .secondary, statusOpensPresets: false, sender: nil, note: nil)

    static func off(_ tool: Tool) -> PanelContent.ToolRow {
        PanelContent.ToolRow(tool: tool, isOn: false, isBusy: false, status: "Off", statusStyle: .tertiary,
                             statusOpensPresets: false, sender: nil, note: nil)
    }

    static func paused(_ tool: Tool) -> PanelContent.ToolRow {
        PanelContent.ToolRow(tool: tool, isOn: true, isBusy: false, status: "Paused", statusStyle: .warning,
                             statusOpensPresets: false, sender: nil,
                             note: .init(text: "The old \(tool.name) app is still running.", actionLabel: "Quit It"))
    }

    static let needsAccessibility = PanelContent.ToolRow(
        tool: .windows, isOn: true, isBusy: false, status: "Needs Accessibility", statusStyle: .warning,
        statusOpensPresets: false, sender: nil,
        note: .init(text: "⌘§ and the ⌘⇥ counts are off until it’s allowed.", actionLabel: "Open Settings"))

    static let presetRows = [PanelContent.PresetRow(id: "discord", name: "Discord", hint: "Up to 20 MB"),
                             PanelContent.PresetRow(id: "instagram", name: "Instagram", hint: "1080p · 1080 px wide"),
                             PanelContent.PresetRow(id: "email", name: "Email", hint: "Up to 15 MB")]

    /// With two of the user's own at the end.
    static func sixRows(asking: Bool = false) -> [PanelContent.PresetRow] {
        [PanelContent.PresetRow(id: "discord", name: "Discord", hint: "Up to 20 MB", canMoveDown: true),
         PanelContent.PresetRow(id: "instagram", name: "Instagram", hint: "1080p · 1080 px wide", canMoveUp: true, canMoveDown: true),
         PanelContent.PresetRow(id: "kept-1", name: "Client", hint: "Up to 50 MB · 2048 px", isKept: true, canMoveUp: true, canMoveDown: true),
         PanelContent.PresetRow(id: "email", name: "Email", hint: "Up to 15 MB", canMoveUp: true, canMoveDown: true),
         PanelContent.PresetRow(id: "kept-2", name: "Archive", hint: "1080p", isKept: true, canMoveUp: true, isAsking: asking)]
    }

    static func content(level: PanelContent.Level = .main, ready: PanelContent.Ready? = nil,
                        activity: [PanelContent.ActivityRow] = [],
                        recent: PanelContent.Recent? = recent(threeRows),
                        tools: [PanelContent.ToolRow] = [sendTool(), compressTool(), windowsTool],
                        quit: String? = nil, presets: [PanelContent.PresetRow] = presetRows,
                        code: PanelContent.Code? = nil) -> PanelContent {
        PanelContent(level: level, ready: ready, activity: activity, recent: recent, tools: tools,
                     launchAtLogin: true, quitConfirmation: quit, presets: presets, code: code)
    }

    /// report.mov, 46 % uploaded: the spec sheet's Activity row.
    static let uploading = PanelContent.ActivityRow(id: Sample.id(101), mark: .send, name: SplitName(head: "report.mov"),
                                                    fraction: 1.1 / 2.4, isMuted: false,
                                                    status: "1.1 GB of 2.4 GB · a few sec left", isFailed: false)

    static let panel: [GalleryState] = [
        panel("panel-spec", "The spec sheet’s figure: an upload running, BetterTab waiting for Accessibility.",
              content(activity: [uploading], recent: recent([reportFile, mixMaster, sitePlans]),
                      tools: [sendTool(isBusy: true), compressTool(), needsAccessibility])),
        panel("panel-default", "Nothing running: Recent, Tools, the footer.", content()),
        panel("panel-history", "Eight rows in Recent: it scrolls past 228 pt. One is “✓ File copied”, one expires tomorrow.",
              content(recent: recent(eightRows(first: file(4, "report (Discord).mp4", "✓ File copied", style: .confirmed))))),
        panel("panel-empty", "Nothing in Recent yet.", content(recent: recent([]))),
        panel("panel-only-send", "Only quickUschovna on.",
              content(recent: recent([mixMaster, drone], empty: "Links you send stay here for 14 days."),
                      tools: [sendTool(), off(.compress), off(.windows)])),
        panel("panel-only-compress", "Only Compressor on.",
              content(recent: recent([teaser], empty: "Files you compress stay here for 14 days."),
                      tools: [off(.send), compressTool(), off(.windows)])),
        panel("panel-only-windows", "Only BetterTab on: Tools and the footer.",
              content(recent: nil, tools: [off(.send), off(.compress), windowsTool])),
        panel("panel-paused", "Both old apps still running: Paused, with Quit It.",
              content(tools: [paused(.send), compressTool(), paused(.windows)])),
        panel("panel-no-email", "No sender address yet.", content(tools: [sendTool(email: ""), compressTool(), windowsTool])),
        panel("panel-editing", "The sender address, being edited in place.", draft: Sample.email,
              content(tools: [sendTool(isEditing: true), compressTool(), windowsTool])),
        panel("panel-editing-error", "An address that doesn’t look like one.", draft: "jana.novak@",
              content(tools: [sendTool(isEditing: true, error: Sample.badEmail), compressTool(), windowsTool])),
        panel("panel-failed-waiting", "A failed upload with Try Again, a compression reading its file, and a job waiting.",
              content(activity: [
                  PanelContent.ActivityRow(id: Sample.id(102), mark: .send, name: SplitName(head: "report.mov"), fraction: 0.25,
                                           isMuted: true, status: "Úschovna isn’t answering", isFailed: true),
                  PanelContent.ActivityRow(id: Sample.id(103), mark: .compress, name: SplitName(head: "IMG_2041.heic"), fraction: 0,
                                           isMuted: true, status: "Reading “report.mov”…", isFailed: false),
                  PanelContent.ActivityRow(id: Sample.id(104), mark: .send, name: SplitName(head: "b-roll.mov"), fraction: nil,
                                           isMuted: false, status: "Waiting · 1.2 GB", isFailed: false),
              ], tools: [sendTool(isBusy: true), compressTool(isBusy: true), windowsTool])),
        panel("panel-compressing", "A compression running.",
              content(activity: [
                  PanelContent.ActivityRow(id: Sample.id(105), mark: .compress, name: SplitName(head: "report.mov"), fraction: 0.625,
                                           isMuted: false, status: "Compressing for Discord · a few sec left", isFailed: false),
              ], tools: [sendTool(), compressTool(isBusy: true), windowsTool])),
        panel("panel-converting", "A conversion running, another waiting, and one in Recent.",
              content(activity: [
                  PanelContent.ActivityRow(id: Sample.id(115), mark: .compress, name: SplitName(head: "7 files"), fraction: 0.4,
                                           isMuted: false, status: "Converting to JPG and MP4 · 25 sec left", isFailed: false),
                  PanelContent.ActivityRow(id: Sample.id(116), mark: .compress, name: SplitName(head: "IMG_2041.heic"), fraction: nil,
                                           isMuted: false, status: "Waiting · to JPG", isFailed: false),
              ], recent: recent([file(117, "IMG_2040.jpg", "5.2 MB · Converted · today"), mixMaster]),
              tools: [sendTool(), compressTool(isBusy: true), windowsTool])),
        panel("panel-long", "A very long name, in Activity and in Recent.",
              content(activity: [
                  PanelContent.ActivityRow(id: Sample.id(106), mark: .send, name: Sample.split(Sample.longName, max: 30), fraction: 0.25,
                                           isMuted: false, status: "800 MB of 3.2 GB · 10 sec left", isFailed: false),
              ], recent: recent([link(9, Sample.longName, "3.2 GB · 14 days left"), mixMaster]))),
        panel("panel-ready", "Ready to send: what ⌥-drops have collected.",
              content(ready: PanelContent.Ready(name: SplitName(head: "2 files"), size: "2.4 GB"))),
        panel("panel-quit", "Quit asked while a job runs: the last row asks first, in place.",
              content(activity: [uploading], tools: [sendTool(isBusy: true), compressTool(), windowsTool],
                      quit: "report.mov hasn’t finished uploading.")),
        panel("panel-presets", "One level down from Compressor’s row: the presets.", content(level: .presets)),
        panel("panel-presets-own", "With two of the user’s own, the pointer over one: its arrows, and its ×.", hovering: "kept-1",
              content(level: .presets, presets: sixRows())),
        panel("panel-presets-first", "The pointer over a shipped one at the top: it only moves down.", hovering: "discord",
              content(level: .presets, presets: sixRows())),
        panel("panel-presets-delete", "Its × asks first.", content(level: .presets, presets: sixRows(asking: true))),
        panel("panel-recent-hover", "The pointer over a link in Recent: its QR button, beside ↗.", hovering: Sample.id(1).uuidString, content()),
        panel("panel-code", "One level down from a link in Recent: its QR code.",
              content(level: .code, code: PanelContent.Code(text: "https://www.uschovna.cz/zasilka/A1B2C3D4E5F6G7H8-Q2W",
                                                            name: SplitName(head: "mix-master-v3.wav"), expires: "Expires Oct 18"))),
    ]
}
#endif
