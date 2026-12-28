#if DEBUG
import AppKit
import CoreImage
import SwiftUI

/// Clicks through the surfaces' controls and checks that each one reports what it should.
/// `--render-gallery <dir> --check-interactions` runs it after the render and writes
/// `interactions.txt` beside the PNGs.
///
/// Each surface is put in a panel like the app's own (borderless, non-activating, never key, the
/// app never active) that is ordered in far off every screen, so nothing shows and nothing takes
/// the keyboard. The clicks are mouse events sent to that window at the design's coordinates for
/// each control, in points from the surface's top-left corner, so a control that isn't where the
/// design has it fails here too. What this can't reach: hover, typing, and a pop-up's menu on
/// screen (the menu is built and its items are chosen, but never shown).
enum GalleryInteractionCheck {
    static func run() -> (report: String, failures: Int) {
        var check = Check()
        panel(&check)
        bubbles(&check)
        custom(&check)
        dragging(&check)
        codes(&check)
        let summary = check.failures == 0 ? "All \(check.count) checks passed." : "\(check.failures) of \(check.count) checks FAILED."
        return (check.lines.joined(separator: "\n") + "\n" + summary + "\n", check.failures)
    }

    // MARK: The panel

    private static func panel(_ check: inout Check) {
        let actions = RecordingActions()
        let tools = [
            PanelContent.ToolRow(tool: .send, isOn: true, isBusy: false, status: "", statusStyle: .tertiary,
                                 statusOpensPresets: false,
                                 sender: .init(email: "jana.novak@email.cz", isPlaceholder: false, isEditing: false, error: nil),
                                 note: nil),
            PanelContent.ToolRow(tool: .compress, isOn: true, isBusy: false, status: "3 presets  ›", statusStyle: .secondary,
                                 statusOpensPresets: true, sender: nil, note: nil),
            PanelContent.ToolRow(tool: .windows, isOn: true, isBusy: false, status: "Needs Accessibility",
                                 statusStyle: .warning, statusOpensPresets: false, sender: nil,
                                 note: .init(text: "⌘§ and the ⌘⇥ counts are off until it’s allowed.", actionLabel: "Open Settings")),
        ]
        let failed = id(102), waiting = id(104), file = id(4), link = id(1)
        var content = PanelContent(
            level: .main,
            ready: .init(name: SplitName(head: "2 files"), size: "2.4 GB"),
            activity: [
                .init(id: failed, mark: .send, name: SplitName(head: "report.mov"), fraction: 0.25, isMuted: true,
                      status: "Úschovna isn’t answering", isFailed: true),
                .init(id: waiting, mark: .send, name: SplitName(head: "b-roll.mov"), fraction: nil, isMuted: false,
                      status: "Waiting · 1.2 GB", isFailed: false),
            ],
            recent: .init(rows: [
                .init(id: file, isLink: false, name: SplitName(head: "report (Discord).mp4"), meta: "9.6 MB · Discord · today",
                      style: .normal, tooltip: "Copy the file again"),
                .init(id: link, isLink: true, name: SplitName(head: "mix-master-v3.wav"), meta: "212 MB · 13 days left",
                      style: .normal, tooltip: "Copy the link again"),
            ], emptyText: ""),
            tools: tools, launchAtLogin: true, quitConfirmation: nil, presets: [])

        // Ready to send 6…94, Activity 94…231, Recent 231…339, Tools 339…516, footer 516…624.
        var stage = Stage(PanelView(content: content, actions: actions))
        check.expect("panel: every section, 624 pt tall", stage.surfaceHeight == 624, "height \(stage.surfaceHeight)")
        check.click("panel: × on Ready to send", stage, actions, at: (275, 41), expects: ["clearCollected"])
        check.click("panel: Send", stage, actions, at: (257, 67), expects: ["sendCollected"])
        check.click("panel: × on the failed job", stage, actions, at: (275, 130), expects: ["cancelJob \(failed)"])
        check.click("panel: Try Again", stage, actions, at: (262, 159.5), expects: ["retry"])
        check.click("panel: × on the waiting job", stage, actions, at: (275, 188), expects: ["cancelJob \(waiting)"])
        check.click("panel: a Recent file row", stage, actions, at: (100, 271), expects: ["copyRecent \(file)"])
        check.click("panel: its magnifier", stage, actions, at: (276, 271.5), expects: ["openRecent \(file)"])
        check.click("panel: a Recent link row", stage, actions, at: (100, 310), expects: ["copyRecent \(link)"])
        check.click("panel: its ↗", stage, actions, at: (276, 310.5), expects: ["openRecent \(link)"])
        check.click("panel: quickUschovna’s switch", stage, actions, at: (275, 376), expects: ["setTool send false"])
        check.click("panel: the sender address", stage, actions, at: (120, 400), expects: ["startEditingEmail"])
        check.click("panel: “3 presets ›”", stage, actions, at: (225, 434), expects: ["showPresets"])
        check.click("panel: Compressor’s switch", stage, actions, at: (275, 434), expects: ["setTool compress false"])
        check.click("panel: BetterTab’s switch", stage, actions, at: (275, 466), expects: ["setTool windows false"])
        check.click("panel: Open Settings", stage, actions, at: (249, 494), expects: ["toolNoteAction windows"])
        check.click("panel: Launch at Login", stage, actions, at: (100, 539), expects: ["toggleLaunchAtLogin"])
        check.click("panel: Check for Updates…", stage, actions, at: (100, 567), expects: ["checkForUpdates"])
        check.click("panel: Quit Essentials", stage, actions, at: (100, 604), expects: ["quitClicked"])
        check.click("panel: the shadow’s room, beside the surface", stage, actions, at: (-20, 300), expects: [])
        stage.close()

        // A tool that's working: its switch doesn't turn.
        content.tools[0].isBusy = true
        stage = Stage(PanelView(content: content, actions: actions))
        check.click("panel: a busy tool’s switch", stage, actions, at: (275, 376), expects: [])
        stage.close()

        // "Quit while working?": Recent 6…114, Tools 114…291, the footer's rows 300…356, then the
        // question in place of Quit, with its buttons at 410…434.
        content.tools[0].isBusy = false
        content.ready = nil
        content.activity = []
        content.quitConfirmation = "report.mov hasn’t finished uploading."
        stage = Stage(PanelView(content: content, actions: actions))
        check.click("panel: Cancel under “Quit while working?”", stage, actions, at: (193, 422), expects: ["cancelQuit"])
        check.click("panel: Quit under it", stage, actions, at: (258, 422), expects: ["quitNow"])
        stage.close()

        content.level = .presets
        stage = Stage(PanelView(content: content, actions: actions))
        check.click("presets level: ‹ Compressor", stage, actions, at: (100, 20), expects: ["showMainPanel"])
        stage.close()

        // The rows are 28 pt apart from 62, and the pointed-at one has its buttons at its right.
        content.presets = [
            .init(id: "discord", name: "Discord", hint: "Up to 20 MB", canMoveDown: true),
            .init(id: "kept-1", name: "Client", hint: "Up to 50 MB", isKept: true, canMoveUp: true),
        ]
        stage = Stage(PanelView(content: content, actions: actions).environment(\.showsRowHovered, "kept-1"))
        check.click("presets level: × on the user’s own", stage, actions, at: (236, 104), expects: ["askToDeletePreset kept-1"])
        check.click("presets level: ˄", stage, actions, at: (258, 104), expects: ["movePreset kept-1 -1"])
        check.click("presets level: ˅ on the last one is dimmed", stage, actions, at: (280, 104), expects: [])
        stage.close()
        stage = Stage(PanelView(content: content, actions: actions).environment(\.showsRowHovered, "discord"))
        check.click("presets level: ˅", stage, actions, at: (280, 76), expects: ["movePreset discord 1"])
        check.click("presets level: a shipped one has no ×", stage, actions, at: (236, 76), expects: [])
        stage.close()
        content.presets[1].isAsking = true
        stage = Stage(PanelView(content: content, actions: actions))
        check.click("presets level: Cancel", stage, actions, at: (258, 104), expects: ["keepAskedPreset"])
        check.click("presets level: where the × was, for a double click", stage, actions, at: (236, 104), expects: ["keepAskedPreset"])
        check.click("presets level: Delete", stage, actions, at: (190, 104), expects: ["deletePreset kept-1"])
        stage.close()

        content.level = .main
        stage = Stage(PanelView(content: content, actions: actions).environment(\.showsRowHovered, link.uuidString))
        check.click("panel: a pointed-at link’s QR button", stage, actions, at: (252, 85.5), expects: ["showCode \(link)"])
        check.click("panel: and its ↗ beside it", stage, actions, at: (276, 85.5), expects: ["openRecent \(link)"])
        check.click("panel: and the row itself", stage, actions, at: (200, 85.5), expects: ["copyRecent \(link)"])
        stage.close()
        content.level = .code
        content.code = .init(text: "https://www.uschovna.cz/zasilka/A1B2/", name: SplitName(head: "mix-master-v3.wav"), expires: "Expires Oct 18")
        stage = Stage(PanelView(content: content, actions: actions))
        check.click("code level: ‹ Recent", stage, actions, at: (100, 20), expects: ["showMainPanel"])
        stage.close()

        content.level = .main
        content.tools[0].sender?.isEditing = true
        stage = Stage(PanelView(content: content, actions: actions))
        check.expect("panel: the sender address being edited is a text field", stage.textFields.count == 1,
                     "\(stage.textFields.count) fields")
        stage.close()
    }

