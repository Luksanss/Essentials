import Foundation
import Observation
import os

/// Everything the surfaces show, and every action they can take. It's the design's state machine
/// (`class Component` in `design/prototype/Essentials-v1.dc.html`) on top of quickUschovna's
/// `AppModel`, whose sending it keeps as it was. The views never read it directly: they draw the
/// plain values `Presentation/` works out from it (`zoneContent`, `bubbleContent`, `panelContent`,
/// `customContent`, `iconGlyph`) and report back through `SurfaceActions`. The AppKit side
/// (`Essentials/Surfaces/`) follows it to show and hide windows.
///
/// The model is spread over several files by subject: this one holds the state and what several
/// of them share; `AppModel+Sending`, `+Compressing`, `+Jobs`, `+Drag`, `+Bubble`, `+Panel`,
/// `+Tools` and `+History` hold the actions. Extensions in other files can't reach `private`
/// state, so the model's own state is internal; nothing outside `Model/` and the Debug tools
/// writes to it.
@Observable
final class AppModel: SurfaceActions {
    // MARK: The tools

    /// The tools whose switch is on (saved).
    var toolsOn: Set<Tool>
    /// The tools whose old standalone app is running, which pauses them here: `.send` while
    /// quickUschovna runs, `.windows` while BetterTab does.
    var pausedTools: Set<Tool> = []
    /// Whether macOS trusts Essentials for Accessibility. Only looked at while BetterTab's engine
    /// runs.
    var isAccessibilityTrusted = false

    // MARK: Jobs, Recent and the collection

    /// Every job, in the order they were dropped. The running job of each stage is
    /// `runningUploadJob` and `runningCompressJob`; the rest wait.
    var jobs: [Job] = []
    /// Drops that have been accepted and are still being measured, a moment before they become
    /// jobs. They already count as their tool's work: its switch can't be turned off under them,
    /// and Quit asks first.
    var arriving: [ArrivingDrop] = []
    /// Recent, newest first: links and compressed files, expired ones included until they're pruned.
    var history: [HistoryRecord] = []
    /// Compressed files that aren't where they were made any more, as last checked
    /// (`refreshHistory`). Their rows are hidden; they come back if the files do.
    var missingRecordIDs: Set<UUID> = []
    /// What ⌥-drops have set aside, oldest first, until Send or a drop without ⌥ sends it along.
    var collected: [CollectedItem] = []

    // MARK: The bubble

    var bubble: Bubble?
    var isBubbleHovered = false
    /// The first launch found an old app running and its question hasn't been answered. The bubble
    /// shows it whenever no other bubble is out, as it does "Ready to send".
    var isAskingAboutOldApps = false

    // MARK: The panel

    var isPanelOpen = false
    var panelLevel: PanelContent.Level = .main
    /// The panel's Quit row has turned into "Quit while working?".
    var isConfirmingQuit = false
    /// The sender's address, or "" before the first send.
    var senderEmail = ""
    /// The text in whichever email field is open: the bubble's or the panel's. Typing clears the
    /// error, as in the prototype.
    var emailDraft = "" {
        didSet { if emailDraft != oldValue { emailError = nil } }
    }
    /// "That doesn’t look like an email address.", under the field that's open.
    var emailError: String?
    var isEditingEmail = false
    var launchAtLogin = false
    /// The Recent row showing "✓ Link copied" or "✓ File copied" for a moment.
    var copiedRecordID: UUID?
    /// The Recent row under the pointer: the one Space shows in Quick Look.
    var hoveredRecordID: UUID?
    /// The link whose QR code the panel shows, one level down.
    var codeRecordID: UUID?
    /// The preset whose row asks "Delete?".
    var deletingPresetID: String?
    /// A file is being dragged out of the bubble or out of Recent. The app's own zone and icon
    /// ignore such a drag, and the bubble it came from waits for it.
    var isDraggingOut = false

    // MARK: The presets

    /// The presets in the user's order (saved): the first three are the zone's big tiles, and the
    /// first is Finder's.
    var presets: [CompressPreset] {
        didSet { if presets != oldValue { store.presets = presets } }
    }

    // MARK: Custom compression

