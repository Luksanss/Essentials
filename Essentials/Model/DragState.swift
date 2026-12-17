import Foundation

/// A file drag in progress anywhere on screen (`DragMonitor`): what's dragged, whether ⌥ is held,
/// whether the zone has opened for it and which of its targets the pointer is over. quickUschovna's
/// `DragSummary`, extended for a zone with several targets.
nonisolated struct DragState: Equatable, Sendable {
    /// The items being dragged.
    var items: [URL]
    /// What each item is, by its type alone (`MediaKind.of`): nil for anything that's neither a
    /// video nor an image, a folder included. Worked out once, when the drag starts.
    var kinds: [MediaKind?]
    /// One of the items is a folder: its size isn't known before the drop, so the zone shows the
    /// label alone.
    var hasFolder: Bool
    /// Each item's size, from the files' metadata. Nil while they're being measured, and for a
    /// drag with a folder: measuring one means listing it, which the app may not do before the
    /// drop.
    var sizes: [Int64]?
    /// ⌥ is held, so a drop adds to the collection instead of sending.
    var isAdding = false
    /// The drag has come near the menu-bar icon or onto it, so the drop zone is open until it ends
    /// (if there's anything to offer).
    var isZoneOpen = false
    /// The zone target under the pointer, if any.
    var over: DropTarget?
    /// About how big each preset's results would be, from `CompressService.quickInfo`: worked out
    /// off the main actor once per drag, so nil until then.
    var estimates: [String: Int64] = [:]

    /// Looks only at each item's type and whether it's a folder: metadata, which macOS lets an
    /// app read during a drag.
    init(items: [URL], isAdding: Bool = false) {
        let folders = items.map(FileMeasure.isDirectory)
        self.items = items
        kinds = zip(items, folders).map { $1 ? nil : MediaKind.of($0) }
        hasFolder = folders.contains(true)
        self.isAdding = isAdding
    }

    /// Only videos and images: what the Compressor takes.
    var isAllMedia: Bool { !items.isEmpty && kinds.allSatisfy { $0 != nil } }
    /// Only images, so the tiles show their photo hints.
    var isAllImages: Bool { !items.isEmpty && kinds.allSatisfy { $0 == .image } }
    /// The size of everything dragged, once it's known.
    var bytes: Int64? { sizes.map { $0.reduce(0, +) } }
}