    // MARK: Bubbles

    private static func bubbles(_ check: inout Check) {
        let actions = RecordingActions()
        var stage = Stage(BubbleView(content: .linkCopied(name: SplitName(head: "report.mov"), size: "2.4 GB", expires: "Expires Oct 18"),
                                     actions: actions))
        check.click("bubble: anywhere on “Link copied”", stage, actions, at: (150, 35), expects: ["bubbleClicked"])
        stage.close()

        stage = Stage(BubbleView(content: .wontFit(title: "talk.mov won’t fit in 20 MB", line: "Even at the lowest quality it’s about 27 MB.", sendLabel: "Send as Link"),
                                 actions: actions))
        check.click("bubble: Send as Link", stage, actions, at: (100, 79), expects: ["sendInstead"])
        check.click("bubble: Not Now, under “won’t fit”", stage, actions, at: (196, 79), expects: ["dontSendInstead"])
        stage.close()

        stage = Stage(BubbleView(content: .notAnswering(name: SplitName(head: "report.mov")), actions: actions))
        check.click("bubble: Try Again", stage, actions, at: (93, 65), expects: ["retry"])
        check.click("bubble: beside Try Again", stage, actions, at: (200, 65), expects: ["bubbleClicked"])
        stage.close()

        stage = Stage(BubbleView(content: .readyToSend(name: SplitName(head: "2 files"), size: "2.4 GB"), actions: actions))
        check.click("bubble: Send", stage, actions, at: (80, 80), expects: ["sendCollected"])
        check.click("bubble: Clear", stage, actions, at: (142, 80), expects: ["clearCollected"])
        stage.close()

        stage = Stage(BubbleView(content: .oldApps(title: "quickUschovna and BetterTab are still running",
                                                   body: "Both are built into Essentials now. Left running, they’d handle the same drops and ⌘§ a second time.",
                                                   note: "Quitting also stops them opening at login.", quitLabel: "Quit Both"),
                                 actions: actions))
        check.expect("bubble: old apps, 163 pt tall", stage.surfaceHeight == 163, "height \(stage.surfaceHeight)")
        check.click("bubble: Quit Both", stage, actions, at: (93, 139), expects: ["quitOldApps"])
        check.click("bubble: Not Now", stage, actions, at: (177, 139), expects: ["keepOldApps"])
        stage.close()

        stage = Stage(BubbleView(content: .email(hint: "Press Return to send report.mov.", isError: false), actions: actions))
        check.expect("bubble: the email bubble has a text field", stage.textFields.count == 1, "\(stage.textFields.count) fields")
        stage.close()
    }

