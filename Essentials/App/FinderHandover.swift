import AppKit
import os

extension AppDelegate {
    /// What Finder's two Quick Actions hand over, each through a channel of its own
    /// (`docs/architecture.md` § Finder Quick Actions):
    ///
    /// - **Files and folders opened with the app** through Launch Services, all in one call: they
    ///   go out as one package, like a drop. Send with Úschovna (`SendAction/`) hands its selection
    ///   over this way, launching the app first if it isn't running; `open -a Essentials …` does
    ///   the same. Opened like this, the app may read them even in Desktop, Documents or Downloads
    ///   without a privacy prompt, for as long as it runs.
    /// - **The link `essentials://compress?p=<path>&p=<path>…`**, which Compress with Essentials
    ///   (`CompressAction/`) opens: those of the paths that exist and are videos or images are
    ///   compressed with the first preset, which makes copies next to the originals and goes
    ///   nowhere.
    ///
    /// Any app or web page can open a link, so a link can only ever do that. Nothing in one is
    /// treated as an opened file, and no link sends: if both arrived as opened files, a lost hint
    /// could turn a compression into an upload from the user's address.
    ///
    /// On a launch this arrives before `applicationDidFinishLaunching(_:)`, so the work waits one
    /// turn of the main queue: by then the status item and everything else set up at launch exist.
    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        let toCompress = urls.compactMap(FinderLink.filesToCompress(from:))
        let logger = Logger(subsystem: "com.luksanss.Essentials", category: "finder")
        logger.info("Received \(urls.count, privacy: .public) item(s): \(files.count, privacy: .public) to send, \(toCompress.count, privacy: .public) compress link(s)")
        guard !files.isEmpty || !toCompress.isEmpty else { return }
        DispatchQueue.main.async {
            if !files.isEmpty { self.model.sendFromFinder(files) }
            for paths in toCompress where !paths.isEmpty { self.model.compressFromFinder(paths) }
        }
    }
}