    /// What was dropped on Custom…, while its settings are open. Nothing compresses until Compress.
    var custom: CustomDraft?
    /// Custom…'s settings, remembered between uses (saved).
    var customSettings: CustomSettings {
        didSet {
            guard customSettings != oldValue else { return }
            store.customSettings = customSettings
            // "✓ Kept as …" was about the settings as they were.
            if customSettings.compress != oldValue.compress { keptPresetName = nil }
        }
    }
    /// "Keep as Preset" has turned Custom…'s bottom row into a field for the preset's name.
    var isNamingPreset = false
    /// The name being typed. Typing clears the error, as in the email fields.
    var presetNameDraft = "" {
        didSet { if presetNameDraft != oldValue { presetNameError = nil } }
    }
    var presetNameError: String?
    /// The settings on show were just kept under this name.
    var keptPresetName: String?

    // MARK: The drag

    /// A file drag in progress anywhere on screen (`DragMonitor`).
    var drag: DragState?
    /// A file drag is over the menu-bar icon itself, which stands for the zone's first target.
    var isDragOverIcon = false

    // MARK: The icon

    /// The icon shows the check until then.
    var doneUntil: Date?
    /// An upload failed and the user hasn't seen it: the icon shows its badge until the bubble is
    /// clicked or the panel opens.
    var hasUnseenFailure = false
    /// A compression failed while the panel was open, where there's no bubble and its row simply
    /// went: the bubble that says why waits here, and comes out when the panel closes.
    var missedFailure: Bubble?
    /// BetterTab is on without Accessibility and the icon is saying so, once per launch, until the
    /// panel opens.
    var needsAccessibilityLook = false
    /// The speeds the last jobs ran at, for guessing how long the next will take before it has
    /// run long enough to measure.
    var speedGuess = SpeedGuess()
    /// The job the icon's ring is following while an upload and a compression both run
    /// (`updateRingLeader`).
    var ringLeaderID: UUID?

    // MARK: What it works with

    @ObservationIgnored let uploadService: UploadService
    @ObservationIgnored let compressService: CompressService
    @ObservationIgnored let windowsEngine: WindowsEngine
    @ObservationIgnored let oldApps: OldAppsWatching
    @ObservationIgnored let store: SettingsStore
    @ObservationIgnored let environment: AppEnvironment
    @ObservationIgnored let timings: Timings
    @ObservationIgnored let logger = Logger(subsystem: "com.luksanss.Essentials", category: "model")
    /// Sparkle's Check for Updates… (`Updater`), which `AppDelegate` sets in Release builds only.
    @ObservationIgnored var onCheckForUpdates: (() -> Void)?

    // MARK: The model's own bookkeeping

    /// A drop waiting for the first-run email bubble.
    @ObservationIgnored var pending: PendingDrop?
    /// When a timed bubble goes away, unless it's hovered. On the steady clock the timer sleeps
    /// by, so setting the Mac's clock can't strand a bubble.
    @ObservationIgnored var bubbleUntil: ContinuousClock.Instant?
    @ObservationIgnored var bubbleTimer: Task<Void, Never>?
    @ObservationIgnored var doneTimer: Task<Void, Never>?
    @ObservationIgnored var copiedTimer: Task<Void, Never>?
    /// The tasks working on the running job of each stage, and which jobs those are.
    @ObservationIgnored var uploadWorker: Task<Void, Never>?
    @ObservationIgnored var uploadWorkerJobID: UUID?
    @ObservationIgnored var compressWorker: Task<Void, Never>?
    @ObservationIgnored var compressWorkerJobID: UUID?
    /// Workers that were cancelled and may still be clearing up after themselves: a cancelled
    /// compression removes what it had written. Quitting waits for them (`finishCancelledWork`).
    @ObservationIgnored var unwinding: Set<Task<Void, Never>> = []
    /// Kept per job so Try Again resumes the same Úschovna package instead of starting over.
    @ObservationIgnored var uploadSessions: [UUID: UploadSession] = [:]
    @ObservationIgnored var preparedFiles: [UUID: [UploadFile]] = [:]
    @ObservationIgnored var uploadMeters: [UUID: SpeedMeter] = [:]
    @ObservationIgnored var compressMeters: [UUID: SpeedMeter] = [:]
    /// The place in the upload queue the next job gets.
    @ObservationIgnored var uploadSequence = 0
    /// Keeps the Mac awake while something is uploading or compressing.
    @ObservationIgnored var activity: NSObjectProtocol?
    /// Measuring a drag's files and estimating their results, off the main actor.
    @ObservationIgnored var dragMeasuring: Task<Void, Never>?
    @ObservationIgnored var dragEstimating: Task<Void, Never>?
    /// BetterTab's engine has been started and not stopped.
    @ObservationIgnored var isEngineRunning = false
    /// Quit has been chosen: nothing new starts, and a drop still being measured is let go. The
    /// prototype's `quit`.
    @ObservationIgnored var isQuitting = false
    /// The Accessibility badge has had its one showing for this launch.
    @ObservationIgnored var hasShownAccessibilityBadge = false
    /// What was last put on the clipboard and last opened, for the Debug tools and the tests: the
    /// prototype's "Clipboard" and "Last opened".
    @ObservationIgnored var lastClipboard: ClipboardNote?
    @ObservationIgnored var lastOpened: String?
    /// What Quick Look was last asked to show.
    @ObservationIgnored var previewedFiles: [URL] = []

