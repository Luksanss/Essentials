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
    /// The formats the items can be converted to, worked out with the kinds.
    var conversions: [Conversion]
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
    /// What each preset would make of the drag, from `CompressService.quickInfo`: worked out off
    /// the main actor once per drag, so empty until then.
    var estimates: [String: PresetEstimate] = [:]

    /// Looks only at each item's type and whether it's a folder: metadata, which macOS lets an
    /// app read during a drag.
    init(items: [URL], isAdding: Bool = false) {
        let folders = items.map(FileMeasure.isDirectory)
        self.items = items
        kinds = zip(items, folders).map { $1 ? nil : MediaKind.of($0) }
        hasFolder = folders.contains(true)
        conversions = kinds.contains(nil) ? [] : Conversion.offered(for: items)
        self.isAdding = isAdding
    }

    /// Only videos and images: what the Compressor takes.
    var isAllMedia: Bool { !items.isEmpty && kinds.allSatisfy { $0 != nil } }
    /// Only images, so the tiles show their photo hints.
    var isAllImages: Bool { !items.isEmpty && kinds.allSatisfy { $0 == .image } }
    /// The size of everything dragged, once it's known.
    var bytes: Int64? { sizes.map { $0.reduce(0, +) } }
}

/// What a set of settings would make of some files, as far as can be told without opening them.
nonisolated struct PresetEstimate: Equatable, Sendable {
    /// About how big the results would be together.
    var bytes: Int64 = 0
    /// How many of the files can't get under the settings' size limit, even at the lowest quality.
    var misfits = 0
    /// The size limit they don't fit in, and the smallest the biggest of them could get.
    var limitBytes: Int64 = 0
    var bestBytes: Int64 = 0

    /// Adds a file: its estimate, and the size limit it has to get under, if any. An estimate over
    /// the limit is the compressor's way of saying it can't be met (`CompressService.estimatedBytes`).
    mutating func add(_ estimate: Int64, limit: Int64?) {
        bytes += estimate
        guard let limit, estimate > limit else { return }
        misfits += 1
        limitBytes = limit
        bestBytes = max(bestBytes, estimate)
    }
}
