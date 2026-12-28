#if DEBUG
import AppKit
import os

/// Drives a Debug build from outside, for playing the design's scenarios without a mouse: post the
/// distributed notification `com.luksanss.Essentials.debug` with the command as its object and the
/// arguments under `args` in its user info. `scripts/debug-control.swift` posts them; with
/// `--pid <pid>` it posts `com.luksanss.Essentials.debug.<pid>` instead, which only that copy of
/// the app hears. It listens only in a simulated run (`--simulate`) or with `--debug-control`
/// (`AppDelegate`).
///
/// **A drag** (the model's side of it; a real drag can only be made by hand):
/// `drag <path>…` (a file drag starts somewhere on screen) · `near` (it comes near the icon: the
/// zone opens, if it has anything to offer) · `over <target>` (it moves over a target: `send`,
/// `add`, `cz:<preset>` for a tile, `czs:<preset>` for its "then send" strip, `custom`, `icon`, or
/// `none`) · `at <x> <y>` (it moves to a point on the zone, in points from the zone's top-left
/// corner, found through the window's real geometry as a real drag is) · `option` / `unoption`
/// (⌥ goes down / up) · `drop` (on whatever it's over; with nothing under it the drag just ends) ·
/// `dropat <x> <y>` (on the zone at that point) · `enddrag`.
///
/// **A drag from the Dock,** which the app can't see until it comes over one of its windows; these
/// go through `DragMonitor` and those windows' own dragging calls: `dockdrag` (it starts: the
/// invisible catcher waits where the zone would open) · `arrive <catcher|icon> <path>…` (it comes
/// onto that window, its files on a pasteboard of its own) · `dockup` (the mouse button goes up).
///
/// **Without a drag:** `send <path>…` · `collect <path>…` (an ⌥-drop) · `sendcollected` ·
/// `clearcollected` · `compress <preset> <path>…` · `chain <preset> <path>…` (compress, then
/// send) · `custom <path>…` (a drop on Custom…) · `finder-send <path>…` and
/// `finder-compress <path>…` (what the two Quick Actions hand over, through the app delegate) ·
/// `openurl <url>` (any link, as Launch Services would deliver it).
///
/// **Custom compression:** `set <setting> <value>` (`limit none|10|25|50|100|500`,
/// `resolution original|2160|1080|720|480`, `quality 1…5`, `codec h264|hevc`,
/// `fps original|60|30|24`, `audio keep|mono|remove`, `side original|4096|2048|1080|720`,
/// `format jpeg|heic|png`, `photoquality 1…5`, `location on|off`, `thensend on|off`) · `go`
/// (Compress) · `cancelcustom` · `namepreset` (Keep as Preset) · `keeppreset <name>` (Keep, with
/// that name in the field).
///
/// **The panel:** `panel` (a click on the icon) · `presets` / `mainpanel` (its levels) ·
/// `code <index>` (a Recent link's QR button) · `hoverrecent <index|none>` (the pointer is on a
/// Recent row, for Space) · `movepreset <preset> <up|down>` · `askdelete <preset>` (its ×) ·
/// `deletepreset <preset>` (Delete) ·
/// `tool <send|compress|windows> <on|off>` · `note <tool>` (the row's Quit It or Open Settings) ·
/// `editemail` · `email <address>` (typed into whichever email field is open, then Return; with
/// none open the sender is simply set) · `blur` (the panel's field loses focus) · `copy <index>` /
/// `open <index>` (a Recent row and its trailing button) · `cancel [index]` (a job's cancel
/// button, the first by default) · `cancelall` · `retry` · `launchatlogin` · `updates` · `quit` ·
/// `cancelquit` · `quitnow`.
///
/// **The bubble:** `hover` / `unhover` · `click` · `quitold` / `keepold` (the first launch's Quit
/// Both and Not Now) · `sendinstead` / `notinstead` (Send as Link and Not Now) · `dragout
/// <on|off>` (files are being dragged out of it, or were let go).
///
/// **Everywhere:** `outside` (a click in another app) · `escape` · `key <esc|return|space>` (a real key
/// press, delivered to this app only) · `type <text>` (the same, one press per character, into
/// whatever has the keyboard).
///
/// **The stand-ins** (simulated runs only): `oldapps <send|windows|both|none>` (pretend the old
/// apps run) · `accessibility <on|off>` · `network <up|down>` · `service <up|down>` ·
/// `failcompress [unreadable|wontfit|nospace|notallowed|failed]` (the next compression fails) ·
/// `speed <upload MB/s> [compress MB/s]`.
///
/// **Looking:** `state <file>` (the model's state as JSON: tools, jobs with phase and fraction,
/// the bubble, the icon's glyph, the zone's, panel's and Custom's content, Recent, what was last
/// put on the clipboard and last opened, and every window's frame) · `dump <dir>` (the same as
/// `state.json`, and a PNG of every surface that's on screen).
final class DebugControl {
    static let notificationName = "com.luksanss.Essentials.debug"
    let model: AppModel
    let surfaces: SurfacePresenter
    let statusItem: StatusItemController
    let dragMonitor: DragMonitor
    let simulation: Simulation?
    /// What Launch Services would call: `AppDelegate.application(_:open:)`.
    private let open: ([URL]) -> Void
    private let logger = Logger(subsystem: "com.luksanss.Essentials", category: "debug")
    private var observers: [NSObjectProtocol] = []

