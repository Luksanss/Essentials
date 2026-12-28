import AppKit
import SwiftUI

/// Lets files be dragged out of what it lies over, and passes a click on. SwiftUI's own `onDrag`
/// carries one item; a compression of several files has to come out as all of them, as from Finder.
///
/// The files are only ever copied from: a drag that could also move them would let Finder take an
/// original away when it's the original that's on the clipboard.
struct FileDragSource: NSViewRepresentable {
    let files: [URL]
    let help: String
    let click: () -> Void
    /// A drag has started (true) or ended (false).
    let dragging: (Bool) -> Void

    func makeNSView(context: Context) -> FileDragView { FileDragView() }

    func updateNSView(_ view: FileDragView, context: Context) {
        view.files = files
        view.click = click
        view.dragging = dragging
        if view.toolTip != help { view.toolTip = help }
    }
}

final class FileDragView: NSView, NSDraggingSource {
    var files: [URL] = []
    var click: () -> Void = {}
    var dragging: (Bool) -> Void = { _ in }
    /// Starts the drag. The Debug check of the controls puts its own in, because a real one needs
    /// a real mouse.
    var begin: (FileDragView, [NSDraggingItem], NSEvent) -> Void = { view, items, event in
        let session = view.beginDraggingSession(with: items, event: event, source: view)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    /// Where the button went down, until it goes up or the drag starts.
    private var pressed: NSPoint?
    /// The view whose files are on their way. The surface it's in may close or redraw meanwhile,
    /// and the end of the drag still has to be heard.
    private static var active: FileDragView?
    /// How far the pointer moves before a press is a drag.
    private static let slack: CGFloat = 4
    private static let iconSide: CGFloat = 48

    /// The surfaces take clicks while another app is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func isAccessibilityElement() -> Bool { false }

    override func mouseDown(with event: NSEvent) {
        pressed = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressed else { return }
        let point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) >= Self.slack else { return }
        pressed = nil
        // Moved or deleted since: what's left goes, and with nothing left there's no drag.
        let present = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !present.isEmpty else { return }
        Self.active = self
        dragging(true)
        begin(self, items(for: present, at: convert(point, from: nil)), event)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed != nil else { return }
        pressed = nil
        if bounds.contains(convert(event.locationInWindow, from: nil)) { click() }
    }

    /// Each file under its own icon, a little apart, centred on the pointer.
    private func items(for files: [URL], at point: NSPoint) -> [NSDraggingItem] {
        files.enumerated().map { index, file in
            let item = NSDraggingItem(pasteboardWriter: file as NSURL)
            let shift = CGFloat(min(index, 4)) * 4
            let frame = NSRect(x: point.x - Self.iconSide / 2 + shift, y: point.y - Self.iconSide / 2 - shift,
                               width: Self.iconSide, height: Self.iconSide)
            item.setDraggingFrame(frame, contents: NSWorkspace.shared.icon(forFile: file.path))
            return item
        }
    }

    // MARK: The drag

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    /// ⌘ or ⌥ held over Finder would ask for a move or an alias.
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        finish()
    }

    /// The drag is over, wherever it ended.
    func finish() {
        guard Self.active === self else { return }
        Self.active = nil
        dragging(false)
    }
}
