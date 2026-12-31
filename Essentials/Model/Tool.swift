import Foundation

/// The three tools Essentials holds. Each has a switch in the panel's Tools section; a tool that's
/// off leaves the drop zone, the panel's Activity and Recent, and (BetterTab) stops needing
/// Accessibility. The design names them after the apps they replace.
nonisolated enum Tool: String, CaseIterable, Codable, Sendable {
    /// quickUschovna: drop files, get an Úschovna link.
    case send
    /// Compressor: drop a video or photos, get a smaller copy.
    case compress
    /// BetterTab: ⌘§ for the front app's windows, and window counts on ⌘⇥.
    case windows

    /// As the Tools section names it.
    var name: String {
        switch self {
        case .send: "quickUschovna"
        case .compress: "Compressor"
        case .windows: "BetterTab"
        }
    }
}

/// Every mark the app draws, from `design/prototype/Glyph.dc.html`, on an 18 × 18 grid. The
/// menu-bar item shows the first group; the rest mark tools and targets in the zone, the bubbles
/// and the panel. `GlyphView` draws one in SwiftUI and `MenuBarIconRenderer` makes the status
/// item's image (`Essentials/UI/`).
nonisolated enum Glyph: Equatable, Sendable {
    /// What a ring's centre says: which tool the job belongs to.
    enum Mark: Equatable, Sendable {
        /// ↑: an upload.
        case up
        /// Arrows meeting a bar: a compression.
        case squeeze
    }

    // MARK: The menu-bar item's states

    /// The cube.
    case idle
    /// A file drag over the icon or a zone target: the cube opened, white on an accent capsule.
    case target
    /// The dashed ring: zipping a folder (`.up`), or reading a video before it compresses.
    case preparing(Mark)
    /// The ring filled clockwise to a fraction from 0 to 1.
    case progress(Double, Mark)
    /// Reconnecting: the ring dimmed where it stopped, with pause bars.
    case paused(Double)
    /// A filled check, for 2.5 s after a job finishes.
    case done
    /// The cube with a "!" badge, until the bubble is seen or the panel opens.
    case error

    // MARK: Tool and target marks

    /// The cube opened with an arrow going in, without the capsule.
    case open
    /// quickUschovna's parcel.
    case send
    /// The parcel opened with the arrow going in: the send area while a drag is over it.
    case sendOpen
    /// Compressor: arrows meeting a bar.
    case compress
    /// Custom…: two sliders.
    case custom
    /// Another format: an arrow each way.
    case convert
    /// BetterTab's keycap.
    case windows
}
