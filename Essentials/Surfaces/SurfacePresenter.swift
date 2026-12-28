import AppKit
import SwiftUI

/// Shows and hides the four surfaces that hang from the menu-bar icon, following `AppModel`: the
/// drop zone once a file drag comes near the icon, the bubble, the panel, and Custom compression.
/// Each one starts 8 pt left of the item and 6 pt below the menu bar, kept 8 pt inside the screen
/// (`SurfaceMetrics`), on the display whose menu bar holds the item. quickUschovna's, with a zone
/// that has several targets and one surface more.
final class SurfacePresenter {
    private let model: AppModel
    private let statusItem: StatusItemController
    private let zone: Surface<ZoneHost>
    private let bubble: Surface<BubbleHost>
    private let panel: Surface<PanelHost>
    private let custom: Surface<CustomHost>
    private let zoneDrop = FileDrop()
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private var moveMonitors: [Any] = []
    /// A click in another app closes the panel, Custom compression and most bubbles. A scripted
    /// run on a Mac that's in use turns this off (`--ignore-outside-clicks`, Debug builds), so the
    /// user's own clicks don't close what the script is looking at.
    var closesOnOutsideClick = true
    /// The panel, Custom compression and the first-run bubble take the keyboard while they're
    /// open, from whichever app has it. A scripted run on a Mac that's in use turns this off
    /// (`--no-keyboard`, Debug builds), so the user's typing isn't taken while the script works.
    var takesKeyboard = true {
        didSet { update() }
    }

    init(model: AppModel, statusItem: StatusItemController) {
        self.model = model
        self.statusItem = statusItem
        zone = Surface { ZoneHost(model: model) }
        bubble = Surface { BubbleHost(model: model) }
        panel = Surface { PanelHost(model: model) }
        custom = Surface { CustomHost(model: model) }
        for surface in [zone.window, bubble.window, panel.window, custom.window] {
            surface.onUnhandledKeyDown = { [weak self] event in self?.unhandledKeyDown(event) ?? false }
        }
        zone.place = { [weak self] window, size in self?.place(window, size: size) }
        bubble.place = zone.place
        panel.place = zone.place
        custom.place = zone.place
        // The zone is one window with several targets: where the drag is says which one it's over.
        zoneDrop.onHover = { [weak model] over in if !over { model?.dragOver(nil) } }
        zoneDrop.onAdding = { [weak model] adding in model?.dragAdding(adding) }
        zoneDrop.onMove = { [weak self] point in self?.zoneDragMoved(to: point) }
        zoneDrop.onDrop = { [weak self] urls, adding, point in self?.dropOnZone(urls, adding: adding, at: point) }
        zoneDrop.attach(to: zone.window)
        installMonitors()
        // The item moved: at launch into its place, later along the menu bar or to another
        // display. Surfaces that were waiting for it can come out, and those that are out follow.
        statusItem.onMove = { [weak self] in self?.itemMoved() }
        observe { [weak self] in self?.update() }
    }

    /// Which surfaces are out, by the prototype's rules: the zone takes the bubble's place while
    /// it's open, and there's no bubble while the panel or Custom compression is open either.
    private func update() {
        // The first-run bubble has the email field, so it takes the keyboard.
        var bubbleTakesKeys = false
        if case .email = model.bubble { bubbleTakesKeys = true }
        // Nothing comes out before the item is in the menu bar to hang from: the first launch's
        // bubble is due before macOS has put it there.
        let canPlace = statusItem.surfaceAnchor != nil
        zone.setVisible(model.isDropZoneOpen, takesKeys: false, canPlace: canPlace)
        bubble.setVisible(model.isBubbleVisible, takesKeys: bubbleTakesKeys && takesKeyboard, canPlace: canPlace)
        panel.setVisible(model.isPanelOpen, takesKeys: takesKeyboard, canPlace: canPlace)
        custom.setVisible(model.custom != nil, takesKeys: takesKeyboard, canPlace: canPlace)
    }

    /// The menu-bar item moved: shows what was waiting for it, and moves what's out along with it.
    private func itemMoved() {
        update()
        zone.replace()
        bubble.replace()
        panel.replace()
        custom.replace()
    }

    /// Hangs a surface's window from the item: `size` is the window's, shadow room included, and
    /// the surface inside it starts at the anchor.
    private func place(_ window: SurfaceWindow, size: NSSize) {
        guard let anchor = statusItem.surfaceAnchor else { return }
        let insets = SurfaceMetrics.shadowInsets
        let frame = NSRect(x: anchor.left - insets.leading, y: anchor.top + insets.top - size.height,
                           width: size.width, height: size.height)
        if window.frame != frame { window.setFrame(frame, display: true) }
    }

    // MARK: The zone's targets

    /// The zone target at a point in the zone's window, by the same geometry the view lays out
    /// with (`ZoneLayout`), so the two can't disagree. The gaps and the padding belong to the
    /// nearest target, so a drop that lands between two still lands.
    func zoneTarget(at windowPoint: NSPoint) -> DropTarget? {
        guard let content = model.zoneContent else { return nil }
        return ZoneLayout.target(at: zone.window.surfacePoint(fromWindow: windowPoint), in: content)
    }