    // MARK: Custom compression

    private static func custom(_ check: inout Check) {
        let actions = RecordingActions()
        let content = CustomContent(name: SplitName(head: "2 files"), size: " · 2.4 GB", showsVideo: true, showsPhotos: true,
                                    estimate: "About 432.3 MB", from: " · from 2.4 GB", saving: "−82 %", fraction: 0.18,
                                    destination: "2 files, into a new folder", canSend: true, actionLabel: "Compress")
        // Header 6…55, Video 55…244, Photos 244…377, the estimate 386…436, Then send 436…464,
        // the buttons 473…509.
        let stage = Stage(CustomCompressionView(content: content, actions: actions))
        var settings: CustomSettings { actions.customSettings }
        check.expect("custom: both sections, 515 pt tall", stage.surfaceHeight == 515, "height \(stage.surfaceHeight)")

        stage.click(257, 174)
        check.expect("custom: Codec › HEVC", settings.compress.video.codec == .hevc, "\(settings.compress.video.codec)")
        stage.click(205, 174)
        check.expect("custom: Codec › H.264", settings.compress.video.codec == .h264, "\(settings.compress.video.codec)")

        // The slider's five steps are 17 pt apart, from 8 pt inside its left end at x 161.7.
        stage.click(237.7, 146)
        check.expect("custom: video Quality, a click at Better", settings.compress.video.quality == 5, "\(settings.compress.video.quality)")
        stage.click(169.7, 146)
        check.expect("custom: video Quality, a click at Smaller", settings.compress.video.quality == 1, "\(settings.compress.video.quality)")
        stage.drag(from: (169.7, 146), to: (220.7, 146))
        check.expect("custom: video Quality, dragged to the fourth step", settings.compress.video.quality == 4, "\(settings.compress.video.quality)")

        stage.click(237.7, 335)
        check.expect("custom: photo Quality", settings.compress.photo.quality == 5, "\(settings.compress.photo.quality)")
        stage.click(215, 307)
        check.expect("custom: Format › HEIC", settings.compress.photo.format == .heic, "\(settings.compress.photo.format)")
        stage.click(260, 307)
        check.expect("custom: Format › PNG", settings.compress.photo.format == .png, "\(settings.compress.photo.format)")
        stage.click(169.7, 335)
        check.expect("custom: photo Quality is dimmed for PNG and doesn’t move", settings.compress.photo.quality == 5,
                     "\(settings.compress.photo.quality)")

        stage.click(271, 363)
        check.expect("custom: Keep location", settings.compress.photo.keepLocation, "\(settings.compress.photo.keepLocation)")
        stage.click(271, 450)
        check.expect("custom: Then send with quickUschovna", settings.thenSend, "\(settings.thenSend)")

        // The pop-up buttons, top to bottom: each is the view a click at its place reaches, and
        // its menu lists the choices with the current one ticked. Choosing another writes it.
        let popUps = stage.popUps
        check.expect("custom: five pop-up buttons", popUps.count == 5, "\(popUps.count)")
        if popUps.count == 5 {
            let expected: [(String, [String], Int, CGFloat)] = [
                ("Size limit", VideoSettings.SizeLimit.choices.map(\.label), 0, 90),
                ("Resolution", VideoSettings.Resolution.choices.map(\.label), 2, 118),
                ("Frame rate", VideoSettings.FrameRate.choices.map(\.label), 0, 202),
                ("Audio", VideoSettings.Audio.allCases.map(\.label), 0, 230),
                ("Longest side", PhotoSettings.LongestSide.choices.map(\.label), 2, 279),
            ]
            for (popUp, (title, labels, ticked, y)) in zip(popUps, expected) {
                let menu = popUp.makeMenu()
                let isTicked = menu.items.indices.contains(ticked) && menu.items[ticked].state == .on
                    && menu.items.filter { $0.state == .on }.count == 1
                check.expect("custom: \(title)’s menu", popUp.title == title && menu.items.map(\.title) == labels && isTicked,
                             "\(popUp.title): \(menu.items.map(\.title)), ticked \(menu.items.firstIndex { $0.state == .on } ?? -1)")
                check.expect("custom: a click on \(title) reaches its pop-up button", stage.view(at: (260, y)) === popUp,
                             "\(String(describing: stage.view(at: (260, y))))")
                menu.performActionForItem(at: 1)
            }
            stage.settle()
            let video = settings.compress.video, photo = settings.compress.photo
            check.expect("custom: choosing from the menus writes the settings",
                         video.sizeLimit == .megabytes(10) && video.resolution == .p2160 && video.frameRate == .fps60
                             && video.audio == .mono && photo.longestSide == .px4096,
                         "\(video) \(photo)")
            check.expect("custom: the pop-up buttons show the new choices", stage.popUps.map(\.selectedIndex) == [1, 1, 1, 1, 1],
                         "\(stage.popUps.map(\.selectedIndex))")
        }

        check.click("custom: Keep as Preset", stage, actions, at: (245, 20), expects: ["startNamingPreset"])
        check.click("custom: Cancel", stage, actions, at: (160, 491), expects: ["cancelCustomCompression"])
        check.click("custom: Compress", stage, actions, at: (242, 491), expects: ["startCustomCompression"])
        stage.close()

        var naming = content
        naming.keeping = .naming(error: nil)
        let named = Stage(CustomCompressionView(content: naming, actions: actions))
        check.expect("custom: naming has a text field", named.textFields.count == 1, "\(named.textFields.count) fields")
        check.expect("custom: naming leaves the height alone", named.surfaceHeight == 515, "height \(named.surfaceHeight)")
        check.click("custom: Cancel beside the name", named, actions, at: (190, 491), expects: ["stopNamingPreset"])
        check.click("custom: Keep", named, actions, at: (260, 491), expects: ["keepPreset"])
        named.close()
    }