    static let invalidEmailMessage = "That doesn’t look like an email address."

    /// A model over the given tools and settings. It reads what was saved, and does nothing else
    /// until `start()`.
    init(uploadService: UploadService, compressService: CompressService, windowsEngine: WindowsEngine,
         oldApps: OldAppsWatching, store: SettingsStore, environment: AppEnvironment, timings: Timings = .design) {
        self.uploadService = uploadService
        self.compressService = compressService
        self.windowsEngine = windowsEngine
        self.oldApps = oldApps
        self.store = store
        self.environment = environment
        self.timings = timings
        toolsOn = Set(Tool.allCases.filter(store.isOn))
        customSettings = store.customSettings
        presets = store.presets
        senderEmail = store.senderEmail ?? ""
        history = store.loadHistory().filter { $0.isValid() }.sorted { $0.date > $1.date }
        launchAtLogin = environment.isLaunchAtLoginOn
    }

    /// Called once, when the app has launched and its surfaces exist: starts following the old
    /// apps and the Accessibility grant, starts BetterTab's engine if its tool is on, and begins
    /// the first launch's questions (spec sheet § First launch).
    func start() {
        pausedTools = oldApps.running
        oldApps.onChange = { [weak self] in self?.oldAppsChanged() }
        windowsEngine.onTrustChange = { [weak self] in self?.trustChanged() }
        syncWindowsEngine()
        refreshHistory()
        if !pausedTools.isEmpty, !store.hasAnsweredOldApps {
            isAskingAboutOldApps = true
        } else {
            askForAccessibilityIfNeeded()
        }
    }

    /// Called as the app quits: BetterTab's engine takes its key tap off.
    func stop() {
        if isEngineRunning {
            isEngineRunning = false
            windowsEngine.stop()
        }
    }

    // MARK: Shared helpers

    /// There's something a quit would cut off: a job, or a drop about to become one.
    var hasWork: Bool { !jobs.isEmpty || !arriving.isEmpty }

    /// Where a job is in `jobs`, or nil once it has finished or been cancelled.
    func index(of id: UUID) -> Int? {
        jobs.firstIndex { $0.id == id }
    }

    /// Changes a job in place, if it's still there.
    func update(_ id: UUID, _ change: (inout Job) -> Void) {
        guard let index = index(of: id) else { return }
        change(&jobs[index])
    }

    /// Runs `work` after `seconds`, unless the returned task is cancelled first.
    func after(_ seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task {
            try? await Task.sleep(for: .seconds(max(0, seconds)))
            guard !Task.isCancelled else { return }
            work()
        }
    }

    /// As the prototype's `base()`: a drop closes everything else that's open.
    func closeForDrop() {
        endDrag()
        isPanelOpen = false
        isConfirmingQuit = false
        isEditingEmail = false
        if environment.isPreviewOpen { closePreview() }
        // A drop replaces a failure's bubble, and so also one that was waiting for the panel to
        // close. Left there, it would come out whenever the panel closes next.
        missedFailure = nil
        isBubbleHovered = false
    }

    /// Sets the sender's address and saves it.
    func setSenderEmail(_ address: String) {
        senderEmail = address
        store.senderEmail = address
    }

