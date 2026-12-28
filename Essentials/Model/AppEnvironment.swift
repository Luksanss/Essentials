import Foundation

/// What the model does to the Mac around it: the clipboard, the browser, Finder, Launch at Login,
/// quitting. Behind a protocol so the model's logic can be tested without touching any of them;
/// the real one is `MacEnvironment` (`Essentials/App/`).
protocol AppEnvironment: AnyObject {
    /// Puts a link on the clipboard, as text.
    func copy(link: URL)
    /// Puts files on the clipboard as files, so ⌘V pastes them into Discord or a mail.
    func copy(files: [URL])
    /// Opens a link in the browser.
    func open(_ link: URL)
    /// Shows files in Finder, selected in their folder: one file next to its original, or several
    /// in the new folder they were put in, which opens.
    func showInFinder(_ urls: [URL])

    /// Shows files in Quick Look, or shows these instead of the ones it has.
    func openPreview(of urls: [URL])
    func closePreview()
    /// Quick Look is out. It can also be closed by its own button.
    var isPreviewOpen: Bool { get }

    /// The trackpad's tick, as under Finder's own guides: the drag is over another target.
    func tick()

    var isLaunchAtLoginOn: Bool { get }
    func toggleLaunchAtLogin()

    /// Shows or hides a tool's Finder Quick Action (Send with Úschovna, Compress with Essentials),
    /// so Finder's menu follows the tool's switch.
    func setFinderAction(of tool: Tool, visible: Bool)
    /// Opens System Settings › General › Login Items, where the old apps can be taken off the list:
    /// macOS doesn't let one app remove another's login item.
    func openLoginItemsSettings()

    func beep()
    func quit()
}

/// The standalone quickUschovna and BetterTab apps, which Essentials replaces. While one runs, its
/// tool here is paused, so a drop isn't handled twice and ⌘§ isn't taken twice. The real one is
/// `OldApps` (`Essentials/App/`).
protocol OldAppsWatching: AnyObject {
    /// The tools whose old app is running now: `.send` for quickUschovna, `.windows` for BetterTab.
    var running: Set<Tool> { get }
    /// Called on the main actor after `running` changes.
    var onChange: (() -> Void)? { get set }
    /// Asks a tool's old app to quit, as Quit in its own menu would. Never forces it.
    func quit(_ tool: Tool)
}

/// How long things stay, from the spec sheet's § Bubbles and § Timing. The model's tests run with
/// these scaled down, so they take seconds.
nonisolated struct Timings: Sendable, Equatable {
    /// "Link copied" and "File copied" stay this long, unless hovered.
    var copiedBubble: TimeInterval = 3
    /// After the pointer leaves a timed bubble, it stays this much longer.
    var bubbleLingerAfterHover: TimeInterval = 1.5
    var tooBigBubble: TimeInterval = 5
    /// A compression that failed. Not in the design; as long as "too big".
    var failedBubble: TimeInterval = 5
    /// The icon's check after a job finishes.
    var done: TimeInterval = 2.5
    /// "✓ … copied" on a Recent row after a job finished while the panel was open.
    var copiedRowAfterJob: TimeInterval = 1.8
    /// "✓ … copied" after a click on a Recent row.
    var copiedRowAfterClick: TimeInterval = 1.4
    /// From the first-launch bubble's answer to macOS's Accessibility prompt: after Quit Both, and
    /// after Not Now (the prototype's 600 and 400 ms).
    var accessibilityAfterQuit: TimeInterval = 0.6
    var accessibilityAfterNotNow: TimeInterval = 0.4
    /// The stretch a speed is smoothed over, and the least of it there has to be before a time
    /// left is shown.
    var speedWindow: TimeInterval = 5
    var speedMinimumSpan: TimeInterval = 1

    /// The design's own.
    static let design = Timings()

    /// Every duration multiplied by `factor`.
    func scaled(by factor: Double) -> Timings {
        Timings(copiedBubble: copiedBubble * factor, bubbleLingerAfterHover: bubbleLingerAfterHover * factor,
                tooBigBubble: tooBigBubble * factor, failedBubble: failedBubble * factor, done: done * factor,
                copiedRowAfterJob: copiedRowAfterJob * factor, copiedRowAfterClick: copiedRowAfterClick * factor,
                accessibilityAfterQuit: accessibilityAfterQuit * factor,
                accessibilityAfterNotNow: accessibilityAfterNotNow * factor,
                speedWindow: speedWindow * factor, speedMinimumSpan: speedMinimumSpan * factor)
    }
}

/// A smoothed speed over the last few seconds, for "3 min left": bytes per second for an upload,
/// or the share of a compression done per second. quickUschovna's `SpeedMeter`.
nonisolated struct SpeedMeter: Sendable {
    private var samples: [(date: Date, amount: Double)] = []
    private let window: TimeInterval
    /// Too little to go on before this, so no time left is shown yet.
    private let minimumSpan: TimeInterval

    init(window: TimeInterval, minimumSpan: TimeInterval) {
        self.window = window
        self.minimumSpan = minimumSpan
    }

    mutating func add(_ amount: Double, at date: Date) {
        samples.append((date, amount))
        samples.removeAll { date.timeIntervalSince($0.date) > window }
    }

    /// Per second, or nil until there's enough to measure.
    var rate: Double? {
        guard let first = samples.first, let last = samples.last else { return nil }
        let span = last.date.timeIntervalSince(first.date)
        guard span >= minimumSpan, last.amount > first.amount else { return nil }
        return (last.amount - first.amount) / span
    }
}