    // MARK: Dragging files out

    /// The bubble and a Recent row hand their files over as a drag, and a press that doesn't move is
    /// still a click. The drag itself is stopped at the last step: only a real mouse can make one.
    private static func dragging(_ check: inout Check) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "essentials-drag-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = ["one (Discord).mp4", "two (Discord).mp4"].map { folder.appending(path: $0) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files { try? Data("x".utf8).write(to: file) }
        let gone = folder.appending(path: "gone (Discord).mp4")

        let actions = RecordingActions()
        var stage = Stage(BubbleView(content: .fileCopied(title: "Files copied", name: SplitName(head: "3 files"), size: "2 MB", line: "−88 % · from 18 MB",
                                                          place: "", files: files + [gone]), actions: actions))
        check.click("bubble: anywhere on “Files copied”", stage, actions, at: (150, 35), expects: ["bubbleClicked"])
        check.click("bubble: its very edge", stage, actions, at: (3, 60), expects: ["bubbleClicked"])
        check.drag("bubble: dragging it takes out the files that are there", stage, actions, from: (150, 35), to: (150, 90), expects: files)
        stage.close()
        stage = Stage(BubbleView(content: .fileCopied(title: "File copied", name: SplitName(head: "gone"), size: "2 MB", line: "", place: "", files: [gone]),
                                 actions: actions))
        check.drag("bubble: nothing to drag once the file is gone", stage, actions, from: (150, 35), to: (150, 90), expects: [])
        stage.close()

