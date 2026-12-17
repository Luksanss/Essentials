import AppKit

/// BetterTab's engine, as it ran in the standalone app (`../betterTab`, v1.0.97), behind
/// `WindowsEngine`: the key tap, the ⌘⇥ window counts and the ⌘§ switcher. This is what BetterTab's
/// `AppDelegate` did, plus a way to turn all of it off again. The rest of `Windows/` came over as
/// it was, so where those files say `docs/spec.md` or `docs/architecture.md` they mean BetterTab's.
///
/// Make one: the engine's state is `AppStatus.shared`, as in BetterTab.
final class BetterTabEngine: WindowsEngine {
    var isTrusted: Bool { AppStatus.shared.isTrusted }
    var onTrustChange: (() -> Void)?

    private let permission = AccessibilityPermission()
    /// Made at the first `start()`, so an engine that's never started looks nothing up and makes
    /// no panels. Kept after `stop()`, with the window elements it has found so far.
    private var controller: SwitchController?
    private var isStarted = false
    /// `isTrusted` as `onTrustChange` last told it, or as it was at `start()`.
    private var reportedTrust = false

    /// `onTrustChange` can be called before this returns, when the grant differs from what the
    /// last check found.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        let controller = controller ?? SwitchController()
        self.controller = controller
        reportedTrust = AppStatus.shared.isTrusted
        AppStatus.shared.onChange = { [weak self] in self?.statusChanged() }
        permission.start()
        controller.statusChanged()
    }

    /// Also what quitting needs: the tap goes off, and so does any ⌘§ switcher.
    func stop() {
        guard isStarted else { return }
        isStarted = false
        permission.stop()
        AppStatus.shared.onChange = nil
        controller?.stop()
    }

    func showSystemPrompt() {
        permission.showSystemPrompt()
    }

    func openAccessibilitySettings() {
        permission.requestAccess()
    }

    /// The grant came or went, or the ⌘⇥ switcher was or wasn't found. Only the grant is passed
    /// on: Essentials has no place for "Can’t find the ⌘⇥ switcher", which `AppStatus` logs.
    private func statusChanged() {
        guard isStarted else { return }
        controller?.statusChanged()
        let trusted = AppStatus.shared.isTrusted
        guard trusted != reportedTrust else { return }
        reportedTrust = trusted
        onTrustChange?()
    }

    #if DEBUG
    /// With `--self-test <report path>` among the arguments, runs BetterTab's self-test, which
    /// presses ⌘⇥ and ⌘§ itself for about a minute. Call it after `start()`.
    func startSelfTestIfRequested(arguments: [String]) {
        guard let options = SelfTestOptions(arguments: arguments) else { return }
        SelfTest.start(options)
    }
    #endif
}
