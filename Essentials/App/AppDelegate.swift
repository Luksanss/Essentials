import AppKit

/// A placeholder that only puts the icon in the menu bar: the real app replaces this file.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: 32)

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.image = MenuBarIconRenderer.image(for: .idle)
        item.button?.setAccessibilityLabel("Essentials")
    }
}
