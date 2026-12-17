import AppKit
import os

/// Watches for the standalone quickUschovna and BetterTab apps, which Essentials replaces. While
/// one runs, its tool here is paused, so a drop isn't handled twice and ⌘§ isn't taken twice (spec
/// sheet § First launch). It only looks at which apps run, through `NSWorkspace`, and when asked
/// tells one to quit the polite way; it never forces one, and never touches their files.
final class OldApps: OldAppsWatching {
    /// The old apps' bundle identifiers, by the tool that replaces each.
    static let bundleIdentifiers: [Tool: String] = [
        .send: "com.luksanss.quickUschovna",
        .windows: "com.luksanss.BetterTab",
    ]

    private(set) var running: Set<Tool> = []
    var onChange: (() -> Void)?
    /// Kept for as long as the app runs, which is as long as this object lives.
    private var observers: [NSObjectProtocol] = []
    private let logger = Logger(subsystem: "com.luksanss.Essentials", category: "oldApps")

    init() {
        running = Self.runningNow()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    /// An app launched or quit: looks again, and says so if an old app came or went.
    private func refresh() {
        let now = Self.runningNow()
        guard now != running else { return }
        running = now
        onChange?()
    }

    /// The tools whose old app is running at this moment.
    private static func runningNow() -> Set<Tool> {
        Set(bundleIdentifiers.filter { !instances(of: $0.value).isEmpty }.map(\.key))
    }

    /// The running copies of an app. One that has just quit can still be listed for a moment.
    private static func instances(of bundleIdentifier: String) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).filter { !$0.isTerminated }
    }

    /// Asks the tool's old app to quit, the polite way (`terminate()`, never a forced one). When
    /// it has gone, the tool here takes over. Neither old app asks before it quits like this:
    /// quickUschovna's "Quit while sending?" lives in its own panel, so an upload it had running
    /// ends with it. Essentials can't see into the old app to warn of that.
    func quit(_ tool: Tool) {
        guard let bundleIdentifier = Self.bundleIdentifiers[tool] else { return }
        for app in Self.instances(of: bundleIdentifier) {
            let asked = app.terminate()
            logger.info("Asked the old \(tool.name, privacy: .public) app to quit: \(asked, privacy: .public)")
        }
    }
}