    init(model: AppModel, surfaces: SurfacePresenter, statusItem: StatusItemController,
         dragMonitor: DragMonitor, simulation: Simulation?, open: @escaping ([URL]) -> Void) {
        self.model = model
        self.surfaces = surfaces
        self.statusItem = statusItem
        self.dragMonitor = dragMonitor
        self.simulation = simulation
        self.open = open
        let names = [Self.notificationName, "\(Self.notificationName).\(ProcessInfo.processInfo.processIdentifier)"]
        for name in names {
            observers.append(DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name), object: nil, queue: .main
            ) { [weak self] note in
                let command = note.object as? String ?? ""
                let args = note.userInfo?["args"] as? [String] ?? []
                // Carried out by the run loop itself, as a click's action is, not from inside this
                // block on the main queue. It matters for `quitnow`: while AppKit waits to be told
                // the app may quit it runs the run loop, and from inside a main-queue block that
                // queue isn't served, so cancelled work that clears up on the main actor couldn't.
                RunLoop.main.perform(inModes: [.common]) {
                    MainActor.assumeIsolated { self?.run(command, args) }
                }
                CFRunLoopWakeUp(CFRunLoopGetMain())
            })
        }
    }

    /// Carries out one command. They're listed, with what each stands for, at the top of this file.
    private func run(_ command: String, _ args: [String]) {
        logger.info("Debug command: \(command, privacy: .public)")
        let urls = args.map { URL(fileURLWithPath: $0) }
        let rest = Array(args.dropFirst())
        let restURLs = rest.map { URL(fileURLWithPath: $0) }
        switch command {
        // A drag
        case "drag": model.beginDrag(urls, adding: false)
        case "near": model.openDropZone()
        case "over": over(args.first ?? "none")
        case "at": if let point = windowPoint(args) { surfaces.zoneDragMoved(to: point) }
        case "option": model.dragAdding(true)
        case "unoption": model.dragAdding(false)
        case "drop":
            guard let drag = model.drag else { break }
            if model.isDragOverIcon {
                model.drop(drag.items, on: nil, adding: drag.isAdding)
            } else if let target = drag.over {
                model.drop(drag.items, on: target, adding: drag.isAdding)
            } else {
                model.endDrag()
            }
        case "dropat":
            guard let drag = model.drag, let point = windowPoint(args) else { break }
            surfaces.dropOnZone(drag.items, adding: drag.isAdding, at: point)
        case "enddrag": model.endDrag()

        // A drag from the Dock
        case "dockdrag":
            dragMonitor.stop()
            dragMonitor.isButtonDown = { true }
            dragMonitor.awaitUnseenDrag()
        case "arrive": arrive(at: args.first ?? "", with: restURLs)
        case "dockup":
            dragMonitor.isButtonDown = DragMonitor.isMouseButtonDown
            dragMonitor.released()
            dragMonitor.start()

        // Without a drag
        case "send": model.send(urls)
        case "collect": model.collect(urls)
        case "sendcollected": model.sendCollected()
        case "clearcollected": model.clearCollected()
        case "compress": model.compress(restURLs, presetID: args.first ?? "", thenSend: false)
        case "chain": model.compress(restURLs, presetID: args.first ?? "", thenSend: true)
        case "custom": model.openCustom(urls)
        case "finder-send": open(urls)
        case "finder-compress":
            var link = URLComponents()
            link.scheme = FinderLink.scheme
            link.host = FinderLink.compressHost
            link.queryItems = args.map { URLQueryItem(name: "p", value: $0) }
            if let url = link.url { open([url]) }
        case "openurl": open(args.compactMap(URL.init(string:)))

        // Custom compression
        case "set": setCustom(args.first ?? "", rest.first ?? "")
        case "go": model.startCustomCompression()
        case "cancelcustom": model.cancelCustomCompression()
        case "namepreset": model.startNamingPreset()
        case "keeppreset":
            if !model.isNamingPreset { model.startNamingPreset() }
            model.presetNameDraft = args.first ?? ""
            model.keepPreset()

        // The panel
        case "panel": model.togglePanel()
        case "presets": model.showPresets()
        case "mainpanel": model.showMainPanel()
        case "code": if let id = recentID(args) { model.showCode(id) }
        case "hoverrecent":
            if let id = recentID(args) {
                model.setRecentHovered(id, true)
            } else if let id = model.hoveredRecordID {
                model.setRecentHovered(id, false)
            }
        case "movepreset": model.movePreset(args.first ?? "", by: rest.first == "up" ? -1 : 1)
        case "askdelete": model.askToDeletePreset(args.first ?? "")
        case "deletepreset": model.deletePreset(args.first ?? "")
        case "tool":
            if let tool = args.first.flatMap(Tool.init(rawValue:)) { model.setTool(tool, on: rest.first == "on") }
        case "note": if let tool = args.first.flatMap(Tool.init(rawValue:)) { model.toolNoteAction(tool) }
        case "editemail": model.startEditingEmail()
        case "email":
            if model.isEditingEmail {
                model.emailDraft = args.first ?? ""
                model.commitPanelEmail()
            } else if case .email = model.bubble {
                model.emailDraft = args.first ?? ""
                model.submitBubbleEmail()
            } else if let address = args.first, AppModel.isValidEmail(address) {
                model.setSenderEmail(address)
            }
        case "blur": model.endEditingEmail()
        case "copy": if let id = recentID(args) { model.copyRecent(id) }
        case "open": if let id = recentID(args) { model.openRecent(id) }
        case "cancel":
            let index = args.first.flatMap(Int.init) ?? 0
            if model.jobs.indices.contains(index) { model.cancelJob(model.jobs[index].id) }
        case "cancelall": model.cancelAllJobs()
        case "retry": model.retry()
        case "launchatlogin": model.toggleLaunchAtLogin()
        case "updates": model.checkForUpdates()
        case "quit": model.quitClicked()
        case "cancelquit": model.cancelQuit()
        case "quitnow": model.quitNow()

        // The bubble
        case "hover": model.setBubbleHovered(true)
        case "unhover": model.setBubbleHovered(false)
        case "click": model.bubbleClicked()
        case "quitold": model.quitOldApps()
        case "keepold": model.keepOldApps()
        case "sendinstead": model.sendInstead()
        case "notinstead": model.dontSendInstead()
        case "dragout": model.setDraggingOut(args.first != "off")

        // Everywhere
        case "outside": model.clickedOutside()
        case "escape": model.escape()
        case "key": pressKey(args.first ?? "")
        case "type": typeText(args.first ?? "")

        // The stand-ins
        case "oldapps":
            guard let oldApps = simulation?.oldApps else { break }
            let which = args.first ?? "none"
            oldApps.setRunning(.send, which == "send" || which == "both")
            oldApps.setRunning(.windows, which == "windows" || which == "both")
        case "accessibility": simulation?.engine.setTrusted(args.first == "on")
        case "network": simulation?.upload.isOnline = args.first != "down"
        case "service": simulation?.upload.isAnswering = args.first != "down"
        case "failcompress": simulation?.compress?.nextFailure = failure(named: args.first ?? "failed")
        case "speed":
            if let upload = args.first.flatMap(Double.init) { simulation?.upload.bytesPerSecond = upload * 1_000_000 }
            if let compress = rest.first.flatMap(Double.init) { simulation?.compress?.bytesPerSecond = compress * 1_000_000 }

        // Looking
        case "state": DebugState.write(self, to: URL(fileURLWithPath: args.first ?? "/dev/stdout"))
        case "dump": DebugState.dump(self, to: URL(fileURLWithPath: args.first ?? NSTemporaryDirectory(), isDirectory: true))
        default: logger.error("Unknown debug command: \(command, privacy: .public)")
        }
    }

    // MARK: A drag

    /// The drag moves over a named target, over the icon, or off everything (`none`).
    private func over(_ name: String) {
        if name == "icon" {
            model.dragOver(nil)
            model.dragOverIcon(true)
        } else {
            if model.isDragOverIcon { model.dragOverIcon(false) }
            model.dragOver(DebugState.target(named: name))
        }
    }

    /// Files on a pasteboard of their own come onto the catcher or the icon.
    private func arrive(at name: String, with urls: [URL]) {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.writeObjects(urls as [NSURL])
        defer { pasteboard.releaseGlobally() }
        let drag = PlayedDrag(pasteboard)
        switch name {
        case "catcher": _ = dragMonitor.catcher.draggingEntered(drag)
        case "icon": _ = statusItem.dropDestination.draggingEntered(drag)
        default: logger.error("Nothing takes a drag there: \(name, privacy: .public)")
        }
    }

    /// A point given from the zone's top-left corner, y downwards, as a point in the zone's
    /// window: through the screen, the way AppKit hands a real drag's location over.
    private func windowPoint(_ args: [String]) -> NSPoint? {
        guard args.count >= 2, let x = Double(args[0]), let y = Double(args[1]) else { return nil }
        let zone = surfaces.windows[0]
        let surface = zone.surfaceFrame
        return zone.convertPoint(fromScreen: NSPoint(x: surface.minX + x, y: surface.maxY - y))
    }

    // MARK: Custom compression

    /// Changes one of Custom…'s settings, as its controls would.
    private func setCustom(_ setting: String, _ value: String) {
        var settings = model.customSettings
        switch setting {
        case "limit": settings.compress.video.sizeLimit = Int(value).map { .megabytes($0) } ?? .none
        case "resolution":
            settings.compress.video.resolution = VideoSettings.Resolution(rawValue: value == "original" ? value : "p" + value) ?? settings.compress.video.resolution
        case "quality": settings.compress.video.quality = Int(value) ?? settings.compress.video.quality
        case "codec": settings.compress.video.codec = VideoSettings.Codec(rawValue: value) ?? settings.compress.video.codec
        case "fps":
            settings.compress.video.frameRate = VideoSettings.FrameRate(rawValue: value == "original" ? value : "fps" + value) ?? settings.compress.video.frameRate
        case "audio": settings.compress.video.audio = VideoSettings.Audio(rawValue: value) ?? settings.compress.video.audio
        case "side":
            settings.compress.photo.longestSide = PhotoSettings.LongestSide(rawValue: value == "original" ? value : "px" + value) ?? settings.compress.photo.longestSide
        case "format": settings.compress.photo.format = PhotoSettings.Format(rawValue: value) ?? settings.compress.photo.format
        case "photoquality": settings.compress.photo.quality = Int(value) ?? settings.compress.photo.quality
        case "location": settings.compress.photo.keepLocation = value == "on"
        case "thensend": settings.thenSend = value == "on"
        default: logger.error("Unknown Custom setting: \(setting, privacy: .public)")
        }
        model.customSettings = settings
    }

    // MARK: The panel

    /// The record behind the Recent row at an index, counting what the panel shows from the top.
    private func recentID(_ args: [String]) -> UUID? {
        let records = model.recentRecords
        guard let index = args.first.flatMap(Int.init), records.indices.contains(index) else { return nil }
        return records[index].id
    }

    // MARK: Keys

    /// Puts a key press in this app's own event queue, so it takes the same road as a real one
    /// (the local key monitor, then the key window and its controls) without posting anything
    /// system-wide, which would need Accessibility and reach other apps.
    private func pressKey(_ name: String) {
        let codes: [String: (code: UInt16, characters: String)] = ["esc": (53, "\u{1B}"), "return": (36, "\r"), "space": (49, " ")]
        guard let key = codes[name] else {
            logger.error("No key is called \(name, privacy: .public)")
            return
        }
        post(characters: key.characters, keyCode: key.code)
    }

    /// Types text as key presses, one per character, into whatever has the keyboard: an email
    /// field takes it through the text system, as it takes real typing. The key code is a key
    /// that types nothing by itself (F20), so only the characters count.
    private func typeText(_ text: String) {
        for character in text {
            post(characters: String(character), keyCode: 90)
        }
    }

    /// One key going down and up, addressed to the key window.
    private func post(characters: String, keyCode: UInt16) {
        guard let window = NSApp.keyWindow else {
            logger.error("No key window to press a key in")
            return
        }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, characters: characters,
                                            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode) {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    // MARK: The stand-ins

    /// A sample failure of each kind, for seeing its bubble.
    private func failure(named name: String) -> CompressFailure {
        switch name {
        case "unreadable": .unreadable(name: "report.mov")
        case "wontfit": .wontFit(name: "report.mov", limitBytes: 20_000_000, bestBytes: 31_400_000)
        case "nospace": .noSpace
        case "notallowed": .notAllowed(folder: "Downloads")
        default: .failed(name: "report.mov", detail: "Simulated failure")
        }
    }
}

/// What a window is told about a drag, for a drag that's only played: its files, and nothing else.
private final class PlayedDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    init(_ pasteboard: NSPasteboard) { draggingPasteboard = pasteboard }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 0 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
#endif
