import AppKit

/// Takes file drops for a window: the menu-bar icon's or the drop zone's. A window that has
/// registered for dragged types, and has no view registered for them, hands the dragging
/// destination calls to its delegate. quickUschovna's, which now also says where in the window the
/// drag is, because the zone is one window with several targets.
final class FileDrop: NSObject, NSWindowDelegate {
    /// Whether a drag of these files is taken at all. The icon refuses one the zone has nothing
    /// to offer for, so the pointer shows no "copy" badge over it.
    var accepts: (_ urls: [URL]) -> Bool = { _ in true }
    /// Files came over the target, before `onHover` says so.
    var onEnter: (_ urls: [URL]) -> Void = { _ in }
    /// The drag came over the target (true) or left it (false).
    var onHover: (Bool) -> Void = { _ in }
    /// Where the drag is, in the window's coordinates, as it comes in and each time it moves.
    /// AppKit also repeats it while the pointer rests.
    var onMove: (NSPoint) -> Void = { _ in }
    /// Whether ⌥ is held, as the drag moves over the target or ⌥ goes down or up.
    var onAdding: (Bool) -> Void = { _ in }
    /// The files, whether ⌥ was held (an ⌥-drop is collected instead of sent), and where in the
    /// window they were let go.
    var onDrop: (_ urls: [URL], _ adding: Bool, _ location: NSPoint) -> Void = { _, _, _ in }

    /// ⌥ is held now, in whichever app has the drag.
    static var isAddingHeld: Bool { NSEvent.modifierFlags.contains(.option) }

    func attach(to window: NSWindow) {
        window.registerForDraggedTypes([.fileURL])
        window.delegate = self
    }

    static func fileURLs(in pasteboard: NSPasteboard) -> [URL] {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (urls as? [URL]) ?? []
    }

    /// The files of a drag this target takes, or none.
    private func takenFiles(of sender: NSDraggingInfo) -> [URL] {
        let urls = Self.fileURLs(in: sender.draggingPasteboard)
        return !urls.isEmpty && accepts(urls) ? urls : []
    }

    @objc func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let urls = takenFiles(of: sender)
        guard !urls.isEmpty else { return [] }
        onEnter(urls)
        onHover(true)
        onAdding(Self.isAddingHeld)
        onMove(sender.draggingLocation)
        return .copy
    }

    @objc func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !takenFiles(of: sender).isEmpty else { return [] }
        onAdding(Self.isAddingHeld)
        onMove(sender.draggingLocation)
        return .copy
    }

    @objc func draggingExited(_ sender: NSDraggingInfo?) {
        onHover(false)
    }

    @objc func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = takenFiles(of: sender)
        let location = sender.draggingLocation
        onHover(false)
        guard !urls.isEmpty else { return false }
        onDrop(urls, Self.isAddingHeld, location)
        return true
    }
}
