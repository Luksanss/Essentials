import Foundation

/// A placeholder, so everything else builds: BetterTab's engine replaces this file.
final class BetterTabEngine: WindowsEngine {
    var isTrusted: Bool { false }
    var onTrustChange: (() -> Void)?

    func start() {}
    func stop() {}
    func showSystemPrompt() {}
    func openAccessibilitySettings() {}

    #if DEBUG
    /// With `--self-test <report path>` among the arguments, runs BetterTab's self-test, which
    /// presses ⌘⇥ and ⌘§ itself for about a minute. Call it after `start()`.
    func startSelfTestIfRequested(arguments: [String]) {}
    #endif
}