    /// Files were let go on the zone, at a point in its window: they go to the target there. Also
    /// called by the Debug tools.
    ///
    /// A drop is delivered a moment after the mouse goes up, and the drag may have been written
    /// off by then. The target is then worked out afresh from what was dropped; a drop that still
    /// has none is ignored. It must never count as a drop on the icon, which stands for the first
    /// target: that would send a file that was let go on a tile.
    func dropOnZone(_ urls: [URL], adding: Bool, at windowPoint: NSPoint) {
        guard let content = model.zoneContent ?? model.zoneContent(for: urls, adding: adding),
              let target = ZoneLayout.target(at: zone.window.surfacePoint(fromWindow: windowPoint), in: content) else {
            model.endDrag()
            return
        }
        model.drop(urls, on: target, adding: adding)
    }

    /// The drag moved to a point in the zone's window. Also called by the Debug tools, to play a
    /// drag across the real geometry.
    func zoneDragMoved(to windowPoint: NSPoint) {
        model.dragOver(zoneTarget(at: windowPoint))
    }

    // MARK: Clicks and keys

    /// Watches for clicks elsewhere, for the pointer moving over the surfaces, and for Esc.
    private func installMonitors() {
        // A click in another app closes the panel, Custom compression and any bubble that neither
        // goes by itself nor waits for an answer, as a click on the prototype's desktop does.
        // Clicks in our own windows never get here.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.closesOnOutsideClick, !FilePreview.shared.covers(NSEvent.mouseLocation) else { return }
                self.model.clickedOutside()
            }
        }
        // Where the pointer is decides whether each surface's window takes the mouse
        // (`SurfaceWindow.updateMouseHandling`). Over another app the global monitor sees the
        // moves, over a surface the local one does; during a file drag only dragged events come.
        let update: () -> Void = { [weak self] in
            guard let self else { return }
            for window in self.windows where window.isVisible {
                window.updateMouseHandling()
            }
        }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { _ in
            MainActor.assumeIsolated { update() }
        }) {
            moveMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { event in
            update()
            return event
        }) {
            moveMonitors.append(monitor)
        }
        // Esc reaches us while the panel, Custom compression or the first-run bubble has the
        // keyboard. It's taken before the controls see it, so it closes whatever is focused. Space
        // is taken the same way when there's a file under the pointer to look at, and otherwise
        // left to whatever has the focus.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch event.keyCode {
            case 53:
                let somethingOpen = self.model.hasSomethingToEscape
                self.model.escape()
                return somethingOpen ? nil : event
            case 49 where event.modifierFlags.isDisjoint(with: [.command, .option, .control]) && !event.isARepeat:
                return self.model.previewKeyPressed() ? nil : event
            default:
                return event
            }
        }
    }

    /// Return in Custom compression compresses, unless a control took the key first: a focused
    /// popup button opens with it, as in the prototype, and then it never gets here.
    private func unhandledKeyDown(_ event: NSEvent) -> Bool {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        guard isReturn, model.custom != nil else { return false }
        // While a preset is being named, Return is about its name.
        if model.isNamingPreset {
            model.keepPreset()
        } else {
            model.startCustomCompression()
        }
        return true
    }

    // MARK: For the Debug tools

    /// The four windows, in the order zone, bubble, panel, Custom compression.
    var windows: [SurfaceWindow] { [zone.window, bubble.window, panel.window, custom.window] }
    static let windowNames = ["zone", "bubble", "panel", "custom"]
}

// The views draw plain content and report through `SurfaceActions`; these read the model, so
// SwiftUI redraws a surface whenever what it shows changes.

private struct ZoneHost: View {
    let model: AppModel

    var body: some View {
        if let content = model.zoneContent {
            DropZoneView(content: content)
        }
    }
}

private struct BubbleHost: View {
    let model: AppModel

    var body: some View {
        if let content = model.bubbleContent {
            BubbleView(content: content, actions: model)
        }
    }
}

private struct PanelHost: View {
    let model: AppModel

    var body: some View {
        PanelView(content: model.panelContent, actions: model)
    }
}

private struct CustomHost: View {
    let model: AppModel

    var body: some View {
        if let content = model.customContent {
            CustomCompressionView(content: content, actions: model)
        }
    }
}

/// One surface: its window and the SwiftUI view in it. A fresh hosting view each time it's shown,
/// so the view's appear animation plays.
@MainActor
final class Surface<Content: View> {
    let window = SurfaceWindow()
    var place: (SurfaceWindow, NSSize) -> Void = { _, _ in }
    private let makeContent: () -> Content
    private var host: SurfaceHostingView<Content>?

    init(content: @escaping () -> Content) {
        makeContent = content
    }

    /// Shows or hides the surface. One that isn't out yet stays in until there's a place to put
    /// it (`canPlace`); one that's out stays where it is.
    func setVisible(_ visible: Bool, takesKeys: Bool, canPlace: Bool) {
        window.allowsKey = takesKeys
        guard visible else {
            if host != nil {
                window.orderOut(nil)
                window.contentView = nil
                host = nil
            }
            return
        }
        guard host != nil || canPlace else { return }
        if host == nil {
            let host = SurfaceHostingView(rootView: makeContent())
            host.onSizeChange = { [weak self] in
                // After SwiftUI has finished the layout that changed the size.
                Task { @MainActor in self?.resize() }
            }
            self.host = host
            window.contentView = host
            resize()
            window.orderFrontRegardless()
        }
        if takesKeys, !window.isKeyWindow {
            window.makeKey()
        } else if !takesKeys, window.isKeyWindow {
            window.resignKey()
        }
    }

    /// Puts the window back where it hangs, after the menu-bar item moved.
    func replace() {
        resize()
    }

    private func resize() {
        guard let host else { return }
        place(window, host.fittingSize)
        window.updateMouseHandling()
    }
}
