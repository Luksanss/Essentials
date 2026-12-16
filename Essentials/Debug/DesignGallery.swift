#if DEBUG
import Foundation

/// A placeholder, so everything else builds: the real gallery replaces this file.
enum DesignGallery {
    /// With `--render-gallery <dir>` among the arguments, renders every surface and icon state to
    /// PNGs in that directory and returns true, so `main.swift` quits instead of running the app.
    static func renderIfRequested() -> Bool { false }
}
#endif
