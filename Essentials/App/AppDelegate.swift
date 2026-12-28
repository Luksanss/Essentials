import AppKit
import os

/// Builds the app: the model over the three tools, the menu-bar item, the surfaces that hang from
/// it and the drag monitor; in Debug builds also Debug control, in Release builds the updater.
/// What Finder hands over arrives in `FinderHandover.swift`.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Shared with the extension of `AppDelegate` that receives files and links from Finder.
    let model: AppModel
    private let parts: AppParts
    private var statusItem: StatusItemController?
    private var surfaces: SurfacePresenter?
    private var dragMonitor: DragMonitor?
    #if DEBUG
    private var debugControl: DebugControl?
    #else
    /// Debug builds have no updater, so a dev build never replaces itself with a release.
    private var updater: Updater?
    #endif

    override init() {
        let parts = AppParts.make(arguments: CommandLine.arguments)
        self.parts = parts
        model = AppModel(uploadService: parts.uploadService, compressService: parts.compressService,
                         windowsEngine: parts.windowsEngine, oldApps: parts.oldApps, store: parts.store,
                         environment: parts.environment)
        super.init()
    }

    /// Puts the item in the menu bar and the surfaces behind it, starts following file drags, and
    /// then starts the model, which begins the first launch's questions.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let statusItem = StatusItemController(model: model)
        self.statusItem = statusItem
        let surfaces = SurfacePresenter(model: model, statusItem: statusItem)
        self.surfaces = surfaces
        let dragMonitor = DragMonitor(model: model, statusItem: statusItem)
        dragMonitor.start()
        self.dragMonitor = dragMonitor
        // Starts BetterTab's engine if its tool is on, and the first launch's questions.
        model.start()
        #if DEBUG
        let arguments = CommandLine.arguments
        surfaces.closesOnOutsideClick = !arguments.contains("--ignore-outside-clicks")
        surfaces.takesKeyboard = !arguments.contains("--no-keyboard")
        // Debug control obeys anyone on this Mac who posts its notification, so it only listens
        // when asked to: a simulated run, or `--debug-control`. A dev build in everyday use,
        // with the real Úschovna behind it, then never carries out a command meant for a
        // simulated one (`../quickUschovna/docs/handoff.md` § Findings).
        if parts.simulation != nil || arguments.contains("--debug-control") {
            debugControl = DebugControl(model: model, surfaces: surfaces, statusItem: statusItem,
                                        dragMonitor: dragMonitor, simulation: parts.simulation) { [weak self] urls in
                guard let self else { return }
                self.application(NSApp, open: urls)
            }
        }
        // BetterTab's self-test presses keys system-wide, so it runs only when asked for by name,
        // and only once the engine has started.
        (parts.windowsEngine as? BetterTabEngine)?.startSelfTestIfRequested(arguments: arguments)
        #else
        let updater = Updater(model: model)
        model.onCheckForUpdates = { [weak updater] in updater?.checkForUpdates() }
        self.updater = updater
        // "Launch at Login is on" (spec sheet § First launch): switched on once, at the very first
        // launch, and after that it's the user's. Never in a Debug build, which would put a
        // DerivedData copy among the login items.
        if !parts.store.hasRegisteredLaunchAtLogin {
            parts.store.hasRegisteredLaunchAtLogin = true
            LaunchAtLogin.registerAtFirstLaunch()
            model.launchAtLogin = LaunchAtLogin.isEnabled
        }
        #endif
    }

    /// However the app comes to quit (its own Quit row, an update's relaunch, logging out), work
    /// in progress is cancelled first and given a moment to clear up: a compression that's cut off
    /// removes the copy it was writing, which it couldn't do if the app were simply gone.
    ///
    /// The answer comes from whichever is first: the cancelled work having cleared up, or a timer
    /// three seconds on. The timer isn't only for work that won't stop. While AppKit waits for the
    /// answer it runs the run loop, and if the quit was asked for from inside a block on the main
    /// queue, that queue isn't served meanwhile, so the task below would never get its turn; a
    /// run-loop timer always does.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.hasWork || !model.unwinding.isEmpty else { return .terminateNow }
        let answer = TerminationAnswer(sender)
        Task {
            await self.model.finishCancelledWork()
            answer.give()
        }
        let deadline = Timer(timeInterval: 3, repeats: false) { _ in
            MainActor.assumeIsolated { answer.give() }
        }
        RunLoop.main.add(deadline, forMode: .common)
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        // BetterTab's engine takes its key tap off and hides its overlays.
        model.stop()
    }
}

/// Tells AppKit the app may quit now, once, whoever gets there first.
private final class TerminationAnswer {
    private let application: NSApplication
    private var isGiven = false

    init(_ application: NSApplication) {
        self.application = application
    }

    func give() {
        guard !isGiven else { return }
        isGiven = true
        application.reply(toApplicationShouldTerminate: true)
    }
}

/// What the app runs on: the real tools and the real Mac, or in Debug builds with `--simulate`,
/// stand-ins for all of them.
struct AppParts {
    var uploadService: UploadService
    var compressService: CompressService
    var windowsEngine: WindowsEngine
    var oldApps: OldAppsWatching
    var store: SettingsStore
    var environment: AppEnvironment
    #if DEBUG
    /// The stand-ins, for Debug control to switch; nil in a real run.
    var simulation: Simulation?
    #endif

    /// The parts for this launch: stand-ins with `--simulate` (Debug builds), otherwise the real
    /// ones, with quickUschovna's settings brought over first.
    static func make(arguments: [String]) -> AppParts {
        #if DEBUG
        if let simulated = Simulation.parts(arguments: arguments) { return simulated }
        #endif
        let store = SettingsStore.standard
        // quickUschovna's sender and links come over once, before the model reads the settings.
        Migration.runIfNeeded(into: store)
        #if DEBUG
        return AppParts(uploadService: UschovnaService(), compressService: MediaCompressor(), windowsEngine: BetterTabEngine(),
                        oldApps: OldApps(), store: store, environment: MacEnvironment(preview: FilePreview.shared), simulation: nil)
        #else
        return AppParts(uploadService: UschovnaService(), compressService: MediaCompressor(), windowsEngine: BetterTabEngine(),
                        oldApps: OldApps(), store: store, environment: MacEnvironment(preview: FilePreview.shared))
        #endif
    }
}
