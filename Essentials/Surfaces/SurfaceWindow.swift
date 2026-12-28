import AppKit
import QuickLookUI
import SwiftUI

/// A borderless, transparent panel for a surface that hangs from the menu-bar icon: the drop zone,
/// the bubble, the panel or Custom compression. The SwiftUI view draws the surface, its chrome and
/// its shadow, so the window itself draws nothing. quickUschovna's.
final class SurfaceWindow: NSPanel {
    /// Only a surface with something to type into or choose with keys takes the keyboard: the
    /// panel, Custom compression, and the first-run bubble.
    var allowsKey = false
    /// A key press nothing in the surface wanted. Returns whether it was used; if not, the window
    /// beeps as any window does.
    var onUnhandledKeyDown: ((NSEvent) -> Bool)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Over normal windows, under menus, like the menu bar's own extras.
        level = .statusBar
        // On whichever Space is active, over full-screen apps too.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        // Essentials is rarely the active app, so its surfaces mustn't hide when it isn't.
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        // Hover in the bubble and the panel's rows works while another app is active.
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// The surface itself: the window minus the room around it for the shadow.
    var surfaceFrame: NSRect {
        let insets = SurfaceMetrics.shadowInsets
        return NSRect(x: frame.minX + insets.leading, y: frame.minY + insets.bottom,
                      width: frame.width - insets.leading - insets.trailing,
                      height: frame.height - insets.top - insets.bottom)
    }

    /// A point in the window (AppKit's, from its bottom-left corner) as the surface measures it:
    /// from the surface's top-left corner, y growing downwards. The shadow's room is taken off,
    /// and the y axis flipped. `ZoneLayout` speaks this.
    func surfacePoint(fromWindow point: NSPoint) -> CGPoint {
        let insets = SurfaceMetrics.shadowInsets
        return CGPoint(x: point.x - insets.leading, y: frame.height - insets.top - point.y)
    }

    /// The shadow is drawn by the view, so its faint pixels belong to the window and would catch
    /// clicks, even over the menu bar and the icon. Only the surface itself takes the mouse.
    func updateMouseHandling(at location: NSPoint = NSEvent.mouseLocation) {
        let ignores = !surfaceFrame.contains(location)
        if ignoresMouseEvents != ignores { ignoresMouseEvents = ignores }
    }

    // Quick Look asks the key window's responders who fills it; for a row of Recent that's the
    // panel's window, on behalf of `FilePreview`. AppKit declares these without saying
    // they're for the main thread, where it calls them.

    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { FilePreview.shared.isWanted }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { FilePreview.shared.fill(panel) }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { FilePreview.shared.leave(panel) }
    }

    /// Key presses end up here when no control in the surface took them: a popup button that's
    /// focused swallows Return itself, a text field its typing.
    override func keyDown(with event: NSEvent) {
        if onUnhandledKeyDown?(event) == true { return }
        super.keyDown(with: event)
    }
}

/// An `NSHostingView` that tells its window when the SwiftUI content's size changes, so the window
/// can grow or shrink downwards while its top stays under the menu bar.
final class SurfaceHostingView<Content: View>: NSHostingView<Content> {
    var onSizeChange: (() -> Void)?

    required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = [.intrinsicContentSize]
    }

    @MainActor @preconcurrency required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        onSizeChange?()
    }

    /// Clicks reach the surface even when another app is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
