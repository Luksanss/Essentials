import AppKit

/// Follows a file drag anywhere on screen (`AppModel.drag`) from its start to its end, opens the
/// drop zone when the drag comes near the menu-bar icon (`StatusItemController.dropZoneApproach`),
/// and closes it when the drag ends. Only file drags count: dragging text or a window is left
/// alone. quickUschovna's, feeding the new drag state.
///
/// Watches other apps' mouse events with global monitors, which need no permission (only key events
/// would). A drag session writes to the drag pasteboard, so a change in its count since the mouse
/// went down means a drag has started.
final class DragMonitor {
    private let model: AppModel
    private let statusItem: StatusItemController
    private var monitors: [Any] = []
    private var changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    private var isDragging = false
    /// The drag has been away from the icon, so coming near it opens the zone. A drag that starts
    /// near it, like one of the desktop's top-right icons being moved, has to leave first.
    private var hasBeenAway = false
    /// A drop on the zone or the icon is delivered just after the mouse goes up, so the zone stays
    /// open this long to receive it.
    private static let dropGrace: Duration = .milliseconds(300)

    init(model: AppModel, statusItem: StatusItemController) {
        self.model = model
        self.statusItem = statusItem
    }

    /// Starts watching the mouse, for as long as the app runs.
    func start() {
        add(.leftMouseDown) { $0.changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount }
        add(.leftMouseDragged) { $0.dragged() }
        add(.leftMouseUp) { $0.released() }
    }

    private func add(_ type: NSEvent.EventTypeMask, _ handler: @escaping @MainActor (DragMonitor) -> Void) {
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: type, handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                handler(self)
            }
        }) {
            monitors.append(monitor)
        }
    }

    /// The mouse moved with its button down: notices a file drag starting, then follows it.
    private func dragged() {
        guard !isDragging else {
            model.dragAdding(FileDrop.isAddingHeld)
            approach()
            return
        }
        let pasteboard = NSPasteboard(name: .drag)
        guard pasteboard.changeCount != changeCountAtMouseDown else { return }
        // Seen once per drag, files or not.
        changeCountAtMouseDown = pasteboard.changeCount
        let urls = FileDrop.fileURLs(in: pasteboard)
        guard !urls.isEmpty else { return }
        isDragging = true
        hasBeenAway = false
        // The model measures what it may before the drop (file sizes, never a folder's contents)
        // and estimates the presets' results; nothing is opened until the files are dropped.
        model.beginDrag(urls, adding: FileDrop.isAddingHeld)
        approach()
    }

    /// Opens the zone once the drag comes near the icon, so it can be dropped on before the drag
    /// gets to the top of the screen, where macOS would open Mission Control. The model opens it
    /// only if it has a target to offer for what's dragged.
    private func approach() {
        guard let drag = model.drag, !drag.isZoneOpen,
              let area = statusItem.dropZoneApproach else { return }
        if !area.contains(NSEvent.mouseLocation) {
            hasBeenAway = true
        } else if hasBeenAway {
            model.openDropZone()
        }
    }

    /// The mouse button went up: the drag is over, and the zone closes once a drop has had its
    /// moment to arrive.
    private func released() {
        guard isDragging else { return }
        isDragging = false
        Task {
            try? await Task.sleep(for: Self.dropGrace)
            guard !self.isDragging else { return }
            self.model.endDrag()
        }
    }
}
