#if DEBUG
import Foundation

/// A stand-in for BetterTab's engine in Debug builds (`--simulate`): no key tap, no overlays and no
/// question to macOS. Whether Essentials is "trusted" is whatever `DebugControl`'s `accessibility`
/// command last said, so the panel's row, the icon's badge and the first launch's prompt can be
/// played without touching the real grant.
final class SimulatedWindowsEngine: WindowsEngine {
    private(set) var isTrusted: Bool
    var onTrustChange: (() -> Void)?
    /// Between `start()` and `stop()`.
    private(set) var isRunning = false
    /// How often macOS's prompt would have been shown, and its Settings pane opened.
    private(set) var promptCount = 0
    private(set) var settingsOpenedCount = 0

    init(isTrusted: Bool = true) {
        self.isTrusted = isTrusted
    }

    func start() {
        isRunning = true
    }

    func stop() {
        isRunning = false
    }

    func showSystemPrompt() {
        promptCount += 1
    }

    func openAccessibilitySettings() {
        settingsOpenedCount += 1
    }

    /// The grant arrives or goes. Like the real engine, it only notices while it runs.
    func setTrusted(_ trusted: Bool) {
        guard trusted != isTrusted else { return }
        isTrusted = trusted
        if isRunning { onTrustChange?() }
    }
}
#endif
