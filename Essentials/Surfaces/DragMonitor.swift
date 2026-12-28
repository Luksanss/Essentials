import AppKit

/// Follows a file drag anywhere on screen (`AppModel.drag`) from its start to its end, opens the
/// drop zone when the drag comes near the menu-bar icon (`StatusItemController.dropZoneApproach`),
/// and closes it when the drag ends. Only file drags count: dragging text or a window is left
/// alone. quickUschovna's, feeding the new drag state, and seeing drags from the Dock too.
///
/// Watches other apps' mouse events with global monitors, which need no permission (only key events
/// would). A drag session writes to the drag pasteboard, so a change in its count since the mouse
/// went down means a drag has started.
///
/// The Dock's don't: it has a pasteboard of its own for each drag, so a file pulled out of the
/// Downloads stack changes nothing here. When the mouse goes down on the Dock and moves, an
/// invisible window waits where the zone would open (`DragCatcher`), and the drag is followed from
/// the moment it gets there. A drag that reaches the icon without having been noticed, whatever it
/// came from, is followed from there.
final class DragMonitor {
    private let model: AppModel
    private let statusItem: StatusItemController
    let catcher = DragCatcher()
    private var monitors: [Any] = []
    private var changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    private var isDragging = false
    /// The mouse button went down on the Dock, so a drag that starts now won't show in the drag
    /// pasteboard.
    private var isFromDock = false
    /// Whether the mouse button is down. The Debug tools play a drag without one.
    var isButtonDown: @MainActor () -> Bool = DragMonitor.isMouseButtonDown
    static func isMouseButtonDown() -> Bool { NSEvent.pressedMouseButtons & 1 == 1 }
    /// The drag has been away from the icon, so coming near it opens the zone. A drag that starts
    /// near it, like one of the desktop's top-right icons being moved, has to leave first.
    private var hasBeenAway = false
    /// A drop on the zone or the icon is delivered just after the mouse goes up, so the zone stays
    /// open this long to receive it.
    private static let dropGrace: Duration = .milliseconds(300)

    init(model: AppModel, statusItem: StatusItemController) {
        self.model = model
        self.statusItem = statusItem
        catcher.onFiles = { [weak self] urls in self?.arrived(urls) }
        statusItem.onFilesOver = { [weak self] urls in self?.arrived(urls) }
        observe { [weak self] in self?.ownDragChanged() }
    }

    /// The app's own drag, out of the bubble or Recent, started or ended. It wrote to the drag
    /// pasteboard like any other, without the mouse going down in another app first, so what's
    /// there now is old: a last move of the mouse mustn't pass for a new drag of the same file.
    private func ownDragChanged() {
        _ = model.isDraggingOut
        changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    }

    /// Starts watching the mouse, for as long as the app runs.
    func start() {
        guard monitors.isEmpty else { return }
        add(.leftMouseDown) { $0.pressed() }
        add(.leftMouseDragged) { $0.dragged() }
        add(.leftMouseUp) { $0.released() }
    }

    /// Stops watching: the Debug tools play a drag, and the real mouse mustn't end it.
    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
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

    /// The mouse button went down: what's there now tells a drag's start from what was there before.
    private func pressed() {
        // The app's own drag must be over. AppKit has said so; if it ever didn't, the zone would
        // stay shut for good.
        model.setDraggingOut(false)
        changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
        isFromDock = Self.isDock(at: NSEvent.mouseLocation)
    }

    /// Whether the window at a point on the screen is the Dock's: the bar, or a stack that's open.
    private static func isDock(at point: NSPoint) -> Bool {
        let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        guard number > 0 else { return false }
        let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number)) as? [[String: Any]]
        guard let owner = windows?.first?[kCGWindowOwnerPID as String] as? pid_t else { return false }
        return NSRunningApplication(processIdentifier: owner)?.bundleIdentifier == "com.apple.dock"
    }

    /// The mouse moved with its button down: notices a file drag starting, then follows it. Not
    /// one of the app's own, out of the bubble or Recent: it would be taken for another app's.
    private func dragged() {
        guard !model.isDraggingOut else { return }
        guard !isDragging else {
            model.dragAdding(FileDrop.isAddingHeld)
            approach()
            return
        }
        let pasteboard = NSPasteboard(name: .drag)
        guard pasteboard.changeCount != changeCountAtMouseDown else {
            // Out before the drag gets there, so it comes onto the window as onto any other.
            if isFromDock, let area = statusItem.dropZoneApproach, !area.contains(NSEvent.mouseLocation) {
                awaitUnseenDrag()
            }
            return
        }
        // It can be seen after all.
        isFromDock = false
        catcher.withdraw()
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

    /// Has the catcher wait where the zone would open. Also called by the Debug tools.
    func awaitUnseenDrag() {
        guard let area = statusItem.dropZoneApproach else { return }
        catcher.cover(area, while: isButtonDown)
    }

    /// A drag that hadn't been noticed has come onto the catcher or the icon, so it's near enough
    /// for the zone to open. One that arrives after the button went up is only a drop on its way to
    /// the icon, which needs no zone: nothing would close it again.
    private func arrived(_ urls: [URL]) {
        guard !isDragging, !model.isDraggingOut, isButtonDown() else { return }
        isDragging = true
        model.beginDrag(urls, adding: FileDrop.isAddingHeld)
        model.openDropZone()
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
    /// moment to arrive. Also called by the Debug tools.
    func released() {
        isFromDock = false
        catcher.withdraw()
        guard isDragging else { return }
        isDragging = false
        Task {
            try? await Task.sleep(for: Self.dropGrace)
            guard !self.isDragging else { return }
            self.model.endDrag()
        }
    }
}
