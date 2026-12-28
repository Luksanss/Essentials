#if DEBUG
import Foundation

/// An environment that only writes down what the model asked for: nothing reaches the clipboard,
/// the browser, Finder or the login items. The model's tests use it, and so does a Debug build
/// launched with `--simulate-desktop`, so a scripted run doesn't disturb the Mac it runs on.
final class RecordingEnvironment: AppEnvironment {
    private(set) var copiedLinks: [URL] = []
    private(set) var copiedFiles: [[URL]] = []
    private(set) var openedLinks: [URL] = []
    private(set) var shownInFinder: [[URL]] = []
    /// Each Finder Quick Action switched: the tool, and whether it was shown.
    private(set) var finderActions: [(tool: Tool, visible: Bool)] = []
    private(set) var loginItemsOpenedCount = 0
    /// What Quick Look shows, and everything it was asked to show.
    private(set) var previewed: [URL] = []
    private(set) var previews: [[URL]] = []
    private(set) var tickCount = 0
    private(set) var beepCount = 0
    private(set) var quitCount = 0
    var isLaunchAtLoginOn = true
    /// The real Quick Look, for a scripted run that looks at it. It's shown besides being written
    /// down.
    private let preview: (any FilePreviewing)?

    init(preview: (any FilePreviewing)? = nil) {
        self.preview = preview
    }

    func copy(link: URL) { copiedLinks.append(link) }
    func copy(files: [URL]) { copiedFiles.append(files) }
    func open(_ link: URL) { openedLinks.append(link) }
    func showInFinder(_ urls: [URL]) { shownInFinder.append(urls) }
    func toggleLaunchAtLogin() { isLaunchAtLoginOn.toggle() }
    func setFinderAction(of tool: Tool, visible: Bool) { finderActions.append((tool, visible)) }
    func openLoginItemsSettings() { loginItemsOpenedCount += 1 }
    func openPreview(of urls: [URL]) {
        previewed = urls
        previews.append(urls)
        preview?.open(urls)
    }
    func closePreview() {
        previewed = []
        preview?.close()
    }
    var isPreviewOpen: Bool { preview?.isOpen ?? !previewed.isEmpty }
    func tick() { tickCount += 1 }
    func beep() { beepCount += 1 }
    func quit() { quitCount += 1 }
}
#endif