        let row = id(4)
        let content = PanelContent(level: .main, ready: nil, activity: [],
                                   recent: .init(rows: [.init(id: row, isLink: false, name: SplitName(head: "2 files"), meta: "2 MB", style: .normal,
                                                              tooltip: "", files: files)], emptyText: ""),
                                   tools: [], launchAtLogin: true, quitConfirmation: nil, presets: [])
        stage = Stage(PanelView(content: content, actions: actions))
        check.click("panel: a file row that can be dragged still copies", stage, actions, at: (100, 46), expects: ["copyRecent \(row)"])
        check.click("panel: and its magnifier still shows it", stage, actions, at: (276, 46.5), expects: ["openRecent \(row)"])
        check.drag("panel: dragging the row takes out its files", stage, actions, from: (100, 46), to: (60, 60), expects: files)
        stage.close()
    }

    // MARK: QR codes

    /// The code, as it's drawn on its card, read back by the system's own reader.
    private static func codes(_ check: inout Check) {
        for text in ["https://www.uschovna.cz/zasilka/A1B2C3D4E5F6G7H8-Q2W/", "https://www.uschovna.cz/zasilka/" + String(repeating: "AB12-", count: 24)] {
            for scheme in [ColorScheme.light, .dark] {
                let renderer = ImageRenderer(content: QRCodeCard(text: text).environment(\.displayScale, 2).environment(\.colorScheme, scheme)
                    .padding(20).background(scheme == .dark ? Color.black : .gray))
                renderer.scale = 2
                let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
                let read = renderer.cgImage.map { detector?.features(in: CIImage(cgImage: $0)).compactMap { ($0 as? CIQRCodeFeature)?.messageString } ?? [] }
                check.expect("code: \(text.count) characters read back, \(scheme == .dark ? "dark" : "light")", read == [text], "\(read ?? [])")
            }
        }
    }

    private static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number)) ?? UUID()
    }
}

