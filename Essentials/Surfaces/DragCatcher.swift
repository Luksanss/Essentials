import AppKit

/// An invisible window over the area where a file drag opens the drop zone, for a drag that can't
/// be seen any other way: one from the Dock. The Dock puts the files on a pasteboard of its own
/// (`CFPasteboardUnique-…`) instead of the system's drag pasteboard, so nobody can tell what's
/// dragged, or that anything is, until the drag comes over one of their windows. This is that
/// window. `DragMonitor` has it out only while the mouse button that went down on the Dock is held.
final class DragCatcher: NSObject, NSWindowDelegate {
    /// Files came onto the window.
    var onFiles: ([URL]) -> Void = { _ in }
    private(set) lazy var window: SurfaceWindow = {
        let window = SurfaceWindow()
        window.registerForDraggedTypes([.fileURL])
        window.delegate = self
        // Said outright, though it's the default: a window with nothing drawn in it lets the mouse,
        // and with it a drag, fall through to what's behind unless this has been set.
        window.ignoresMouseEvents = false
        return window
    }()

    private var watching: Task<Void, Never>?

    /// Puts the window over an area of the screen, if it isn't out already, for as long as the
    /// mouse button is down. `withdraw` takes it away the moment the button goes up; it's also
    /// looked at every second, because a window nobody can see, left out, would swallow clicks.
    func cover(_ area: NSRect, while isButtonDown: @escaping @MainActor () -> Bool) {
        guard !window.isVisible else { return }
        window.setFrame(area, display: false)
        window.orderFrontRegardless()
        watching = Task {
            while isButtonDown() {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
            }
            self.withdraw()
        }
    }

    func withdraw() {
        watching?.cancel()
        if window.isVisible { window.orderOut(nil) }
    }

    /// Takes no drop itself: it has done its work once it has seen the files, and gets out of the
    /// way of the zone and of whatever is behind it.
    @objc func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let urls = FileDrop.fileURLs(in: sender.draggingPasteboard)
        // After AppKit is done with this call, which is about this window.
        Task { self.withdraw() }
        if !urls.isEmpty { onFiles(urls) }
        return []
    }
}