    /// The prototype's check: something, an @, something, a dot, something.
    static func isValidEmail(_ address: String) -> Bool {
        address.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]+/) != nil
    }

    /// The preset with this ID, or nil: one that was deleted, or `CompressPreset.customID`.
    func preset(_ id: String) -> CompressPreset? {
        presets.first { $0.id == id }
    }

    /// The same file however its URL was spelled (a folder's may end in a slash).
    static func identity(of url: URL) -> String {
        url.standardizedFileURL.path
    }

    /// Called whenever a job comes or goes. The Mac doesn't idle-sleep while anything is
    /// uploading or compressing.
    func updateActivity() {
        updateRingLeader()
        if jobs.isEmpty {
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
        } else if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                             reason: "Sending or compressing files")
        }
    }

    // MARK: The clipboard, the browser and Finder

    // Each of these does the thing and notes it down, for the Debug tools and the tests.

    func copyToClipboard(link: URL) {
        environment.copy(link: link)
        lastClipboard = .link(link)
    }

    func copyToClipboard(files: [URL]) {
        environment.copy(files: files)
        lastClipboard = .files(files)
    }

    func openInBrowser(_ link: URL) {
        environment.open(link)
        lastOpened = "Browser: \(link.absoluteString)"
    }

    /// Shows what a compression made: the file, or for several the folder they're in, opened with
    /// the files selected. If the files have gone but their folder hasn't, the folder itself.
    func showInFinder(files: [URL], folder: URL?) {
        let present = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard let shown = folder ?? files.first else { return }
        environment.showInFinder(present.isEmpty ? [shown] : present)
        lastOpened = "Finder: showed \(shown.lastPathComponent)"
    }
}

/// The bubble under the icon, as the model keeps it. Only one at a time; a new one replaces the
/// old. "Ready to send" and the first launch's question aren't cases: they show whenever no other
/// bubble is out, so they come back after one (`AppModel.bubbleContent`).
nonisolated enum Bubble: Equatable, Sendable {
    /// "Link copied". Stays about 3 s, longer while hovered; a click opens the link.
    case linkCopied(label: String, bytes: Int64, expires: Date, link: URL)
    /// "File copied" or "Files copied". The same; a click shows the file or the folder in Finder.
    /// `kept` of the files are originals that already fit: with all of them it's "Already fits".
    /// `converted` when they were converted rather than compressed.
    case filesCopied(label: String, bytes: Int64, originalBytes: Int64, files: [URL], folder: URL?, kept: Int = 0, converted: Converted? = nil)
    /// The first-run sender email field. `label` names what will be sent on Return.
    case email(label: String)
    /// "45 GB is too big". Nothing was uploaded.
    case tooBig(bytes: Int64)
    /// "Úschovna isn’t answering", with Try Again, for the job that failed.
    case notAnswering(label: String, jobID: UUID)
    /// A compression that failed, for 5 s. Not in the design, which has no failure for the
    /// Compressor.
    case failed(title: String, line: String)
    /// One that failed because a file can't get under the size limit, while quickUschovna can
    /// send the originals instead: with Send as Link, until it's answered.
    case wontFit(title: String, line: String, items: [URL])
}

/// What a conversion made of the files.
nonisolated struct Converted: Equatable, Sendable {
    var to: Conversion
    /// "HEIC", when the files that were converted all had that extension.
    var from: String?
}

/// A drop between being accepted and becoming a job, while its files are measured.
nonisolated struct ArrivingDrop: Identifiable, Equatable, Sendable {
    let id = UUID()
    let kind: Job.Kind
    /// As the job will be labelled, for "… hasn’t finished uploading."
    let label: String
    var converts = false
}

/// What was dropped on Custom…, while its settings are open.
nonisolated struct CustomDraft: Equatable, Sendable {
    var items: [URL]
    /// What's known about each item: its size at first, then what reading it found
    /// (`CompressService.probe`), which makes the estimate exact.
    var infos: [MediaInfo]
    /// When the files were dropped: names the folder several results go into.
    var date: Date

    var bytes: Int64 { infos.reduce(0) { $0 + $1.bytes } }
}

/// What the app last put on the clipboard.
nonisolated enum ClipboardNote: Equatable, Sendable {
    case link(URL)
    case files([URL])
}

/// How fast jobs go, as far as the app has seen: used before a job has run long enough to measure,
/// to pick the icon's ring and to split a chain's ring between its two steps.
nonisolated struct SpeedGuess: Equatable, Sendable {
    /// Bytes uploaded per second. Until an upload has been measured, a modest home uplink.
    var upload: Double = 2_500_000
    /// Bytes of original compressed per second. Until one has been measured, roughly what the
    /// hardware encoders manage on 1080p video.
    var compress: Double = 40_000_000
    /// Bytes zipped per second: the prototype's figure, about what a fast disk reads.
    var zip: Double = 1_500_000_000
}