/// What's been checked, and how it went.
private struct Check {
    var lines: [String] = []
    var count = 0
    var failures = 0

    mutating func expect(_ name: String, _ passed: Bool, _ got: @autoclosure () -> String) {
        count += 1
        if passed {
            lines.append("ok    \(name)")
        } else {
            failures += 1
            lines.append("FAIL  \(name): got \(got())")
        }
    }

    /// A drag from a point of the surface, and exactly the files it should have started with (none:
    /// no drag at all). It's played up to where AppKit would take over, and then over.
    mutating func drag(_ name: String, _ stage: Stage, _ actions: RecordingActions, from: (CGFloat, CGFloat), to: (CGFloat, CGFloat),
                       expects files: [URL]) {
        actions.calls = []
        var started: [URL] = []
        for source in stage.dragSources {
            source.begin = { view, items, _ in
                started += items.compactMap { $0.item as? URL }
                view.finish()
            }
        }
        stage.drag(from: from, to: to)
        let calls = files.isEmpty ? [] : ["setDraggingOut true", "setDraggingOut false"]
        expect(name, started.map(\.path) == files.map(\.path) && actions.calls == calls, "\(started.map(\.lastPathComponent)), \(actions.calls)")
    }

    /// A click at a point of the surface, and exactly the calls it should have made.
    mutating func click(_ name: String, _ stage: Stage, _ actions: RecordingActions, at point: (CGFloat, CGFloat),
                        expects calls: [String]) {
        actions.calls = []
        stage.click(point.0, point.1)
        expect(name, actions.calls == calls, "\(actions.calls)")
    }
}

/// A surface in a window like the app's own, ordered in where no screen is.
private final class Stage {
    private let window: NSPanel
    private let host: NSView

    init(_ surface: some View) {
        let host = FirstMouseHostingView(rootView: AnyView(surface
            .environment(\.surfaceBackdrop, .flat)
            .environment(\.playsSurfaceEntrance, false)))
        let size = host.fittingSize
        window = NSPanel(contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.contentView = host
        self.host = host
        window.orderFrontRegardless()
        settle()
    }

    /// The surface's height: the window's, less the shadow's room.
    var surfaceHeight: CGFloat {
        window.frame.height - SurfaceMetrics.shadowInsets.top - SurfaceMetrics.shadowInsets.bottom
    }

    var textFields: [NSTextField] { descendants(of: host) }

    var dragSources: [FileDragView] { descendants(of: host) }

    /// The pop-up buttons' AppKit halves, top to bottom.
    var popUps: [PopUpAnchorView] {
        descendants(of: host).sorted { (a: PopUpAnchorView, b: PopUpAnchorView) in
            a.convert(a.bounds, to: nil).midY > b.convert(b.bounds, to: nil).midY
        }
    }

    /// The view a click at a point of the surface would go to. (`hitTest` takes its point in the
    /// superview's coordinates.)
    func view(at point: (CGFloat, CGFloat)) -> NSView? {
        let inWindow = windowPoint(point.0, point.1)
        return host.hitTest(host.superview?.convert(inWindow, from: nil) ?? inWindow)
    }

    func click(_ x: CGFloat, _ y: CGFloat) {
        send(.leftMouseDown, x, y)
        send(.leftMouseUp, x, y)
        settle()
    }

    func drag(from: (CGFloat, CGFloat), to: (CGFloat, CGFloat)) {
        send(.leftMouseDown, from.0, from.1)
        for step in 1...4 {
            let t = CGFloat(step) / 4
            send(.leftMouseDragged, from.0 + (to.0 - from.0) * t, from.1 + (to.1 - from.1) * t)
        }
        send(.leftMouseUp, to.0, to.1)
        settle()
    }

    /// Lets SwiftUI act on what was sent, and redraw.
    func settle() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }

