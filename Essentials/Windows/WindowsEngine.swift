import Foundation

/// BetterTab, as the rest of Essentials sees it: ⌘§ for the front app's windows and the window
/// counts on the native ⌘⇥ switcher, both unchanged from the standalone app. The model starts it
/// while the BetterTab tool is on (and the old BetterTab app isn't running), stops it otherwise,
/// and shows whether macOS trusts Essentials for Accessibility. The real one is `BetterTabEngine`
/// (`Essentials/Windows/`); Debug builds also have a simulated one.
protocol WindowsEngine: AnyObject {
    /// Whether macOS trusts Essentials for Accessibility, as last checked. Without it ⌘§ and the
    /// counts are off. Only meaningful while started.
    var isTrusted: Bool { get }

    /// Called on the main actor after `isTrusted` changes.
    var onTrustChange: (() -> Void)? { get set }

    /// Starts watching the Accessibility grant (every 2 s while it's missing, as BetterTab) and
    /// runs the key tap exactly while it's granted. Shows nothing by itself: the system prompt is
    /// `showSystemPrompt()`, which the model calls once, on the first launch.
    func start()

    /// Takes the key tap off, hides any overlay and stops watching the grant. After this the
    /// engine does nothing and needs nothing.
    func stop()

    /// macOS's own "would like to control this computer using accessibility features" prompt.
    func showSystemPrompt()

    /// Opens System Settings › Privacy & Security › Accessibility.
    func openAccessibilitySettings()
}