    func close() {
        window.orderOut(nil)
        window.contentView = nil
    }

    /// A point of the surface, from its top-left corner, in the window's coordinates.
    private func windowPoint(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: SurfaceMetrics.shadowInsets.leading + x, y: window.frame.height - SurfaceMetrics.shadowInsets.top - y)
    }

    private func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        guard let event = NSEvent.mouseEvent(with: type, location: windowPoint(x, y), modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) else { return }
        window.sendEvent(event)
    }

    private func descendants<V: NSView>(of view: NSView) -> [V] {
        view.subviews.flatMap { subview in ([subview as? V].compactMap { $0 }) + descendants(of: subview) }
    }
}

/// As the app's surface windows host their views: the first click acts, though the window isn't key.
private final class FirstMouseHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A `SurfaceActions` that writes down what it's asked.
private final class RecordingActions: SurfaceActions {
    var calls: [String] = []
    var emailDraft = ""
    var customSettings = CustomSettings()

    func bubbleClicked() { calls.append("bubbleClicked") }
    func setBubbleHovered(_ hovered: Bool) {}
    func submitBubbleEmail() { calls.append("submitBubbleEmail") }
    func retry() { calls.append("retry") }
    func sendCollected() { calls.append("sendCollected") }
    func clearCollected() { calls.append("clearCollected") }
    func quitOldApps() { calls.append("quitOldApps") }
    func keepOldApps() { calls.append("keepOldApps") }
    func cancelJob(_ id: UUID) { calls.append("cancelJob \(id)") }
    func copyRecent(_ id: UUID) { calls.append("copyRecent \(id)") }
    func openRecent(_ id: UUID) { calls.append("openRecent \(id)") }
    func setTool(_ tool: Tool, on: Bool) { calls.append("setTool \(tool.rawValue) \(on)") }
    func toolNoteAction(_ tool: Tool) { calls.append("toolNoteAction \(tool.rawValue)") }
    func startEditingEmail() { calls.append("startEditingEmail") }
    func commitPanelEmail() { calls.append("commitPanelEmail") }
    func endEditingEmail() { calls.append("endEditingEmail") }
    func showPresets() { calls.append("showPresets") }
    func showMainPanel() { calls.append("showMainPanel") }
    func toggleLaunchAtLogin() { calls.append("toggleLaunchAtLogin") }
    func checkForUpdates() { calls.append("checkForUpdates") }
    func quitClicked() { calls.append("quitClicked") }
    func cancelQuit() { calls.append("cancelQuit") }
    func quitNow() { calls.append("quitNow") }
    func startCustomCompression() { calls.append("startCustomCompression") }
    func cancelCustomCompression() { calls.append("cancelCustomCompression") }
    var presetNameDraft = ""
    func sendInstead() { calls.append("sendInstead") }
    func dontSendInstead() { calls.append("dontSendInstead") }
    func setDraggingOut(_ dragging: Bool) { calls.append("setDraggingOut \(dragging)") }
    func setRecentHovered(_ id: UUID, _ hovered: Bool) {}
    func showCode(_ id: UUID) { calls.append("showCode \(id)") }
    func movePreset(_ id: String, by offset: Int) { calls.append("movePreset \(id) \(offset)") }
    func askToDeletePreset(_ id: String) { calls.append("askToDeletePreset \(id)") }
    func keepAskedPreset() { calls.append("keepAskedPreset") }
    func deletePreset(_ id: String) { calls.append("deletePreset \(id)") }
    func startNamingPreset() { calls.append("startNamingPreset") }
    func keepPreset() { calls.append("keepPreset") }
    func stopNamingPreset() { calls.append("stopNamingPreset") }
}
#endif
